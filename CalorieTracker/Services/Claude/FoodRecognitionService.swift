import Foundation

struct FoodAnalysisInput: Sendable {
    var description: String
    var imageJPEG: Data?

    var trimmedDescription: String { description.trimmingCharacters(in: .whitespacesAndNewlines) }
    var isEmpty: Bool { trimmedDescription.isEmpty && imageJPEG == nil }
}

protocol FoodRecognizing: Sendable {
    func analyze(_ input: FoodAnalysisInput, config: ClaudeRequestConfig) async throws -> FoodAnalysis
}

enum FoodRecognitionError: LocalizedError {
    case emptyInput
    case noFoodFound(String)

    var errorDescription: String? {
        switch self {
        case .emptyInput: "Describe your food or attach a photo first."
        case .noFoodFound(let notes): notes.isEmpty ? "No food was recognized." : notes
        }
    }
}

final class FoodRecognitionService: FoodRecognizing {
    private let client: ClaudeAPIClient

    init(client: ClaudeAPIClient) {
        self.client = client
    }

    func analyze(_ input: FoodAnalysisInput, config: ClaudeRequestConfig) async throws -> FoodAnalysis {
        guard !input.isEmpty else { throw FoodRecognitionError.emptyInput }

        let analysis = try await client.structuredResponse(
            system: Self.systemPrompt,
            content: Self.content(for: input),
            schema: Self.schema,
            config: config,
            as: FoodAnalysis.self
        )
        guard !analysis.items.isEmpty else { throw FoodRecognitionError.noFoodFound(analysis.notes) }
        return Self.sanitized(analysis)
    }

    static func content(for input: FoodAnalysisInput) -> [ClaudeContent] {
        var blocks: [ClaudeContent] = []
        if let image = input.imageJPEG {
            blocks.append(.jpegImage(image))
        }
        let description = input.trimmedDescription
        switch (input.imageJPEG != nil, description.isEmpty) {
        case (true, true):
            blocks.append(.text("Identify every food and drink in this photo and estimate its nutrition."))
        case (true, false):
            blocks.append(.text("Identify the food in this photo. Use my notes to adjust portions and preparation:\n\(description)"))
        case (false, _):
            blocks.append(.text("Estimate the nutrition for what I ate:\n\(description)"))
        }
        return blocks
    }

    /// Clamps negatives and makes `total_calories` match the item sum.
    static func sanitized(_ analysis: FoodAnalysis) -> FoodAnalysis {
        var copy = analysis
        copy.items = analysis.items.map { item in
            var item = item
            item.calories = max(0, item.calories.rounded())
            item.proteinG = max(0, item.proteinG)
            item.carbsG = max(0, item.carbsG)
            item.fatG = max(0, item.fatG)
            return item
        }
        copy.totalCalories = Int(copy.reconciledTotalCalories.rounded())
        return copy
    }

    static let schema: JSONValue = JSONSchema.object([
        "items": JSONSchema.array(of: JSONSchema.object([
            "name": JSONSchema.string,
            "estimated_portion": JSONSchema.string,
            "calories": JSONSchema.number,
            "protein_g": JSONSchema.number,
            "carbs_g": JSONSchema.number,
            "fat_g": JSONSchema.number,
            "confidence": JSONSchema.enumeration(["high", "medium", "low"]),
        ])),
        "total_calories": JSONSchema.integer,
        "notes": JSONSchema.string,
    ])

    static let systemPrompt = """
    You are a registered dietitian who estimates nutrition from meal photos and descriptions for a calorie-tracking app.

    How to estimate:
    - Split the meal into separate items (e.g. protein, starch, vegetables, sauces, drinks) so each can be edited.
    - Use explicit weights or quantities when the user gives them. Otherwise estimate portions from visual cues \
    (plate size, utensils, hands, packaging) and state the portion in metric units plus a household measure.
    - Account for hidden calories: cooking oils, butter, dressings, sauces, sugar in drinks. If the user mentions \
    how it was cooked (e.g. "cooked with olive oil"), add that as its own item.
    - Apply user modifiers such as "half portion", "shared", or "only ate the chicken".
    - Prefer USDA-style reference values for cooked weights unless the user says raw/dry.
    - Calories must be consistent with macros (≈4 kcal/g protein, 4 kcal/g carbs, 9 kcal/g fat).
    - confidence: "high" for weighed or packaged items, "medium" for clear photos with standard portions, \
    "low" when the portion or ingredients are ambiguous.
    - total_calories is the sum of the items.
    - notes: one or two short sentences on key assumptions and anything the user should double-check.
    - If the input contains no food, return an empty items array, total_calories 0, and explain in notes.
    """
}
