import Foundation
import Observation
import SwiftData

@Observable
@MainActor
final class FoodLibraryViewModel {
    enum Tab: String, CaseIterable, Identifiable {
        case foods = "Foods", meals = "Meals"
        var id: String { rawValue }
    }

    private let container: AppContainer

    var tab: Tab = .foods
    var searchText = ""
    private(set) var foods: [SavedFood] = []
    private(set) var meals: [MealEntry] = []
    /// Selected foods and how many servings of each.
    private(set) var servings: [PersistentIdentifier: Double] = [:]
    var errorMessage: String?

    init(container: AppContainer) {
        self.container = container
    }

    func load() {
        do {
            try container.foodLibrary.importIfEmpty(from: container.meals.all())
            foods = try container.foodLibrary.all()
            meals = try container.meals.recentDistinct()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Filtering

    private var query: String { searchText.trimmingCharacters(in: .whitespaces).lowercased() }

    var filteredFoods: [SavedFood] {
        guard !query.isEmpty else { return foods }
        return foods.filter { $0.name.lowercased().contains(query) || $0.portion.lowercased().contains(query) }
    }

    var favorites: [SavedFood] { filteredFoods.filter(\.isFavorite) }
    var others: [SavedFood] { filteredFoods.filter { !$0.isFavorite } }

    var filteredMeals: [MealEntry] {
        guard !query.isEmpty else { return meals }
        return meals.filter { meal in
            meal.title.lowercased().contains(query) || meal.items.contains { $0.name.lowercased().contains(query) }
        }
    }

    // MARK: Selection

    func isSelected(_ food: SavedFood) -> Bool { servings[food.persistentModelID] != nil }

    func servings(for food: SavedFood) -> Double { servings[food.persistentModelID] ?? 1 }

    func toggle(_ food: SavedFood) {
        let id = food.persistentModelID
        servings[id] = servings[id] == nil ? 1 : nil
    }

    func setServings(_ value: Double, for food: SavedFood) {
        servings[food.persistentModelID] = min(max(value, 0.25), 20)
    }

    var selectionCount: Int { servings.count }

    var selectionTotals: NutritionTotals {
        NutritionTotals.sum(selectedDrafts().map(\.nutrition))
    }

    func selectedDrafts() -> [FoodDraft] {
        foods.compactMap { food in
            servings[food.persistentModelID].map { food.draft(servings: $0) }
        }
    }

    // MARK: Management

    func toggleFavorite(_ food: SavedFood) {
        do {
            try container.foodLibrary.toggleFavorite(food)
            foods = try container.foodLibrary.all()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func delete(_ food: SavedFood) {
        servings[food.persistentModelID] = nil
        do {
            try container.foodLibrary.delete(food)
            foods = try container.foodLibrary.all()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
