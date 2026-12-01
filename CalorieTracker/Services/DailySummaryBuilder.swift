import Foundation

/// Combines logged meals (SwiftData) with Apple Health energy into `DailySummary` rows.
@MainActor
final class DailySummaryBuilder {
    struct DayResult {
        let summary: DailySummary
        let health: HealthDaySnapshot
        let healthError: Error?
    }

    private let meals: MealRepository
    private let summaries: SummaryRepository
    private let settingsRepository: SettingsRepository
    private let health: HealthDataProviding

    init(
        meals: MealRepository,
        summaries: SummaryRepository,
        settings: SettingsRepository,
        health: HealthDataProviding
    ) {
        self.meals = meals
        self.summaries = summaries
        self.settingsRepository = settings
        self.health = health
    }

    /// Refreshes one day. Health errors are reported but don't block the nutrition side.
    func refresh(day: Date) async throws -> DayResult {
        let snapshots = await fetchHealth(for: [day])
        let (snapshot, error) = snapshots[Calendar.current.startOfDay(for: day)] ?? (.empty(for: day), nil)
        let summary = try upsert(day: day, health: snapshot)
        return DayResult(summary: summary, health: snapshot, healthError: error)
    }

    /// Refreshes many days in parallel (used by Trends and the Coach).
    func refresh(days: [Date]) async throws -> [DailySummary] {
        let snapshots = await fetchHealth(for: days)
        return try days.map { day in
            let snapshot = snapshots[Calendar.current.startOfDay(for: day)]?.0 ?? .empty(for: day)
            return try upsert(day: day, health: snapshot)
        }
    }

    private func upsert(day: Date, health snapshot: HealthDaySnapshot) throws -> DailySummary {
        let settings = try settingsRepository.settings()
        let dayMeals = try meals.meals(on: day)
        let totals = NutritionTotals.sum(dayMeals.map(\.totals))
        // In fixed mode Apple Health resting energy is ignored; only active energy comes from Health.
        let healthBasal = settings.basalSource == .appleHealth ? snapshot.basalEnergy : 0
        let basal = BasalEstimator.resolve(
            healthKitBasal: healthBasal,
            fallbackBMR: settings.fallbackBMR,
            day: day,
            project: settings.projectBasalForToday
        )

        return try summaries.upsert(day: day) { summary in
            summary.consumedCalories = totals.calories
            summary.proteinG = totals.proteinG
            summary.carbsG = totals.carbsG
            summary.fatG = totals.fatG
            summary.basalEnergy = basal.value
            summary.basalIsEstimated = basal.isEstimated
            summary.activeEnergy = snapshot.activeEnergy
            summary.weightKg = snapshot.latestWeightKg
            summary.bodyFatPercent = snapshot.body.bodyFatPercent
            summary.leanMassKg = snapshot.body.resolvedLeanMassKg
            summary.bmi = snapshot.body.bmi?.value
            summary.bodySource = snapshot.body.latest?.sourceName
            summary.workoutCount = snapshot.workouts.count
            summary.workoutMinutes = snapshot.workouts.reduce(0) { $0 + $1.duration } / 60
            summary.mealCount = dayMeals.count
        }
    }

    private func fetchHealth(for days: [Date]) async -> [Date: (HealthDaySnapshot, Error?)] {
        let provider = health
        guard provider.isAvailable else {
            return Dictionary(uniqueKeysWithValues: days.map {
                (Calendar.current.startOfDay(for: $0), (HealthDaySnapshot.empty(for: $0), HealthKitError.unavailable as Error?))
            })
        }
        return await withTaskGroup(of: (Date, HealthDaySnapshot, Error?).self) { group in
            for day in days {
                group.addTask {
                    let key = Calendar.current.startOfDay(for: day)
                    do {
                        return (key, try await provider.fetchDay(day), nil)
                    } catch {
                        return (key, .empty(for: day), error)
                    }
                }
            }
            var results: [Date: (HealthDaySnapshot, Error?)] = [:]
            for await (key, snapshot, error) in group {
                results[key] = (snapshot, error)
            }
            return results
        }
    }
}

/// Mirrors meal changes to Apple Health when the user opted in.
@MainActor
final class MealHealthSync {
    private let health: HealthDataProviding
    private let settingsRepository: SettingsRepository

    init(health: HealthDataProviding, settings: SettingsRepository) {
        self.health = health
        self.settingsRepository = settings
    }

    private var isEnabled: Bool {
        (try? settingsRepository.settings().writeToHealth) ?? false
    }

    func push(_ meal: MealEntry) async throws {
        guard isEnabled else { return }
        meal.healthSyncVersion += 1
        let payload = MealHealthPayload(
            mealID: meal.id,
            date: meal.timestamp,
            title: meal.title,
            nutrition: meal.totals,
            syncVersion: meal.healthSyncVersion
        )
        try await health.saveMeal(payload)
    }

    func remove(mealID: UUID) async throws {
        guard isEnabled else { return }
        try await health.deleteMeal(id: mealID)
    }
}
