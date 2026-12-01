import Foundation
import SwiftData

enum MealType: String, CaseIterable, Identifiable, Codable, Sendable {
    case breakfast, lunch, dinner, snack

    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    var symbol: String {
        switch self {
        case .breakfast: "sunrise.fill"
        case .lunch: "sun.max.fill"
        case .dinner: "moon.stars.fill"
        case .snack: "carrot.fill"
        }
    }

    static func suggested(for date: Date, calendar: Calendar = .current) -> MealType {
        switch calendar.component(.hour, from: date) {
        case 4..<11: .breakfast
        case 11..<16: .lunch
        case 16..<22: .dinner
        default: .snack
        }
    }
}

enum MealSource: String, Codable, Sendable {
    case text, photo, photoAndText, manual

    static func resolve(hasText: Bool, hasPhoto: Bool) -> MealSource {
        switch (hasText, hasPhoto) {
        case (true, true): .photoAndText
        case (false, true): .photo
        case (true, false): .text
        case (false, false): .manual
        }
    }
}

@Model
final class MealEntry {
    @Attribute(.unique) var id: UUID = UUID()
    var timestamp: Date = Date.now
    var mealTypeRaw: String = MealType.snack.rawValue
    var title: String = ""
    var userNote: String = ""
    var aiNotes: String = ""
    var sourceRaw: String = MealSource.manual.rawValue
    @Attribute(.externalStorage) var photoData: Data?
    /// Incremented every time the meal is written to Apple Health.
    var healthSyncVersion: Int = 0

    @Relationship(deleteRule: .cascade, inverse: \FoodItem.meal)
    var items: [FoodItem] = []

    init(
        id: UUID = UUID(),
        timestamp: Date,
        mealType: MealType,
        title: String,
        userNote: String = "",
        aiNotes: String = "",
        source: MealSource,
        photoData: Data? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.mealTypeRaw = mealType.rawValue
        self.title = title
        self.userNote = userNote
        self.aiNotes = aiNotes
        self.sourceRaw = source.rawValue
        self.photoData = photoData
    }

    var mealType: MealType {
        get { MealType(rawValue: mealTypeRaw) ?? .snack }
        set { mealTypeRaw = newValue.rawValue }
    }

    var source: MealSource { MealSource(rawValue: sourceRaw) ?? .manual }

    var sortedItems: [FoodItem] { items.sorted { $0.sortIndex < $1.sortIndex } }

    var totals: NutritionTotals {
        NutritionTotals.sum(items.map(\.nutrition))
    }
}

@Model
final class FoodItem {
    var id: UUID = UUID()
    var name: String = ""
    var portion: String = ""
    var calories: Double = 0
    var proteinG: Double = 0
    var carbsG: Double = 0
    var fatG: Double = 0
    var confidenceRaw: String = Confidence.medium.rawValue
    var sortIndex: Int = 0
    var meal: MealEntry?

    init(
        name: String,
        portion: String,
        calories: Double,
        proteinG: Double,
        carbsG: Double,
        fatG: Double,
        confidence: Confidence,
        sortIndex: Int
    ) {
        self.name = name
        self.portion = portion
        self.calories = calories
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
        self.confidenceRaw = confidence.rawValue
        self.sortIndex = sortIndex
    }

    var confidence: Confidence { Confidence(rawValue: confidenceRaw) ?? .medium }

    var nutrition: NutritionTotals {
        NutritionTotals(calories: calories, proteinG: proteinG, carbsG: carbsG, fatG: fatG)
    }
}
