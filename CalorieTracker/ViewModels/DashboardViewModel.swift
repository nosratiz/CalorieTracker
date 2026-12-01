import Foundation
import Observation

@Observable
@MainActor
final class DashboardViewModel {
    private let container: AppContainer
    private let calendar = Calendar.current

    var selectedDay: Date = Calendar.current.startOfDay(for: .now)
    private(set) var meals: [MealEntry] = []
    private(set) var health: HealthDaySnapshot = .empty(for: .now)
    private(set) var activity: ActivitySnapshot?
    private(set) var recovery: RecoveryDay?
    private(set) var summary: DailySummary?
    private(set) var goals: NutritionTotals = UserGoals().macroTargets
    private(set) var targetDeficit: Double = 500
    private(set) var goalWeightKg: Double = 0
    private(set) var fallbackBMR: Double = 0
    private(set) var projectsBasal = false
    private(set) var basalSource: BasalSource = .fixed
    private(set) var isLoading = false
    private(set) var needsHealthAuthorization = false
    private(set) var hasAPIKey = true
    private(set) var healthNotice: String?
    var errorMessage: String?

    init(container: AppContainer) {
        self.container = container
    }

    // MARK: Derived values

    var totals: NutritionTotals { NutritionTotals.sum(meals.map(\.totals)) }

    var balance: EnergyBalance {
        EnergyBalance(consumed: totals.calories, basal: summary?.basalEnergy ?? 0, active: health.activeEnergy)
    }

    var basalIsEstimated: Bool { summary?.basalIsEstimated ?? false }

    /// Small caption under the BMR tile on the hero card.
    var basalFootnote: String? {
        if basalSource == .fixed { return isToday && !projectsBasal ? "your BMR, so far" : "your BMR" }
        return basalIsEstimated ? "estimated" : nil
    }

    /// Full-day BMR a smart scale (e.g. Renpho) wrote to Apple Health on this day, if any.
    var scaleBMR: EnergySource? { health.basal.excluded.max { $0.kcal < $1.kcal } }

    /// Saves a detected scale BMR as the user's fixed BMR.
    func useAsFixedBMR(_ value: Double) async {
        do {
            let settings = try container.settings.settings()
            settings.fallbackBMR = value.rounded()
            settings.basalSource = .fixed
            try container.settings.save()
            container.notifyDataChanged()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Plain-language explanation of where the BMR number in the deficit came from.
    var basalExplanation: String {
        let used = balance.basal
        if basalSource == .fixed {
            return isToday && !projectsBasal
                ? "Your BMR of \(fallbackBMR.wholeNumber) kcal/day (Settings), counted for the part of today that has passed. Apple Health resting energy is ignored."
                : "Your BMR of \(fallbackBMR.wholeNumber) kcal/day from Settings. Apple Health resting energy is ignored."
        }
        let fromHealth = health.basalEnergy
        if fromHealth > 0 && !basalIsEstimated {
            return isToday
                ? "Apple Health resting energy recorded so far today."
                : "Apple Health resting energy for the full day."
        }
        if fromHealth > 0 {
            return "Projected to a full day from \(fromHealth.wholeNumber) kcal recorded so far (Settings → Project today's BMR)."
        }
        if used > 0 {
            return isToday && !projectsBasal
                ? "No resting energy in Apple Health, so your fallback BMR of \(fallbackBMR.wholeNumber) kcal is pro-rated to the time of day."
                : "No resting energy in Apple Health, so your fallback BMR of \(fallbackBMR.wholeNumber) kcal is used."
        }
        return "No resting energy data."
    }
    var isToday: Bool { calendar.isDateInToday(selectedDay) }
    var canGoForward: Bool { !isToday }
    var caloriesRemaining: Double { goals.calories - totals.calories }

    var dayTitle: String {
        if isToday { return "Today" }
        if calendar.isDateInYesterday(selectedDay) { return "Yesterday" }
        return selectedDay.formatted(.dateTime.weekday(.wide))
    }

    var daySubtitle: String { selectedDay.formatted(.dateTime.month(.wide).day().year()) }

    // MARK: Navigation

    func shiftDay(by value: Int) {
        guard let next = calendar.date(byAdding: .day, value: value, to: selectedDay) else { return }
        guard next <= calendar.startOfDay(for: .now) else { return }
        selectedDay = next
    }

    func jumpToToday() {
        selectedDay = calendar.startOfDay(for: .now)
    }

    // MARK: Loading

    func load() async {
        isLoading = true
        defer { isLoading = false }
        hasAPIKey = container.hasAPIKey

        do {
            let goalsRow = try container.settings.goals()
            goals = goalsRow.macroTargets
            targetDeficit = goalsRow.targetDailyDeficit
            goalWeightKg = goalsRow.goalWeightKg
            let settings = try container.settings.settings()
            fallbackBMR = settings.fallbackBMR
            projectsBasal = settings.projectBasalForToday
            basalSource = settings.basalSource
            meals = try container.meals.meals(on: selectedDay)

            let result = try await container.summaryBuilder.refresh(day: selectedDay)
            summary = result.summary
            health = result.health
            healthNotice = healthMessage(for: result.healthError)
        } catch {
            errorMessage = error.localizedDescription
        }
        await loadActivityAndRecovery()
        needsHealthAuthorization = await container.health.needsAuthorization(includeWrite: false)
    }

    /// Activity rings, sleep and readiness. Failures leave the cards in their "no data" state.
    private func loadActivityAndRecovery() async {
        let day = selectedDay
        let health = container.health
        let recoveryService = container.recovery
        async let activityResult = try? health.fetchActivity(day)
        async let recoveryResult = recoveryService.recovery(for: [day])
        activity = await activityResult
        recovery = await recoveryResult[day]
    }

    private func healthMessage(for error: Error?) -> String? {
        guard let error else { return nil }
        if case HealthKitError.unavailable = error { return "Apple Health isn't available — using your estimated BMR." }
        return "Apple Health: \(error.localizedDescription)"
    }

    func connectHealth() async {
        do {
            let settings = try container.settings.settings()
            try await container.health.requestAuthorization(includeWrite: settings.writeToHealth)
            settings.hasRequestedHealthAccess = true
            try container.settings.save()
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Meals

    func delete(_ meal: MealEntry) async {
        let id = meal.id
        do {
            try container.meals.delete(meal)
            container.notifyDataChanged()
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        do {
            try await container.healthSync.remove(mealID: id)
        } catch {
            errorMessage = "Meal deleted, but Apple Health wasn't updated: \(error.localizedDescription)"
        }
    }
}
