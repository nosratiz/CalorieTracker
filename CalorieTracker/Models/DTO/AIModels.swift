import Foundation

enum Confidence: String, Codable, CaseIterable, Sendable {
    case high, medium, low

    var title: String { rawValue.capitalized }
}

/// Strict JSON shape returned by Claude for food recognition.
struct FoodAnalysis: Codable, Equatable, Sendable {
    var items: [AnalyzedFoodItem]
    var totalCalories: Int
    var notes: String

    enum CodingKeys: String, CodingKey {
        case items
        case totalCalories = "total_calories"
        case notes
    }

    /// Item totals are the source of truth; the model's own total is only a hint.
    var reconciledTotalCalories: Double {
        items.reduce(0) { $0 + $1.calories }
    }
}

struct AnalyzedFoodItem: Codable, Equatable, Sendable {
    var name: String
    var estimatedPortion: String
    var calories: Double
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
    var confidence: Confidence

    enum CodingKeys: String, CodingKey {
        case name
        case estimatedPortion = "estimated_portion"
        case calories
        case proteinG = "protein_g"
        case carbsG = "carbs_g"
        case fatG = "fat_g"
        case confidence
    }
}

enum CoachStatus: String, Codable, CaseIterable, Sendable {
    case onTrack = "on_track"
    case needsAttention = "needs_attention"
    case offTrack = "off_track"

    var title: String {
        switch self {
        case .onTrack: "On track"
        case .needsAttention: "Needs attention"
        case .offTrack: "Off track"
        }
    }
}

/// Strict JSON shape returned by Claude for coaching.
struct CoachingAdvice: Codable, Equatable, Sendable {
    struct Insight: Codable, Equatable, Sendable {
        var title: String
        var detail: String
        var category: String
    }

    struct Plan: Codable, Equatable, Sendable {
        var focus: String
        var calorieTarget: Int
        var proteinG: Int
        var mealIdeas: [CoachMealIdea]

        enum CodingKeys: String, CodingKey {
            case focus
            case calorieTarget = "calorie_target"
            case proteinG = "protein_g"
            case mealIdeas = "meal_ideas"
        }
    }

    var headline: String
    var status: CoachStatus
    var summary: String
    var wins: [String]
    var issues: [CoachIssue]
    var insights: [Insight]
    var actionItems: [String]
    var plan: Plan

    enum CodingKeys: String, CodingKey {
        case headline, status, summary, wins, issues, insights, plan
        case actionItems = "action_items"
    }
}

struct CoachIssue: Codable, Hashable, Sendable {
    enum Severity: String, Codable, CaseIterable, Sendable { case low, medium, high }

    var title: String
    var detail: String
    var severity: Severity
}

struct CoachMealIdea: Codable, Hashable, Sendable {
    var meal: String
    var idea: String
}
