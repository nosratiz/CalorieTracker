import Foundation

/// Editable, value-type copy of a food item used by the review and edit screens.
struct FoodDraft: Identifiable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var portion: String
    var calories: Double
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
    var confidence: Confidence

    static func blank() -> FoodDraft {
        FoodDraft(name: "", portion: "", calories: 0, proteinG: 0, carbsG: 0, fatG: 0, confidence: .high)
    }

    init(name: String, portion: String, calories: Double, proteinG: Double, carbsG: Double, fatG: Double, confidence: Confidence) {
        self.name = name
        self.portion = portion
        self.calories = calories
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
        self.confidence = confidence
    }

    init(_ item: AnalyzedFoodItem) {
        self.init(
            name: item.name,
            portion: item.estimatedPortion,
            calories: item.calories,
            proteinG: item.proteinG,
            carbsG: item.carbsG,
            fatG: item.fatG,
            confidence: item.confidence
        )
    }

    init(_ item: FoodItem) {
        self.init(
            name: item.name,
            portion: item.portion,
            calories: item.calories,
            proteinG: item.proteinG,
            carbsG: item.carbsG,
            fatG: item.fatG,
            confidence: item.confidence
        )
    }

    var nutrition: NutritionTotals {
        NutritionTotals(calories: calories, proteinG: proteinG, carbsG: carbsG, fatG: fatG)
    }

    var isValid: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && calories >= 0
    }

    func makeModel(sortIndex: Int) -> FoodItem {
        FoodItem(
            name: name.trimmingCharacters(in: .whitespaces),
            portion: portion.trimmingCharacters(in: .whitespaces),
            calories: max(0, calories),
            proteinG: max(0, proteinG),
            carbsG: max(0, carbsG),
            fatG: max(0, fatG),
            confidence: confidence,
            sortIndex: sortIndex
        )
    }
}

extension Array where Element == FoodDraft {
    var totals: NutritionTotals { NutritionTotals.sum(map(\.nutrition)) }

    /// A short meal title like "Chicken breast, Basmati rice +1".
    var suggestedTitle: String {
        let names = map(\.name).filter { !$0.isEmpty }
        guard let first = names.first else { return "Meal" }
        if names.count == 1 { return first }
        if names.count == 2 { return "\(first), \(names[1])" }
        return "\(first), \(names[1]) +\(names.count - 2)"
    }
}
