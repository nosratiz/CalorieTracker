import Foundation

struct WorkoutSummary: Identifiable, Hashable, Sendable {
    let id: UUID
    let activityName: String
    let symbol: String
    let start: Date
    let duration: TimeInterval
    let calories: Double
    /// App that recorded the workout, e.g. "Workout", "EGYM", "Strava".
    let sourceName: String
}

/// One body measurement (e.g. from a Renpho smart scale synced to Apple Health).
struct BodyMeasurement: Equatable, Sendable {
    let value: Double
    let date: Date
    let sourceName: String
}

/// Latest smart-scale readings at or before the end of a day.
struct BodyComposition: Equatable, Sendable {
    var weightKg: BodyMeasurement?
    /// Fraction 0...1 as stored by HealthKit.
    var bodyFatFraction: BodyMeasurement?
    var leanMassKg: BodyMeasurement?
    var bmi: BodyMeasurement?

    static let empty = BodyComposition()

    var isEmpty: Bool { weightKg == nil && bodyFatFraction == nil && leanMassKg == nil && bmi == nil }

    var bodyFatPercent: Double? { bodyFatFraction.map { $0.value * 100 } }

    /// Fat mass from weight × body fat %, when both exist.
    var fatMassKg: Double? {
        guard let weight = weightKg?.value, let fat = bodyFatFraction?.value else { return nil }
        return weight * fat
    }

    /// Lean mass from HealthKit, or derived from weight and body fat %.
    var resolvedLeanMassKg: Double? {
        if let lean = leanMassKg?.value { return lean }
        guard let weight = weightKg?.value, let fat = bodyFatFraction?.value else { return nil }
        return weight * (1 - fat)
    }

    /// Most recent measurement, used for "Renpho · 7:42 AM" labels.
    var latest: BodyMeasurement? {
        [weightKg, bodyFatFraction, leanMassKg, bmi].compactMap { $0 }.max { $0.date < $1.date }
    }
}

struct EnergySource: Identifiable, Hashable, Sendable {
    var id: String { name }
    let name: String
    let kcal: Double
}

/// One day's energy total for a type, as Apple Health computes it, plus each app's raw share.
struct EnergyReading: Equatable, Sendable {
    /// De-duplicated total (Health app source priority). This is what the app uses.
    var total: Double
    /// Per-app totals before de-duplication.
    var sources: [EnergySource]
    /// Readings left out of the total because they are full-day estimates stamped at a single
    /// moment (e.g. a smart scale's BMR), not energy actually measured over time.
    var excluded: [EnergySource] = []

    static let zero = EnergyReading(total: 0, sources: [])

    /// Largest excluded full-day estimate, usable as a personalised BMR fallback.
    var dailyEstimate: Double? { excluded.map(\.kcal).max() }

    var sourceSum: Double { sources.reduce(0) { $0 + $1.kcal } }

    /// True when several apps wrote overlapping data and Health discarded duplicates.
    var hadOverlap: Bool { sources.count > 1 && sourceSum - total > 1 }
}

/// Raw Apple Health numbers for one calendar day.
struct HealthDaySnapshot: Equatable, Sendable {
    var day: Date
    var basal: EnergyReading
    var active: EnergyReading
    var workouts: [WorkoutSummary]
    var body: BodyComposition

    var basalEnergy: Double { basal.total }
    var activeEnergy: Double { active.total }
    var latestWeightKg: Double? { body.weightKg?.value }

    static func empty(for day: Date) -> HealthDaySnapshot {
        HealthDaySnapshot(day: day, basal: .zero, active: .zero, workouts: [], body: .empty)
    }
}

struct HourlyEnergy: Identifiable, Equatable, Sendable {
    var id: Date { hour }
    let hour: Date
    let kcal: Double
}

/// Activity rings + movement for one day.
struct ActivitySnapshot: Equatable, Sendable {
    var moveGoal: Double?
    var exerciseMinutes: Double
    var exerciseGoal: Double?
    var standHours: Double?
    var standGoal: Double?
    var steps: Double
    var hourly: [HourlyEnergy]
}

enum RecoveryMetric: Sendable {
    case heartRateVariability, restingHeartRate
}

/// What gets written to Apple Health for a logged meal.
struct MealHealthPayload: Sendable {
    let mealID: UUID
    let date: Date
    let title: String
    let nutrition: NutritionTotals
    let syncVersion: Int
}
