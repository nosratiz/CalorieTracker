import Foundation
import SwiftData

/// A reusable food in the user's library ("My Foods"). One row per name + portion.
@Model
final class SavedFood {
    @Attribute(.unique) var key: String = ""
    var name: String = ""
    var portion: String = ""
    var calories: Double = 0
    var proteinG: Double = 0
    var carbsG: Double = 0
    var fatG: Double = 0
    var isFavorite: Bool = false
    var useCount: Int = 0
    var lastUsedAt: Date = Date.now
    var createdAt: Date = Date.now

    init(draft: FoodDraft) {
        self.key = SavedFood.key(name: draft.name, portion: draft.portion)
        self.name = draft.name.trimmingCharacters(in: .whitespaces)
        self.portion = draft.portion.trimmingCharacters(in: .whitespaces)
        update(from: draft)
    }

    /// Latest logged values win, so corrections carry forward.
    func update(from draft: FoodDraft) {
        calories = max(0, draft.calories)
        proteinG = max(0, draft.proteinG)
        carbsG = max(0, draft.carbsG)
        fatG = max(0, draft.fatG)
    }

    var nutrition: NutritionTotals {
        NutritionTotals(calories: calories, proteinG: proteinG, carbsG: carbsG, fatG: fatG)
    }

    /// Case- and whitespace-insensitive identity, e.g. "Chicken  Breast|200 G" == "chicken breast|200 g".
    static func key(name: String, portion: String) -> String {
        func normalize(_ text: String) -> String {
            text.lowercased()
                .split(whereSeparator: \.isWhitespace)
                .joined(separator: " ")
        }
        return "\(normalize(name))|\(normalize(portion))"
    }

    /// A draft scaled by `servings` (e.g. 0.5 for half a portion).
    func draft(servings: Double = 1) -> FoodDraft {
        let factor = max(servings, 0)
        let portionLabel: String
        if factor == 1 {
            portionLabel = portion
        } else {
            let count = factor.formatted(.number.precision(.fractionLength(0...2)))
            portionLabel = portion.isEmpty ? "\(count) serving" : "\(count) × \(portion)"
        }
        return FoodDraft(
            name: name,
            portion: portionLabel,
            calories: (calories * factor).rounded(),
            proteinG: proteinG * factor,
            carbsG: carbsG * factor,
            fatG: fatG * factor,
            confidence: .high
        )
    }
}
