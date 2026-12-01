import Foundation

// MARK: - Sleep

enum SleepStage: Equatable, Sendable {
    case inBed, asleepUnspecified, awake, core, deep, rem

    var isAsleep: Bool {
        switch self {
        case .asleepUnspecified, .core, .deep, .rem: true
        case .inBed, .awake: false
        }
    }
}

/// One raw sleep sample from Apple Health.
struct SleepSegment: Equatable, Sendable {
    let start: Date
    let end: Date
    let stage: SleepStage
    let source: String

    var duration: TimeInterval { end.timeIntervalSince(start) }
}

/// One night of sleep, assigned to the calendar day you woke up.
struct SleepNight: Equatable, Sendable {
    let wakeDay: Date
    let start: Date
    let end: Date
    let asleep: TimeInterval
    let awake: TimeInterval
    let awakenings: Int
    let deep: TimeInterval
    let rem: TimeInterval
    let core: TimeInterval
    let source: String

    var hasStages: Bool { deep + rem + core > 0 }
    var midpoint: Date { start.addingTimeInterval(end.timeIntervalSince(start) / 2) }
}

enum SleepNightBuilder {
    /// Groups samples into nights. Each app is handled separately (Watch, iPhone and sleep apps
    /// often record the same night), then the best source per night is kept: the one with
    /// sleep stages, then the most time asleep. Sessions under 1 hour asleep (naps) are ignored.
    static func nights(from segments: [SleepSegment], calendar: Calendar = .current) -> [Date: SleepNight] {
        let bySource = Dictionary(grouping: segments, by: \.source)
        var best: [Date: SleepNight] = [:]

        for (source, samples) in bySource {
            for session in sessions(samples.sorted { $0.start < $1.start }) {
                guard let night = makeNight(session, source: source, calendar: calendar), night.asleep >= 3600 else { continue }
                if let current = best[night.wakeDay], !isBetter(night, than: current) { continue }
                best[night.wakeDay] = night
            }
        }
        return best
    }

    private static func isBetter(_ candidate: SleepNight, than current: SleepNight) -> Bool {
        if candidate.hasStages != current.hasStages { return candidate.hasStages }
        return candidate.asleep > current.asleep
    }

    /// Splits sorted samples wherever there's a gap of more than 2 hours.
    private static func sessions(_ samples: [SleepSegment]) -> [[SleepSegment]] {
        var result: [[SleepSegment]] = []
        var current: [SleepSegment] = []
        var currentEnd = Date.distantPast
        for sample in samples {
            if !current.isEmpty && sample.start.timeIntervalSince(currentEnd) > 2 * 3600 {
                result.append(current)
                current = []
            }
            current.append(sample)
            currentEnd = max(currentEnd, sample.end)
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    private static func makeNight(_ session: [SleepSegment], source: String, calendar: Calendar) -> SleepNight? {
        let asleepSamples = session.filter(\.stage.isAsleep)
        guard let start = asleepSamples.map(\.start).min(), let end = asleepSamples.map(\.end).max() else { return nil }
        func total(_ stage: SleepStage) -> TimeInterval {
            session.filter { $0.stage == stage }.reduce(0) { $0 + $1.duration }
        }
        let awakeInside = session.filter { $0.stage == .awake && $0.start >= start && $0.end <= end }
        return SleepNight(
            wakeDay: calendar.startOfDay(for: end),
            start: start,
            end: end,
            asleep: asleepSamples.reduce(0) { $0 + $1.duration },
            awake: awakeInside.reduce(0) { $0 + $1.duration },
            awakenings: awakeInside.filter { $0.duration >= 120 }.count,
            deep: total(.deep),
            rem: total(.rem),
            core: total(.core),
            source: source
        )
    }
}

struct ScoreComponent: Identifiable, Equatable, Sendable {
    var id: String { title }
    let title: String
    let points: Double
    let maxPoints: Double
    let detail: String

    var fraction: Double { maxPoints > 0 ? points / maxPoints : 0 }
}

struct SleepScore: Equatable, Sendable {
    let total: Int
    let components: [ScoreComponent]

    var label: String {
        switch total {
        case 90...: "Excellent"
        case 80..<90: "Good"
        case 60..<80: "Fair"
        default: "Poor"
        }
    }
}

enum SleepScorer {
    static let targetHours = 7.5

    /// Duration (50) + bedtime consistency vs previous nights (30) + interruptions (20).
    static func score(_ night: SleepNight, previous: [SleepNight], calendar: Calendar = .current) -> SleepScore {
        let hours = night.asleep / 3600
        let durationPoints: Double = hours >= targetHours
            ? (hours > 10 ? 45 : 50)
            : max(0, 50 - (targetHours - hours) * 12)

        let bedtime = bedtimePoints(night, previous: previous, calendar: calendar)

        let awakeMinutes = night.awake / 60
        let interruptionPoints = min(20, max(0, 20 - Double(max(0, night.awakenings - 3)) * 2 - max(0, awakeMinutes - 20) / 2))

        let components = [
            ScoreComponent(title: "Duration", points: durationPoints, maxPoints: 50,
                           detail: "\(formatDuration(night.asleep)) asleep (target \(targetHours.formatted())h)"),
            bedtime,
            ScoreComponent(title: "Interruptions", points: interruptionPoints, maxPoints: 20,
                           detail: "\(night.awakenings) awakenings, \(Int(awakeMinutes)) min awake"),
        ]
        let total = Int(components.reduce(0) { $0 + $1.points }.rounded())
        return SleepScore(total: min(100, max(0, total)), components: components)
    }

    private static func bedtimePoints(_ night: SleepNight, previous: [SleepNight], calendar: Calendar) -> ScoreComponent {
        guard previous.count >= 3 else {
            return ScoreComponent(title: "Bedtime", points: 24, maxPoints: 30, detail: "Needs a few more nights to judge consistency")
        }
        let average = previous.map { midpointMinutes($0, calendar: calendar) }.reduce(0, +) / Double(previous.count)
        let deviation = abs(midpointMinutes(night, calendar: calendar) - average)
        let points = deviation <= 30 ? 30 : max(0, 30 - (deviation - 30) / 4)
        return ScoreComponent(title: "Bedtime", points: points, maxPoints: 30,
                              detail: "Sleep midpoint \(Int(deviation)) min from your usual")
    }

    /// Minutes from the noon before waking to the sleep midpoint (avoids midnight wrap-around).
    static func midpointMinutes(_ night: SleepNight, calendar: Calendar) -> Double {
        let reference = night.wakeDay.addingTimeInterval(-12 * 3600)
        return night.midpoint.timeIntervalSince(reference) / 60
    }
}

func formatDuration(_ interval: TimeInterval) -> String {
    let minutes = Int((interval / 60).rounded())
    return "\(minutes / 60)h \(minutes % 60)m"
}

// MARK: - Readiness

struct Readiness: Equatable, Sendable {
    let score: Int
    let components: [ScoreComponent]

    var label: String {
        switch score {
        case 80...: "Ready"
        case 60..<80: "Moderate"
        default: "Recover"
        }
    }

    var advice: String {
        switch score {
        case 80...: "Good day for a hard workout. Your body is recovered."
        case 60..<80: "Train at moderate intensity and keep protein high."
        default: "Prioritise recovery: lighter training, more sleep, avoid a very large deficit today."
        }
    }
}

enum ReadinessScorer {
    /// HRV vs baseline (40) + resting HR vs baseline (25) + sleep score (25) + yesterday's load (10).
    /// Missing components are left out and the rest re-weighted. Returns nil without enough data.
    static func score(
        hrv: Double?, hrvBaseline: [Double],
        restingHR: Double?, restingHRBaseline: [Double],
        sleepScore: Int?,
        yesterdayActive: Double?, activeBaseline: [Double]
    ) -> Readiness? {
        var components: [ScoreComponent] = []

        if let hrv, let base = stats(hrvBaseline) {
            let (mean, sd) = base
            let z = (hrv - mean) / sd
            components.append(ScoreComponent(
                title: "HRV", points: clamp(0.75 + 0.15 * z) * 40, maxPoints: 40,
                detail: "\(Int(hrv.rounded())) ms vs your \(Int(mean.rounded())) ms normal"
            ))
        }
        if let restingHR, let base = stats(restingHRBaseline) {
            let (mean, sd) = base
            let z = (restingHR - mean) / sd
            components.append(ScoreComponent(
                title: "Resting heart rate", points: clamp(0.75 - 0.15 * z) * 25, maxPoints: 25,
                detail: "\(Int(restingHR.rounded())) bpm vs your \(Int(mean.rounded())) bpm normal"
            ))
        }
        if let sleepScore {
            components.append(ScoreComponent(
                title: "Sleep", points: Double(sleepScore) / 100 * 25, maxPoints: 25,
                detail: "Sleep score \(sleepScore)"
            ))
        }
        if let yesterdayActive, let base = stats(activeBaseline), base.0 > 0 {
            let mean = base.0
            let ratio = yesterdayActive / mean
            let fraction = ratio <= 1.2 ? 1 : max(0.3, 1 - (ratio - 1.2) * 0.7)
            components.append(ScoreComponent(
                title: "Yesterday's load", points: fraction * 10, maxPoints: 10,
                detail: "\(Int(yesterdayActive)) kcal active (\(Int((ratio * 100).rounded()))% of usual)"
            ))
        }

        let available = components.reduce(0) { $0 + $1.maxPoints }
        let hasHeartData = components.contains { $0.title == "HRV" || $0.title == "Resting heart rate" }
        guard available >= 50, hasHeartData else { return nil }
        let earned = components.reduce(0) { $0 + $1.points }
        return Readiness(score: Int((earned / available * 100).rounded()), components: components)
    }

    /// Mean and standard deviation; needs at least 5 days. SD floored at 10% of the mean.
    private static func stats(_ values: [Double]) -> (Double, Double)? {
        guard values.count >= 5 else { return nil }
        let mean = values.reduce(0, +) / Double(values.count)
        let variance = values.reduce(0) { $0 + pow($1 - mean, 2) } / Double(values.count)
        return (mean, max(sqrt(variance), mean * 0.1, 0.0001))
    }

    private static func clamp(_ value: Double) -> Double { min(1, max(0, value)) }
}

/// Everything recovery-related for one day.
struct RecoveryDay: Equatable, Sendable {
    let day: Date
    let sleep: SleepNight?
    let sleepScore: SleepScore?
    let readiness: Readiness?
    let hrv: Double?
    let restingHR: Double?
}
