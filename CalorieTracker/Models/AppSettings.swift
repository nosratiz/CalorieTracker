import Foundation
import SwiftData

enum AIEffort: String, CaseIterable, Identifiable, Codable, Sendable {
    case low, medium, high

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

/// Where the resting (BMR) part of "calories burned" comes from.
enum BasalSource: String, CaseIterable, Identifiable, Codable, Sendable {
    /// The BMR number set in Settings. Burned = BMR + Apple Health active energy.
    case fixed
    /// Apple Health resting energy (Apple Watch). Burned = resting + active energy.
    case appleHealth

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fixed: "My BMR + active energy"
        case .appleHealth: "Apple Health resting + active"
        }
    }
}

/// All user-configurable app settings live in SwiftData (single row).
@Model
final class AppSettings {
    var foodModel: String = AppSettings.defaultModel
    var coachModel: String = AppSettings.defaultModel
    var effortRaw: String = AIEffort.medium.rawValue
    var writeToHealth: Bool = false
    var hasRequestedHealthAccess: Bool = false
    var imageMaxDimension: Int = 1024
    var imageJPEGQuality: Double = 0.7
    /// Used when Apple Health has no basal energy data (e.g. no Apple Watch).
    var fallbackBMR: Double = 1700
    /// When true, today's basal energy is projected to a full day instead of "so far".
    var projectBasalForToday: Bool = false
    var basalSourceRaw: String = BasalSource.fixed.rawValue
    var createdAt: Date = Date.now

    static let defaultModel = "claude-sonnet-5-5"

    init() {}

    var effort: AIEffort {
        get { AIEffort(rawValue: effortRaw) ?? .medium }
        set { effortRaw = newValue.rawValue }
    }

    var basalSource: BasalSource {
        get { BasalSource(rawValue: basalSourceRaw) ?? .fixed }
        set { basalSourceRaw = newValue.rawValue }
    }
}

@Model
final class UserGoals {
    var dailyCalorieTarget: Double = 2000
    var proteinTargetG: Double = 150
    var carbsTargetG: Double = 200
    var fatTargetG: Double = 65
    var targetDailyDeficit: Double = 500
    var goalWeightKg: Double = 0
    var updatedAt: Date = Date.now

    init() {}

    var macroTargets: NutritionTotals {
        NutritionTotals(
            calories: dailyCalorieTarget,
            proteinG: proteinTargetG,
            carbsG: carbsTargetG,
            fatG: fatTargetG
        )
    }
}
