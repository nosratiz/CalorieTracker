import Foundation

/// Gathers summaries and meals for a coaching period and produces the Claude context
/// plus locally computed progress metrics (exact numbers shown in the app).
@MainActor
final class CoachContextBuilder {
    struct Output {
        let context: CoachContext
        let metrics: [CoachMetricSnapshot]
        let periods: CoachPeriods
    }

    private let summaryBuilder: DailySummaryBuilder
    private let meals: MealRepository
    private let settings: SettingsRepository
    private let recoveryService: RecoveryService

    init(summaryBuilder: DailySummaryBuilder, meals: MealRepository, settings: SettingsRepository, recovery: RecoveryService) {
        self.summaryBuilder = summaryBuilder
        self.meals = meals
        self.settings = settings
        self.recoveryService = recovery
    }

    func build(kind: CoachReportKind, now: Date = .now) async throws -> Output {
        let calendar = Calendar.current
        let periods = CoachPeriods.make(for: kind, now: now, calendar: calendar)
        let allDays = periods.baseline + periods.focus
        async let recoveryResult = recoveryService.recovery(for: allDays, calendar: calendar)
        let summaries = try await summaryBuilder.refresh(days: allDays)
        let recoveryByDay = await recoveryResult
        let records = summaries.map(DayRecord.init)
        let focusKeys = Set(periods.focus.map { calendar.startOfDay(for: $0) })
        let focusRecords = records.filter { focusKeys.contains($0.day) }
        let baselineRecords = records.filter { !focusKeys.contains($0.day) }

        let goals = try settings.goals()
        let snapshot = GoalsSnapshot(
            calorieTarget: goals.dailyCalorieTarget,
            proteinTargetG: goals.proteinTargetG,
            targetDeficit: goals.targetDailyDeficit
        )
        let focusStats = PeriodStats.make(focusRecords, goals: snapshot)
        let baselineStats = baselineRecords.isEmpty ? nil : PeriodStats.make(baselineRecords, goals: snapshot)

        let focusInterval = DateInterval(
            start: calendar.startOfDay(for: periods.focus.first ?? now),
            end: calendar.dayInterval(for: periods.focus.last ?? now).end
        )
        let focusMeals = try meals.meals(in: focusInterval)

        let context = CoachContext(
            reviewType: kind.rawValue,
            generatedAt: now.formatted(.iso8601),
            goals: .init(
                dailyCalorieTarget: Int(goals.dailyCalorieTarget),
                proteinTargetG: Int(goals.proteinTargetG),
                carbsTargetG: Int(goals.carbsTargetG),
                fatTargetG: Int(goals.fatTargetG),
                targetDailyDeficit: Int(goals.targetDailyDeficit),
                goalWeightKg: goals.goalWeightKg > 0 ? goals.goalWeightKg : nil
            ),
            focusPeriod: focusStats,
            baselinePeriod: baselineStats,
            days: records.map { day(from: $0, inFocus: focusKeys.contains($0.day)) },
            meals: kind == .monthly ? [] : focusMeals.map(mealLog),
            avgCaloriesByMealType: caloriesByMealType(focusMeals, loggedDays: focusStats.loggedDays),
            avgLateNightCalories: lateNightCalories(focusMeals, loggedDays: focusStats.loggedDays),
            topFoods: topFoods(focusMeals),
            recovery: allDays.compactMap { recoveryByDay[calendar.startOfDay(for: $0)] }.map(recoveryDTO)
        )

        var metrics = ProgressAnalyzer.metrics(focus: focusStats, baseline: baselineStats, kind: kind)
        metrics += recoveryMetrics(
            focus: periods.focus.compactMap { recoveryByDay[calendar.startOfDay(for: $0)] },
            baseline: periods.baseline.compactMap { recoveryByDay[calendar.startOfDay(for: $0)] },
            kind: kind
        )
        return Output(context: context, metrics: metrics, periods: periods)
    }

    private func recoveryDTO(_ day: RecoveryDay) -> CoachContext.Recovery {
        CoachContext.Recovery(
            date: day.day.formatted(Self.dateFormat),
            sleepHours: day.sleep.map { ($0.asleep / 360).rounded() / 10 },
            sleepScore: day.sleepScore?.total,
            deepSleepMin: day.sleep.map { Int($0.deep / 60) },
            remSleepMin: day.sleep.map { Int($0.rem / 60) },
            awakenings: day.sleep?.awakenings,
            readiness: day.readiness?.score,
            hrvMs: day.hrv.map { Int($0.rounded()) },
            restingHr: day.restingHR.map { Int($0.rounded()) }
        )
    }

    /// Average sleep and readiness, focus vs baseline (only when data exists).
    private func recoveryMetrics(focus: [RecoveryDay], baseline: [RecoveryDay], kind: CoachReportKind) -> [CoachMetricSnapshot] {
        func average(_ values: [Double]) -> Double? {
            values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }
        let label = kind == .daily ? "" : "Avg "
        var result: [CoachMetricSnapshot] = []
        if let sleep = average(focus.compactMap { $0.sleep.map { $0.asleep / 3600 } }) {
            result.append(.init(title: "\(label)sleep".capitalizedFirst, unit: "h", current: sleep,
                                previous: average(baseline.compactMap { $0.sleep.map { $0.asleep / 3600 } }),
                                higherIsBetter: true, decimals: 1, signed: false))
        }
        if let readiness = average(focus.compactMap { $0.readiness.map { Double($0.score) } }) {
            result.append(.init(title: "\(label)readiness".capitalizedFirst, unit: "", current: readiness,
                                previous: average(baseline.compactMap { $0.readiness.map { Double($0.score) } }),
                                higherIsBetter: true, decimals: 0, signed: false))
        }
        return result
    }

    // MARK: Helpers

    private static let dateFormat = Date.ISO8601FormatStyle().year().month().day()

    private func round1(_ value: Double?) -> Double? { value.map { ($0 * 10).rounded() / 10 } }

    private func day(from record: DayRecord, inFocus: Bool) -> CoachContext.Day {
        CoachContext.Day(
            date: record.day.formatted(Self.dateFormat),
            period: inFocus ? "focus" : "baseline",
            caloriesConsumed: Int(record.consumed),
            proteinG: Int(record.proteinG),
            carbsG: Int(record.carbsG),
            fatG: Int(record.fatG),
            basalEnergy: Int(record.basal),
            activeEnergy: Int(record.active),
            totalBurned: Int(record.burned),
            netDeficit: Int(record.net),
            basalIsEstimated: record.basalIsEstimated,
            mealsLogged: record.mealCount,
            workouts: record.workoutCount,
            workoutMinutes: Int(record.workoutMinutes),
            weightKg: round1(record.weightKg),
            bodyFatPercent: round1(record.bodyFatPercent),
            leanMassKg: round1(record.leanMassKg),
            isToday: Calendar.current.isDateInToday(record.day)
        )
    }

    private func mealLog(_ meal: MealEntry) -> CoachContext.MealLog {
        let totals = meal.totals
        return CoachContext.MealLog(
            date: meal.timestamp.formatted(Self.dateFormat),
            time: meal.timestamp.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute()),
            mealType: meal.mealType.rawValue,
            title: meal.title,
            calories: Int(totals.calories),
            proteinG: Int(totals.proteinG),
            items: meal.sortedItems.map { "\($0.name) (\($0.portion), \(Int($0.calories)) kcal)" }
        )
    }

    private func caloriesByMealType(_ meals: [MealEntry], loggedDays: Int) -> [String: Int] {
        guard loggedDays > 0 else { return [:] }
        let grouped = Dictionary(grouping: meals, by: \.mealTypeRaw)
        return grouped.mapValues { group in
            Int(group.reduce(0) { $0 + $1.totals.calories } / Double(loggedDays))
        }
    }

    private func lateNightCalories(_ meals: [MealEntry], loggedDays: Int) -> Int {
        guard loggedDays > 0 else { return 0 }
        let late = meals.filter { Calendar.current.component(.hour, from: $0.timestamp) >= 21 }
        return Int(late.reduce(0) { $0 + $1.totals.calories } / Double(loggedDays))
    }

    private func topFoods(_ meals: [MealEntry], limit: Int = 10) -> [CoachContext.FoodFrequency] {
        let items = meals.flatMap(\.items)
        let grouped = Dictionary(grouping: items) { $0.name.lowercased() }
        return grouped.values
            .sorted { $0.count > $1.count }
            .prefix(limit)
            .compactMap { group in
                guard let first = group.first else { return nil }
                let avg = group.reduce(0) { $0 + $1.calories } / Double(group.count)
                return .init(name: first.name, timesLogged: group.count, avgCalories: Int(avg))
            }
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

extension DayRecord {
    init(_ summary: DailySummary) {
        self.init(
            day: summary.day,
            consumed: summary.consumedCalories,
            proteinG: summary.proteinG,
            carbsG: summary.carbsG,
            fatG: summary.fatG,
            basal: summary.basalEnergy,
            active: summary.activeEnergy,
            basalIsEstimated: summary.basalIsEstimated,
            mealCount: summary.mealCount,
            workoutCount: summary.workoutCount,
            workoutMinutes: summary.workoutMinutes,
            weightKg: summary.weightKg,
            bodyFatPercent: summary.bodyFatPercent,
            leanMassKg: summary.leanMassKg
        )
    }
}
