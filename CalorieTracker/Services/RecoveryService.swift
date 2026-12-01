import Foundation

/// Computes sleep scores and readiness from Apple Health sleep, HRV, resting HR and activity.
/// Apple doesn't expose its own Sleep Score to apps, so these are calculated here.
final class RecoveryService: Sendable {
    private let health: HealthDataProviding

    init(health: HealthDataProviding) {
        self.health = health
    }

    func recovery(for days: [Date], calendar: Calendar = .current) async -> [Date: RecoveryDay] {
        let keys = days.map { calendar.startOfDay(for: $0) }
        guard let first = keys.min(), let last = keys.max(), health.isAvailable else { return [:] }

        let end = calendar.date(byAdding: .day, value: 1, to: last) ?? last
        let baselineStart = calendar.date(byAdding: .day, value: -30, to: first) ?? first
        let sleepStart = calendar.date(byAdding: .day, value: -14, to: first) ?? first
        let provider = health

        // Missing permissions return empty data rather than errors, so each piece degrades independently.
        async let nights = (try? provider.sleepNights(in: DateInterval(start: sleepStart, end: end))) ?? [:]
        async let hrv = (try? provider.dailyAverages(.heartRateVariability, in: DateInterval(start: baselineStart, end: end))) ?? [:]
        async let rhr = (try? provider.dailyAverages(.restingHeartRate, in: DateInterval(start: baselineStart, end: end))) ?? [:]
        async let active = (try? provider.dailyActiveEnergy(in: DateInterval(start: baselineStart, end: end))) ?? [:]
        let (sleepByDay, hrvByDay, rhrByDay, activeByDay) = await (nights, hrv, rhr, active)

        var result: [Date: RecoveryDay] = [:]
        for day in keys {
            result[day] = Self.makeDay(day, nights: sleepByDay, hrv: hrvByDay, rhr: rhrByDay, active: activeByDay, calendar: calendar)
        }
        return result
    }

    static func makeDay(
        _ day: Date,
        nights: [Date: SleepNight],
        hrv: [Date: Double],
        rhr: [Date: Double],
        active: [Date: Double],
        calendar: Calendar
    ) -> RecoveryDay {
        func window(_ values: [Date: Double], days count: Int, endingBefore end: Date) -> [Double] {
            guard let start = calendar.date(byAdding: .day, value: -count, to: end) else { return [] }
            return values.filter { $0.key >= start && $0.key < end }.map(\.value)
        }

        let night = nights[day]
        let previousNights = nights
            .filter { $0.key < day && $0.key >= (calendar.date(byAdding: .day, value: -14, to: day) ?? day) }
            .map(\.value)
        let sleepScore = night.map { SleepScorer.score($0, previous: previousNights, calendar: calendar) }

        let yesterday = calendar.date(byAdding: .day, value: -1, to: day) ?? day
        let readiness = ReadinessScorer.score(
            hrv: hrv[day],
            hrvBaseline: window(hrv, days: 30, endingBefore: day),
            restingHR: rhr[day],
            restingHRBaseline: window(rhr, days: 30, endingBefore: day),
            sleepScore: sleepScore?.total,
            yesterdayActive: active[yesterday],
            activeBaseline: window(active, days: 14, endingBefore: yesterday)
        )
        return RecoveryDay(day: day, sleep: night, sleepScore: sleepScore, readiness: readiness, hrv: hrv[day], restingHR: rhr[day])
    }
}
