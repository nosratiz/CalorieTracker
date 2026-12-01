import Foundation
import HealthKit

enum HealthKitError: LocalizedError {
    case unavailable
    case writeNotAuthorized

    var errorDescription: String? {
        switch self {
        case .unavailable: "Apple Health isn't available on this device."
        case .writeNotAuthorized: "Writing nutrition to Apple Health isn't allowed. Enable it in the Health app → Sharing."
        }
    }
}

protocol HealthDataProviding: Sendable {
    var isAvailable: Bool { get }
    func needsAuthorization(includeWrite: Bool) async -> Bool
    func requestAuthorization(includeWrite: Bool) async throws
    func fetchDay(_ day: Date) async throws -> HealthDaySnapshot
    func fetchActivity(_ day: Date) async throws -> ActivitySnapshot
    /// Nights whose wake-up day falls in `interval`, keyed by wake day.
    func sleepNights(in interval: DateInterval) async throws -> [Date: SleepNight]
    /// Daily averages keyed by start of day.
    func dailyAverages(_ metric: RecoveryMetric, in interval: DateInterval) async throws -> [Date: Double]
    /// Daily active energy totals keyed by start of day.
    func dailyActiveEnergy(in interval: DateInterval) async throws -> [Date: Double]
    func canWriteNutrition() -> Bool
    func saveMeal(_ payload: MealHealthPayload) async throws
    func deleteMeal(id: UUID) async throws
}

final class HealthKitService: HealthDataProviding {
    private let store = HKHealthStore()
    private static let mealIDKey = "CalorieTrackerMealID"

    private let readTypes: Set<HKObjectType> = [
        HKQuantityType(.activeEnergyBurned),
        HKQuantityType(.basalEnergyBurned),
        HKQuantityType(.bodyMass),
        HKQuantityType(.bodyFatPercentage),
        HKQuantityType(.leanBodyMass),
        HKQuantityType(.bodyMassIndex),
        HKQuantityType(.stepCount),
        HKQuantityType(.appleExerciseTime),
        HKQuantityType(.heartRateVariabilitySDNN),
        HKQuantityType(.restingHeartRate),
        HKCategoryType(.sleepAnalysis),
        HKObjectType.activitySummaryType(),
        HKObjectType.workoutType(),
    ]

    private let nutritionTypes: [HKQuantityType] = [
        HKQuantityType(.dietaryEnergyConsumed),
        HKQuantityType(.dietaryProtein),
        HKQuantityType(.dietaryCarbohydrates),
        HKQuantityType(.dietaryFatTotal),
    ]

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    // MARK: Authorization

    func needsAuthorization(includeWrite: Bool) async -> Bool {
        guard isAvailable else { return false }
        let share: Set<HKSampleType> = includeWrite ? Set(nutritionTypes) : []
        let status = try? await store.statusForAuthorizationRequest(toShare: share, read: readTypes)
        return status == .shouldRequest
    }

    func requestAuthorization(includeWrite: Bool) async throws {
        guard isAvailable else { throw HealthKitError.unavailable }
        let share: Set<HKSampleType> = includeWrite ? Set(nutritionTypes) : []
        try await store.requestAuthorization(toShare: share, read: readTypes)
    }

    func canWriteNutrition() -> Bool {
        guard isAvailable else { return false }
        return nutritionTypes.allSatisfy { store.authorizationStatus(for: $0) == .sharingAuthorized }
    }

    // MARK: Reading

    func fetchDay(_ day: Date) async throws -> HealthDaySnapshot {
        guard isAvailable else { throw HealthKitError.unavailable }
        let interval = Calendar.current.dayInterval(for: day)

        async let basal = dailyEnergyExcludingSnapshots(.basalEnergyBurned, in: interval)
        // Active energy is never filtered: one workout sample can legitimately exceed 300 kcal/hour.
        async let active = dailyEnergy(
            .activeEnergyBurned,
            predicate: HKQuery.predicateForSamples(withStart: interval.start, end: interval.end),
            anchor: interval.start
        )
        async let workouts = workouts(in: interval)
        async let body = bodyComposition(before: interval.end)

        return try await HealthDaySnapshot(
            day: interval.start,
            basal: basal,
            active: active,
            workouts: workouts,
            body: body
        )
    }

    /// Smart scales like Renpho write these to Apple Health; we read the latest of each.
    private func bodyComposition(before end: Date) async throws -> BodyComposition {
        async let weight = latestMeasurement(.bodyMass, unit: .gramUnit(with: .kilo), before: end)
        async let fat = latestMeasurement(.bodyFatPercentage, unit: .percent(), before: end)
        async let lean = latestMeasurement(.leanBodyMass, unit: .gramUnit(with: .kilo), before: end)
        async let bmi = latestMeasurement(.bodyMassIndex, unit: .count(), before: end)
        return try await BodyComposition(weightKg: weight, bodyFatFraction: fat, leanMassKg: lean, bmi: bmi)
    }

    /// Daily total computed the same way as the Health app: a statistics collection bucketed
    /// at midnight (samples spanning midnight are split proportionally) and merged across
    /// apps by the user's source priority, so Watch + iPhone + scale apps aren't double counted.
    /// Like `dailyEnergy`, but first removes "snapshot" samples: full-day estimates written as a
    /// single short sample (smart scales commonly save their BMR this way), which Health would
    /// otherwise add on top of the Watch's continuous data.
    private func dailyEnergyExcludingSnapshots(
        _ identifier: HKQuantityTypeIdentifier,
        in interval: DateInterval
    ) async throws -> EnergyReading {
        let datePredicate = HKQuery.predicateForSamples(withStart: interval.start, end: interval.end)
        let snapshots = try await snapshotSamples(identifier, predicate: datePredicate)
        guard !snapshots.isEmpty else {
            return try await dailyEnergy(identifier, predicate: datePredicate, anchor: interval.start)
        }

        let excludeIDs = HKQuery.predicateForObjects(with: Set(snapshots.map(\.uuid)))
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            datePredicate,
            NSCompoundPredicate(notPredicateWithSubpredicate: excludeIDs),
        ])
        var reading = try await dailyEnergy(identifier, predicate: predicate, anchor: interval.start)
        reading.excluded = snapshots.map {
            EnergySource(
                name: $0.sourceRevision.source.name,
                kcal: $0.quantity.doubleValue(for: .kilocalorie())
            )
        }
        return reading
    }

    private func snapshotSamples(
        _ identifier: HKQuantityTypeIdentifier,
        predicate: NSPredicate
    ) async throws -> [HKQuantitySample] {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(identifier), predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        do {
            return try await descriptor.result(for: store).filter {
                EnergySampleClassifier.isDailySnapshot(
                    kcal: $0.quantity.doubleValue(for: .kilocalorie()),
                    duration: $0.endDate.timeIntervalSince($0.startDate)
                )
            }
        } catch let error as HKError where error.code == .errorNoData {
            return []
        }
    }

    private func dailyEnergy(
        _ identifier: HKQuantityTypeIdentifier,
        predicate: NSPredicate,
        anchor: Date
    ) async throws -> EnergyReading {
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(identifier), predicate: predicate),
            options: [.cumulativeSum, .separateBySource],
            anchorDate: anchor,
            intervalComponents: DateComponents(day: 1)
        )
        let collection: HKStatisticsCollection
        do {
            collection = try await descriptor.result(for: store)
        } catch let error as HKError where error.code == .errorNoData {
            return .zero
        }
        guard let statistics = collection.statistics(for: anchor) else { return .zero }

        let kcal = HKUnit.kilocalorie()
        let sources = (statistics.sources ?? [])
            .map { EnergySource(name: $0.name, kcal: statistics.sumQuantity(for: $0)?.doubleValue(for: kcal) ?? 0) }
            .filter { $0.kcal > 0 }
            .sorted { $0.kcal > $1.kcal }
        return EnergyReading(total: statistics.sumQuantity()?.doubleValue(for: kcal) ?? 0, sources: sources)
    }

    private func workouts(in interval: DateInterval) async throws -> [WorkoutSummary] {
        let predicate = HKQuery.predicateForSamples(withStart: interval.start, end: interval.end)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        let activeType = HKQuantityType(.activeEnergyBurned)
        let results: [HKWorkout]
        do {
            results = try await descriptor.result(for: store)
        } catch let error as HKError where error.code == .errorNoData {
            return []
        }
        return results.map { workout in
            let kcal = workout.statistics(for: activeType)?.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? 0
            return WorkoutSummary(
                id: workout.uuid,
                activityName: workout.workoutActivityType.displayName,
                symbol: workout.workoutActivityType.symbolName,
                start: workout.startDate,
                duration: workout.duration,
                calories: kcal,
                sourceName: workout.sourceRevision.source.name
            )
        }
    }

    private func latestMeasurement(
        _ identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        before end: Date
    ) async throws -> BodyMeasurement? {
        let predicate = HKQuery.predicateForSamples(withStart: nil, end: end)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(identifier), predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
            limit: 1
        )
        do {
            guard let sample = try await descriptor.result(for: store).first else { return nil }
            return BodyMeasurement(
                value: sample.quantity.doubleValue(for: unit),
                date: sample.endDate,
                sourceName: sample.sourceRevision.source.name
            )
        } catch let error as HKError where error.code == .errorNoData {
            return nil
        }
    }

    // MARK: Activity

    func fetchActivity(_ day: Date) async throws -> ActivitySnapshot {
        guard isAvailable else { throw HealthKitError.unavailable }
        let interval = Calendar.current.dayInterval(for: day)

        async let hourly = sums(.activeEnergyBurned, unit: .kilocalorie(), in: interval, every: DateComponents(hour: 1))
        async let steps = sums(.stepCount, unit: .count(), in: interval, every: DateComponents(day: 1))
        async let exercise = sums(.appleExerciseTime, unit: .minute(), in: interval, every: DateComponents(day: 1))
        async let summary = activitySummary(for: day)

        let ring = try await summary
        let moveGoal: Double? = ring.flatMap { summary in
            summary.activityMoveMode == .activeEnergy
                ? summary.activeEnergyBurnedGoal.doubleValue(for: .kilocalorie())
                : nil
        }
        return try await ActivitySnapshot(
            moveGoal: moveGoal.flatMap { $0 > 0 ? $0 : nil },
            exerciseMinutes: exercise.first?.1 ?? 0,
            exerciseGoal: ring?.exerciseTimeGoal?.doubleValue(for: .minute()),
            standHours: ring?.appleStandHours.doubleValue(for: .count()),
            standGoal: ring?.standHoursGoal?.doubleValue(for: .count()),
            steps: steps.first?.1 ?? 0,
            hourly: hourly.map { HourlyEnergy(hour: $0.0, kcal: $0.1) }
        )
    }

    private func activitySummary(for day: Date) async throws -> HKActivitySummary? {
        let calendar = Calendar.current
        var components = calendar.dateComponents([.era, .year, .month, .day], from: day)
        components.calendar = calendar
        let descriptor = HKActivitySummaryQueryDescriptor(predicate: HKQuery.predicateForActivitySummary(with: components))
        do {
            return try await descriptor.result(for: store).first
        } catch let error as HKError where error.code == .errorNoData {
            return nil
        }
    }

    /// Cumulative sums bucketed by `every` (hour or day), oldest first.
    private func sums(
        _ identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        in interval: DateInterval,
        every components: DateComponents
    ) async throws -> [(Date, Double)] {
        let predicate = HKQuery.predicateForSamples(withStart: interval.start, end: interval.end)
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(identifier), predicate: predicate),
            options: .cumulativeSum,
            anchorDate: interval.start,
            intervalComponents: components
        )
        do {
            let collection = try await descriptor.result(for: store)
            return collection.statistics().map { ($0.startDate, $0.sumQuantity()?.doubleValue(for: unit) ?? 0) }
        } catch let error as HKError where error.code == .errorNoData {
            return []
        }
    }

    func dailyActiveEnergy(in interval: DateInterval) async throws -> [Date: Double] {
        guard isAvailable else { return [:] }
        let values = try await sums(.activeEnergyBurned, unit: .kilocalorie(), in: interval, every: DateComponents(day: 1))
        return Dictionary(values, uniquingKeysWith: { first, _ in first })
    }

    // MARK: Recovery

    func dailyAverages(_ metric: RecoveryMetric, in interval: DateInterval) async throws -> [Date: Double] {
        guard isAvailable else { return [:] }
        let (identifier, unit): (HKQuantityTypeIdentifier, HKUnit) = switch metric {
        case .heartRateVariability: (.heartRateVariabilitySDNN, .secondUnit(with: .milli))
        case .restingHeartRate: (.restingHeartRate, HKUnit.count().unitDivided(by: .minute()))
        }
        let predicate = HKQuery.predicateForSamples(withStart: interval.start, end: interval.end)
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(identifier), predicate: predicate),
            options: .discreteAverage,
            anchorDate: Calendar.current.startOfDay(for: interval.start),
            intervalComponents: DateComponents(day: 1)
        )
        do {
            let collection = try await descriptor.result(for: store)
            var result: [Date: Double] = [:]
            for statistics in collection.statistics() {
                guard let value = statistics.averageQuantity()?.doubleValue(for: unit) else { continue }
                result[statistics.startDate] = value
            }
            return result
        } catch let error as HKError where error.code == .errorNoData {
            return [:]
        }
    }

    func sleepNights(in interval: DateInterval) async throws -> [Date: SleepNight] {
        guard isAvailable else { return [:] }
        // Start the evening before so a night that began before midnight is complete.
        let predicate = HKQuery.predicateForSamples(withStart: interval.start.addingTimeInterval(-18 * 3600), end: interval.end)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        let samples: [HKCategorySample]
        do {
            samples = try await descriptor.result(for: store)
        } catch let error as HKError where error.code == .errorNoData {
            return [:]
        }
        let segments = samples.compactMap { sample -> SleepSegment? in
            guard let stage = SleepStage(healthKitValue: sample.value) else { return nil }
            return SleepSegment(start: sample.startDate, end: sample.endDate, stage: stage, source: sample.sourceRevision.source.name)
        }
        return SleepNightBuilder.nights(from: segments).filter { interval.contains($0.key) }
    }

    // MARK: Writing

    func saveMeal(_ payload: MealHealthPayload) async throws {
        guard isAvailable else { throw HealthKitError.unavailable }
        guard canWriteNutrition() else { throw HealthKitError.writeNotAuthorized }

        try await deleteMeal(id: payload.mealID)

        let values: [(HKQuantityTypeIdentifier, HKUnit, Double)] = [
            (.dietaryEnergyConsumed, .kilocalorie(), payload.nutrition.calories),
            (.dietaryProtein, .gram(), payload.nutrition.proteinG),
            (.dietaryCarbohydrates, .gram(), payload.nutrition.carbsG),
            (.dietaryFatTotal, .gram(), payload.nutrition.fatG),
        ]
        let metadata: [String: Any] = [
            HKMetadataKeyFoodType: payload.title,
            Self.mealIDKey: payload.mealID.uuidString,
        ]
        let samples = values
            .filter { $0.2 > 0 }
            .map { identifier, unit, value in
                HKQuantitySample(
                    type: HKQuantityType(identifier),
                    quantity: HKQuantity(unit: unit, doubleValue: value),
                    start: payload.date,
                    end: payload.date,
                    metadata: metadata
                )
            }
        guard !samples.isEmpty else { return }
        try await store.save(samples)
    }

    func deleteMeal(id: UUID) async throws {
        guard isAvailable, canWriteNutrition() else { return }
        let predicate = HKQuery.predicateForObjects(withMetadataKey: Self.mealIDKey, allowedValues: [id.uuidString])
        for type in nutritionTypes {
            try await deleteObjects(of: type, predicate: predicate)
        }
    }

    private func deleteObjects(of type: HKObjectType, predicate: NSPredicate) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            store.deleteObjects(of: type, predicate: predicate) { _, _, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }
}

extension SleepStage {
    init?(healthKitValue: Int) {
        guard let value = HKCategoryValueSleepAnalysis(rawValue: healthKitValue) else { return nil }
        switch value {
        case .inBed: self = .inBed
        case .asleepUnspecified: self = .asleepUnspecified
        case .awake: self = .awake
        case .asleepCore: self = .core
        case .asleepDeep: self = .deep
        case .asleepREM: self = .rem
        @unknown default: return nil
        }
    }
}

extension HKWorkoutActivityType {
    var displayName: String {
        switch self {
        case .running: "Running"
        case .walking: "Walking"
        case .cycling: "Cycling"
        case .swimming: "Swimming"
        case .hiking: "Hiking"
        case .yoga: "Yoga"
        case .traditionalStrengthTraining: "Strength Training"
        case .functionalStrengthTraining: "Functional Strength"
        case .highIntensityIntervalTraining: "HIIT"
        case .rowing: "Rowing"
        case .elliptical: "Elliptical"
        case .stairClimbing: "Stair Climbing"
        case .coreTraining: "Core Training"
        case .pilates: "Pilates"
        case .dance: "Dance"
        case .boxing, .kickboxing: "Boxing"
        case .soccer: "Soccer"
        case .basketball: "Basketball"
        case .tennis: "Tennis"
        case .crossTraining: "Cross Training"
        case .mixedCardio: "Mixed Cardio"
        case .cooldown: "Cooldown"
        default: "Workout"
        }
    }

    var symbolName: String {
        switch self {
        case .running: "figure.run"
        case .walking: "figure.walk"
        case .cycling: "figure.outdoor.cycle"
        case .swimming: "figure.pool.swim"
        case .hiking: "figure.hiking"
        case .yoga: "figure.yoga"
        case .traditionalStrengthTraining, .functionalStrengthTraining: "dumbbell.fill"
        case .highIntensityIntervalTraining: "figure.highintensity.intervaltraining"
        case .rowing: "figure.rower"
        case .elliptical: "figure.elliptical"
        case .stairClimbing: "figure.stair.stepper"
        case .coreTraining: "figure.core.training"
        case .pilates: "figure.pilates"
        case .dance: "figure.dance"
        case .boxing, .kickboxing: "figure.boxing"
        case .soccer: "figure.indoor.soccer"
        case .basketball: "figure.basketball"
        case .tennis: "figure.tennis"
        case .crossTraining: "figure.cross.training"
        case .mixedCardio: "figure.mixed.cardio"
        case .cooldown: "figure.cooldown"
        default: "figure.strengthtraining.functional"
        }
    }
}
