import Foundation

struct NutritionTotals: Equatable, Sendable, Codable {
    var calories: Double = 0
    var proteinG: Double = 0
    var carbsG: Double = 0
    var fatG: Double = 0

    static let zero = NutritionTotals()

    static func sum(_ values: [NutritionTotals]) -> NutritionTotals {
        values.reduce(.zero, +)
    }

    static func + (lhs: NutritionTotals, rhs: NutritionTotals) -> NutritionTotals {
        NutritionTotals(
            calories: lhs.calories + rhs.calories,
            proteinG: lhs.proteinG + rhs.proteinG,
            carbsG: lhs.carbsG + rhs.carbsG,
            fatG: lhs.fatG + rhs.fatG
        )
    }
}

/// TDEE = basal + active. Positive `net` means a calorie deficit.
struct EnergyBalance: Equatable, Sendable {
    enum Status: Equatable, Sendable { case deficit, surplus, balanced }

    let consumed: Double
    let basal: Double
    let active: Double

    var totalBurned: Double { basal + active }
    var net: Double { totalBurned - consumed }
    var magnitude: Double { abs(net) }

    /// Within ±25 kcal is treated as maintenance.
    var status: Status {
        if abs(net) < 25 { return .balanced }
        return net > 0 ? .deficit : .surplus
    }

    /// 1 kg of body fat ≈ 7700 kcal.
    var estimatedFatChangeKg: Double { -net / 7700 }
}

enum EnergySampleClassifier {
    /// A sample is a "daily snapshot" when it holds a day-sized amount of energy in a short
    /// window — e.g. a scale app writing "BMR 1,850 kcal" at 7:42 AM. Real continuous data
    /// (Apple Watch, iPhone) arrives as many small samples well under ~300 kcal/hour.
    static func isDailySnapshot(kcal: Double, duration: TimeInterval) -> Bool {
        guard kcal >= 300 else { return false }
        let hours = max(duration / 3600, 1.0 / 60)
        return kcal / hours > 300
    }
}

enum BasalEstimator {
    struct Result: Equatable, Sendable {
        let value: Double
        let isEstimated: Bool
    }

    /// Resolves the basal energy used for the day.
    /// - Uses Apple Health data when present.
    /// - Falls back to the configured BMR (pro-rated for "today" unless projecting).
    /// - Optionally projects today's partial basal to a full day.
    static func resolve(
        healthKitBasal: Double,
        fallbackBMR: Double,
        day: Date,
        now: Date = .now,
        project: Bool,
        calendar: Calendar = .current
    ) -> Result {
        let fraction = elapsedFraction(of: day, now: now, calendar: calendar)
        let isToday = fraction < 1

        if healthKitBasal > 0 {
            guard isToday, project else { return Result(value: healthKitBasal, isEstimated: false) }
            // Too early in the day to project reliably: use the fallback BMR.
            guard fraction >= 0.25 else { return Result(value: max(healthKitBasal, fallbackBMR), isEstimated: true) }
            return Result(value: healthKitBasal / fraction, isEstimated: true)
        }

        guard fallbackBMR > 0 else { return Result(value: 0, isEstimated: false) }
        let value = (isToday && !project) ? fallbackBMR * fraction : fallbackBMR
        return Result(value: value, isEstimated: true)
    }

    /// 0...1 portion of `day` that has elapsed at `now`. Past days return 1, future days 0.
    static func elapsedFraction(of day: Date, now: Date, calendar: Calendar = .current) -> Double {
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return 1 }
        if now >= end { return 1 }
        if now <= start { return 0 }
        return now.timeIntervalSince(start) / end.timeIntervalSince(start)
    }
}

extension Calendar {
    func dayInterval(for date: Date) -> DateInterval {
        let start = startOfDay(for: date)
        let end = self.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        return DateInterval(start: start, end: end)
    }

    /// The `count` days ending at `lastDay` (inclusive), oldest first.
    func days(endingOn lastDay: Date, count: Int) -> [Date] {
        let end = startOfDay(for: lastDay)
        return (0..<max(count, 0)).reversed().compactMap { offset in
            date(byAdding: .day, value: -offset, to: end)
        }
    }
}
