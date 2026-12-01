import Foundation
import SwiftData

enum RepositoryError: LocalizedError {
    case saveFailed(String)
    case fetchFailed(String)

    var errorDescription: String? {
        switch self {
        case .saveFailed(let detail): "Couldn't save your data: \(detail)"
        case .fetchFailed(let detail): "Couldn't load your data: \(detail)"
        }
    }
}

@MainActor
class SwiftDataRepository {
    let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func save() throws {
        guard context.hasChanges else { return }
        do {
            try context.save()
        } catch {
            throw RepositoryError.saveFailed(error.localizedDescription)
        }
    }

    func fetch<T: PersistentModel>(_ descriptor: FetchDescriptor<T>) throws -> [T] {
        do {
            return try context.fetch(descriptor)
        } catch {
            throw RepositoryError.fetchFailed(error.localizedDescription)
        }
    }
}

// MARK: - Meals

@MainActor
final class MealRepository: SwiftDataRepository {
    func meals(on day: Date, calendar: Calendar = .current) throws -> [MealEntry] {
        let interval = calendar.dayInterval(for: day)
        return try meals(in: interval)
    }

    func meals(in interval: DateInterval) throws -> [MealEntry] {
        let start = interval.start
        let end = interval.end
        let descriptor = FetchDescriptor<MealEntry>(
            predicate: #Predicate { $0.timestamp >= start && $0.timestamp < end },
            sortBy: [SortDescriptor(\.timestamp)]
        )
        return try fetch(descriptor)
    }

    func insert(_ meal: MealEntry, items: [FoodItem]) throws {
        context.insert(meal)
        for item in items {
            context.insert(item)
            item.meal = meal
        }
        try save()
    }

    func replaceItems(of meal: MealEntry, with items: [FoodItem]) throws {
        for old in meal.items {
            context.delete(old)
        }
        meal.items = []
        for item in items {
            context.insert(item)
            item.meal = meal
        }
        try save()
    }

    func delete(_ meal: MealEntry) throws {
        context.delete(meal)
        try save()
    }

    /// Most recent meals, one per title, for "log again".
    func recentDistinct(limit: Int = 30) throws -> [MealEntry] {
        var descriptor = FetchDescriptor<MealEntry>(sortBy: [SortDescriptor(\.timestamp, order: .reverse)])
        descriptor.fetchLimit = 300
        var seen = Set<String>()
        return try fetch(descriptor)
            .filter { !$0.items.isEmpty && seen.insert($0.title.lowercased()).inserted }
            .prefix(limit)
            .map { $0 }
    }

    func all() throws -> [MealEntry] {
        try fetch(FetchDescriptor<MealEntry>(sortBy: [SortDescriptor(\.timestamp)]))
    }
}

// MARK: - Settings

@MainActor
final class SettingsRepository: SwiftDataRepository {
    /// Returns the single settings row, creating it on first launch.
    func settings() throws -> AppSettings {
        if let existing = try fetch(FetchDescriptor<AppSettings>()).first {
            return existing
        }
        let created = AppSettings()
        context.insert(created)
        try save()
        return created
    }

    func goals() throws -> UserGoals {
        if let existing = try fetch(FetchDescriptor<UserGoals>()).first {
            return existing
        }
        let created = UserGoals()
        context.insert(created)
        try save()
        return created
    }
}

// MARK: - Daily summaries

@MainActor
final class SummaryRepository: SwiftDataRepository {
    func summary(for day: Date) throws -> DailySummary? {
        let start = Calendar.current.startOfDay(for: day)
        var descriptor = FetchDescriptor<DailySummary>(predicate: #Predicate { $0.day == start })
        descriptor.fetchLimit = 1
        return try fetch(descriptor).first
    }

    func upsert(day: Date, update: (DailySummary) -> Void) throws -> DailySummary {
        let start = Calendar.current.startOfDay(for: day)
        let summary = try summary(for: start) ?? {
            let created = DailySummary(day: start)
            context.insert(created)
            return created
        }()
        update(summary)
        summary.updatedAt = .now
        try save()
        return summary
    }

    func summaries(in interval: DateInterval) throws -> [DailySummary] {
        let start = interval.start
        let end = interval.end
        let descriptor = FetchDescriptor<DailySummary>(
            predicate: #Predicate { $0.day >= start && $0.day < end },
            sortBy: [SortDescriptor(\.day)]
        )
        return try fetch(descriptor)
    }
}

// MARK: - Food library

@MainActor
final class FoodLibraryRepository: SwiftDataRepository {
    /// Favorites first, then most used, then most recent.
    func all() throws -> [SavedFood] {
        let descriptor = FetchDescriptor<SavedFood>(sortBy: [
            SortDescriptor(\.useCount, order: .reverse),
            SortDescriptor(\.lastUsedAt, order: .reverse),
        ])
        return try fetch(descriptor).sorted { $0.isFavorite && !$1.isFavorite }
    }

    func count() throws -> Int {
        do {
            return try context.fetchCount(FetchDescriptor<SavedFood>())
        } catch {
            throw RepositoryError.fetchFailed(error.localizedDescription)
        }
    }

    /// Adds or updates library entries for logged foods.
    func record(_ drafts: [FoodDraft], at date: Date = .now) throws {
        for draft in drafts where draft.isValid {
            let key = SavedFood.key(name: draft.name, portion: draft.portion)
            var descriptor = FetchDescriptor<SavedFood>(predicate: #Predicate { $0.key == key })
            descriptor.fetchLimit = 1
            let food = try fetch(descriptor).first ?? {
                let created = SavedFood(draft: draft)
                context.insert(created)
                return created
            }()
            food.update(from: draft)
            food.useCount += 1
            food.lastUsedAt = max(food.lastUsedAt, date)
        }
        try save()
    }

    /// One-time import of foods from meals logged before the library existed.
    func importIfEmpty(from meals: [MealEntry]) throws {
        guard try count() == 0, !meals.isEmpty else { return }
        for meal in meals {
            try record(meal.sortedItems.map(FoodDraft.init), at: meal.timestamp)
        }
    }

    func toggleFavorite(_ food: SavedFood) throws {
        food.isFavorite.toggle()
        try save()
    }

    func delete(_ food: SavedFood) throws {
        context.delete(food)
        try save()
    }
}

// MARK: - Coaching reports

@MainActor
final class CoachingReportRepository: SwiftDataRepository {
    func recent(kind: CoachReportKind, limit: Int = 20) throws -> [CoachingReport] {
        let raw = kind.rawValue
        var descriptor = FetchDescriptor<CoachingReport>(
            predicate: #Predicate { $0.kindRaw == raw },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        descriptor.fetchLimit = limit
        return try fetch(descriptor)
    }

    func insert(_ report: CoachingReport) throws {
        context.insert(report)
        try save()
    }

    func delete(_ report: CoachingReport) throws {
        context.delete(report)
        try save()
    }
}
