import Foundation

enum CoachReportKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case daily, weekly, monthly, question

    var id: String { rawValue }

    var title: String {
        switch self {
        case .daily: "Daily"
        case .weekly: "Weekly"
        case .monthly: "Monthly"
        case .question: "Ask"
        }
    }

    var symbol: String {
        switch self {
        case .daily: "sun.max.fill"
        case .weekly: "calendar"
        case .monthly: "calendar.badge.clock"
        case .question: "bubble.left.and.text.bubble.right.fill"
        }
    }
}

/// Value-type copy of one `DailySummary`, so analysis is pure and testable.
struct DayRecord: Equatable, Sendable {
    let day: Date
    var consumed: Double = 0
    var proteinG: Double = 0
    var carbsG: Double = 0
    var fatG: Double = 0
    var basal: Double = 0
    var active: Double = 0
    var basalIsEstimated = false
    var mealCount = 0
    var workoutCount = 0
    var workoutMinutes: Double = 0
    var weightKg: Double?
    var bodyFatPercent: Double?
    var leanMassKg: Double?

    var burned: Double { basal + active }
    var net: Double { burned - consumed }
    var isLogged: Bool { mealCount > 0 }
}

struct GoalsSnapshot: Equatable, Sendable {
    let calorieTarget: Double
    let proteinTargetG: Double
    let targetDeficit: Double

    /// Intake within 80–105% of target counts as "on target".
    func isOnCalorieTarget(_ intake: Double) -> Bool {
        guard calorieTarget > 0 else { return false }
        return intake >= calorieTarget * 0.8 && intake <= calorieTarget * 1.05
    }

    func isOnProteinTarget(_ protein: Double) -> Bool {
        proteinTargetG > 0 && protein >= proteinTargetG * 0.9
    }
}

/// Aggregates for a date range. Intake-based averages only use days with logged meals.
struct PeriodStats: Encodable, Equatable, Sendable {
    let startDate: String
    let endDate: String
    let days: Int
    let loggedDays: Int
    let avgIntake: Double
    let avgProteinG: Double
    let avgBurned: Double
    let avgActive: Double
    let avgDeficit: Double
    let totalDeficit: Double
    let calorieTargetRate: Double
    let proteinTargetRate: Double
    let loggingRate: Double
    let workouts: Int
    let workoutMinutes: Double
    let weightStartKg: Double?
    let weightEndKg: Double?
    let weightChangeKg: Double?
    let bodyFatChangePct: Double?
    let leanMassChangeKg: Double?
    let latestBodyFatPercent: Double?

    static func make(_ records: [DayRecord], goals: GoalsSnapshot) -> PeriodStats {
        let logged = records.filter(\.isLogged)
        let format = Date.ISO8601FormatStyle().year().month().day()
        let weights = records.compactMap(\.weightKg)
        let fats = records.compactMap(\.bodyFatPercent)
        let leans = records.compactMap(\.leanMassKg)

        return PeriodStats(
            startDate: records.first?.day.formatted(format) ?? "",
            endDate: records.last?.day.formatted(format) ?? "",
            days: records.count,
            loggedDays: logged.count,
            avgIntake: average(logged.map(\.consumed)),
            avgProteinG: average(logged.map(\.proteinG)),
            avgBurned: average(records.map(\.burned)),
            avgActive: average(records.map(\.active)),
            avgDeficit: average(logged.map(\.net)),
            totalDeficit: logged.reduce(0) { $0 + $1.net },
            calorieTargetRate: rate(logged) { goals.isOnCalorieTarget($0.consumed) },
            proteinTargetRate: rate(logged) { goals.isOnProteinTarget($0.proteinG) },
            loggingRate: records.isEmpty ? 0 : Double(logged.count) / Double(records.count),
            workouts: records.reduce(0) { $0 + $1.workoutCount },
            workoutMinutes: records.reduce(0) { $0 + $1.workoutMinutes },
            weightStartKg: weights.first,
            weightEndKg: weights.last,
            weightChangeKg: change(weights),
            bodyFatChangePct: change(fats),
            leanMassChangeKg: change(leans),
            latestBodyFatPercent: fats.last
        )
    }

    private static func average(_ values: [Double]) -> Double {
        values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
    }

    private static func rate(_ records: [DayRecord], _ predicate: (DayRecord) -> Bool) -> Double {
        records.isEmpty ? 0 : Double(records.filter(predicate).count) / Double(records.count)
    }

    private static func change(_ values: [Double]) -> Double? {
        guard values.count >= 2, let first = values.first, let last = values.last else { return nil }
        return last - first
    }
}

/// A single number shown in the progress grid, frozen at report time.
struct CoachMetricSnapshot: Codable, Hashable, Sendable, Identifiable {
    var id: String { title }
    let title: String
    let unit: String
    let current: Double
    let previous: Double?
    /// nil = neutral (no good/bad colouring).
    let higherIsBetter: Bool?
    let decimals: Int
    /// Show the value with an explicit +/− sign (for changes).
    let signed: Bool

    enum Trend: Equatable { case better, worse, same, neutral }

    var delta: Double? { previous.map { current - $0 } }

    var trend: Trend {
        guard let delta, let higherIsBetter else { return .neutral }
        let threshold = decimals == 0 ? 0.5 : 0.05
        if abs(delta) < threshold { return .same }
        return (delta > 0) == higherIsBetter ? .better : .worse
    }

    func formatted(_ value: Double) -> String {
        let number = value.formatted(.number.precision(.fractionLength(decimals)))
        let sign = signed && value > 0 ? "+" : ""
        return unit == "%" ? "\(sign)\(number)%" : "\(sign)\(number) \(unit)".trimmingCharacters(in: .whitespaces)
    }
}

enum ProgressAnalyzer {
    /// Metrics comparing the focus period with the baseline period.
    static func metrics(focus: PeriodStats, baseline: PeriodStats?, kind: CoachReportKind) -> [CoachMetricSnapshot] {
        let hasBaseline = (baseline?.days ?? 0) > 0
        let base = hasBaseline ? baseline : nil

        var result: [CoachMetricSnapshot] = [
            .init(title: kind == .daily ? "Intake" : "Avg intake", unit: "kcal", current: focus.avgIntake,
                  previous: base?.avgIntake, higherIsBetter: nil, decimals: 0, signed: false),
            .init(title: kind == .daily ? "Deficit" : "Avg deficit", unit: "kcal", current: focus.avgDeficit,
                  previous: base?.avgDeficit, higherIsBetter: true, decimals: 0, signed: true),
            .init(title: kind == .daily ? "Protein" : "Avg protein", unit: "g", current: focus.avgProteinG,
                  previous: base?.avgProteinG, higherIsBetter: true, decimals: 0, signed: false),
            .init(title: kind == .daily ? "Active" : "Avg active", unit: "kcal", current: focus.avgActive,
                  previous: base?.avgActive, higherIsBetter: true, decimals: 0, signed: false),
        ]

        guard kind != .daily else { return result }

        result += [
            .init(title: "Calorie target days", unit: "%", current: focus.calorieTargetRate * 100,
                  previous: base.map { $0.calorieTargetRate * 100 }, higherIsBetter: true, decimals: 0, signed: false),
            .init(title: "Protein target days", unit: "%", current: focus.proteinTargetRate * 100,
                  previous: base.map { $0.proteinTargetRate * 100 }, higherIsBetter: true, decimals: 0, signed: false),
            .init(title: "Days logged", unit: "%", current: focus.loggingRate * 100,
                  previous: base.map { $0.loggingRate * 100 }, higherIsBetter: true, decimals: 0, signed: false),
            .init(title: "Workouts", unit: "", current: Double(focus.workouts),
                  previous: base.map { Double($0.workouts) }, higherIsBetter: true, decimals: 0, signed: false),
        ]
        if let change = focus.weightChangeKg {
            result.append(.init(title: "Weight change", unit: "kg", current: change,
                                previous: base?.weightChangeKg, higherIsBetter: false, decimals: 1, signed: true))
        }
        if let change = focus.bodyFatChangePct {
            result.append(.init(title: "Body fat change", unit: "%", current: change,
                                previous: base?.bodyFatChangePct, higherIsBetter: false, decimals: 1, signed: true))
        }
        if let change = focus.leanMassChangeKg {
            result.append(.init(title: "Lean mass change", unit: "kg", current: change,
                                previous: base?.leanMassChangeKg, higherIsBetter: true, decimals: 1, signed: true))
        }
        return result
    }
}

/// Which days a report covers.
struct CoachPeriods: Equatable, Sendable {
    let focus: [Date]
    let baseline: [Date]
    let label: String
    let planLabel: String

    static func make(for kind: CoachReportKind, now: Date = .now, calendar: Calendar = .current) -> CoachPeriods {
        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let short = Date.FormatStyle().month(.abbreviated).day()

        switch kind {
        case .daily:
            // In the evening, review today and plan tomorrow; otherwise review yesterday and plan today.
            let reviewToday = calendar.component(.hour, from: now) >= 20
            let focusDay = reviewToday ? today : yesterday
            let baselineEnd = calendar.date(byAdding: .day, value: -1, to: focusDay) ?? focusDay
            return CoachPeriods(
                focus: [focusDay],
                baseline: calendar.days(endingOn: baselineEnd, count: 7),
                label: "\(reviewToday ? "Today" : "Yesterday"), \(focusDay.formatted(short)) vs 7-day average",
                planLabel: reviewToday ? "Plan for tomorrow" : "Plan for today"
            )
        case .weekly, .monthly:
            let length = kind == .weekly ? 7 : 30
            let focus = calendar.days(endingOn: yesterday, count: length)
            let baselineEnd = calendar.date(byAdding: .day, value: -length, to: yesterday) ?? yesterday
            let range = "\(focus.first?.formatted(short) ?? "") – \(focus.last?.formatted(short) ?? "")"
            return CoachPeriods(
                focus: focus,
                baseline: calendar.days(endingOn: baselineEnd, count: length),
                label: "\(range) vs previous \(kind == .weekly ? "week" : "30 days")",
                planLabel: kind == .weekly ? "Focus for the coming week" : "Focus for the coming month"
            )
        case .question:
            return CoachPeriods(
                focus: calendar.days(endingOn: today, count: 14),
                baseline: [],
                label: "Last 14 days",
                planLabel: "Plan"
            )
        }
    }
}
