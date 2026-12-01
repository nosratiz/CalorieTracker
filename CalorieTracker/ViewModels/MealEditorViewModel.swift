import Foundation
import Observation

@Observable
@MainActor
final class MealEditorViewModel {
    private let container: AppContainer
    private let meal: MealEntry

    var title: String
    var mealType: MealType
    var timestamp: Date
    var drafts: [FoodDraft]
    let aiNotes: String
    let photoData: Data?
    var errorMessage: String?
    private(set) var isSaving = false

    init(meal: MealEntry, container: AppContainer) {
        self.meal = meal
        self.container = container
        self.title = meal.title
        self.mealType = meal.mealType
        self.timestamp = meal.timestamp
        self.drafts = meal.sortedItems.map(FoodDraft.init)
        self.aiNotes = meal.aiNotes
        self.photoData = meal.photoData
    }

    var totals: NutritionTotals { drafts.totals }
    var canSave: Bool { !drafts.isEmpty && drafts.allSatisfy(\.isValid) && !isSaving }

    func addItem() { drafts.append(.blank()) }
    func addFromLibrary(_ picked: [FoodDraft]) { drafts.append(contentsOf: picked) }
    func makeLibraryViewModel() -> FoodLibraryViewModel { FoodLibraryViewModel(container: container) }
    func removeItems(at offsets: IndexSet) { drafts.remove(atOffsets: offsets) }

    func save() async -> Bool {
        guard canSave else { return false }
        isSaving = true
        defer { isSaving = false }

        meal.title = title.trimmingCharacters(in: .whitespaces).isEmpty ? drafts.suggestedTitle : title
        meal.mealType = mealType
        meal.timestamp = timestamp
        do {
            let items = drafts.enumerated().map { $0.element.makeModel(sortIndex: $0.offset) }
            try container.meals.replaceItems(of: meal, with: items)
            try container.foodLibrary.record(drafts, at: meal.timestamp)
            container.notifyDataChanged()
        } catch {
            errorMessage = error.localizedDescription
            return false
        }

        do {
            try await container.healthSync.push(meal)
            try container.meals.save()
        } catch {
            errorMessage = "Saved, but Apple Health wasn't updated: \(error.localizedDescription)"
        }
        return true
    }

    func delete() async -> Bool {
        let id = meal.id
        do {
            try container.meals.delete(meal)
            container.notifyDataChanged()
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
        try? await container.healthSync.remove(mealID: id)
        return true
    }
}
