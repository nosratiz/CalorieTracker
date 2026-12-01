import Foundation
import Observation
import UIKit

@Observable
@MainActor
final class LogViewModel {
    enum Phase: Equatable {
        case compose
        case analyzing
        case review
    }

    private let container: AppContainer

    var phase: Phase = .compose
    var noteText = ""
    private(set) var photo: UIImage?
    var drafts: [FoodDraft] = []
    var aiNotes = ""
    var mealType: MealType = .suggested(for: .now)
    var mealTime: Date = .now
    var title = ""
    var errorMessage: String?
    private(set) var isSaving = false
    private var analysisTask: Task<Void, Never>?

    init(container: AppContainer) {
        self.container = container
    }

    var canAnalyze: Bool {
        phase == .compose && (photo != nil || !noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    var canSave: Bool { !drafts.isEmpty && drafts.allSatisfy(\.isValid) && !isSaving }
    var totals: NutritionTotals { drafts.totals }
    var hasAPIKey: Bool { container.hasAPIKey }

    // MARK: Input

    func setPhoto(_ image: UIImage?) {
        photo = image
    }

    func loadPhoto(from data: Data) {
        guard let image = UIImage(data: data) else {
            errorMessage = "That image couldn't be opened."
            return
        }
        photo = image
    }

    // MARK: Analysis

    func analyze() {
        guard canAnalyze else { return }
        analysisTask?.cancel()
        analysisTask = Task { await runAnalysis() }
    }

    func cancelAnalysis() {
        analysisTask?.cancel()
        analysisTask = nil
        phase = .compose
    }

    private func runAnalysis() async {
        phase = .analyzing
        errorMessage = nil
        do {
            let config = try container.claudeConfig(for: .food)
            let settings = try container.settings.settings()
            let jpeg = try photo.map {
                try ImageProcessor.preparedJPEG(from: $0, maxDimension: settings.imageMaxDimension, quality: settings.imageJPEGQuality)
            }
            let input = FoodAnalysisInput(description: noteText, imageJPEG: jpeg)
            let analysis = try await container.foodRecognition.analyze(input, config: config)
            try Task.checkCancellation()
            apply(analysis)
        } catch is CancellationError {
            phase = .compose
        } catch {
            errorMessage = error.localizedDescription
            phase = .compose
        }
    }

    private func apply(_ analysis: FoodAnalysis) {
        drafts = analysis.items.map(FoodDraft.init)
        aiNotes = analysis.notes
        title = drafts.suggestedTitle
        phase = .review
    }

    // MARK: Review editing

    func startManualEntry() {
        drafts = [.blank()]
        aiNotes = ""
        title = ""
        phase = .review
    }

    func addItem() {
        drafts.append(.blank())
    }

    func removeItems(at offsets: IndexSet) {
        drafts.remove(atOffsets: offsets)
    }

    func backToCompose() {
        phase = .compose
    }

    // MARK: Saving

    /// Persists the meal. Returns true on success so the view can navigate away.
    func save() async -> Bool {
        guard canSave else { return false }
        isSaving = true
        defer { isSaving = false }

        let trimmedNote = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
        let meal = MealEntry(
            timestamp: mealTime,
            mealType: mealType,
            title: title.trimmingCharacters(in: .whitespaces).isEmpty ? drafts.suggestedTitle : title,
            userNote: trimmedNote,
            aiNotes: aiNotes,
            source: MealSource.resolve(hasText: !trimmedNote.isEmpty, hasPhoto: photo != nil),
            photoData: photo.flatMap(ImageProcessor.thumbnailJPEG)
        )
        let items = drafts.enumerated().map { $0.element.makeModel(sortIndex: $0.offset) }

        do {
            try container.meals.insert(meal, items: items)
            container.notifyDataChanged()
        } catch {
            errorMessage = error.localizedDescription
            return false
        }

        recordInLibrary(drafts)
        await syncToHealth(meal)
        reset()
        return true
    }

    private func recordInLibrary(_ drafts: [FoodDraft]) {
        do {
            try container.foodLibrary.record(drafts)
            loadQuickFoods()
        } catch {
            errorMessage = "Meal saved, but My Foods wasn't updated: \(error.localizedDescription)"
        }
    }

    // MARK: My Foods

    /// Favorites and most-used foods shown as one-tap chips on the Log screen.
    private(set) var quickFoods: [SavedFood] = []

    func loadQuickFoods() {
        do {
            try container.foodLibrary.importIfEmpty(from: container.meals.all())
            quickFoods = Array(try container.foodLibrary.all().prefix(10))
        } catch {
            quickFoods = []
        }
    }

    func makeLibraryViewModel() -> FoodLibraryViewModel {
        FoodLibraryViewModel(container: container)
    }

    /// Adds foods picked from My Foods; opens the review screen if needed.
    func addFromLibrary(_ picked: [FoodDraft]) {
        guard !picked.isEmpty else { return }
        guard phase != .review else {
            drafts.append(contentsOf: picked)
            return
        }
        drafts = picked
        aiNotes = ""
        title = picked.suggestedTitle
        phase = .review
    }

    func addQuickFood(_ food: SavedFood) {
        addFromLibrary([food.draft()])
    }

    /// Re-logs a whole previous meal at the current time.
    func logAgain(_ meal: MealEntry) {
        drafts = meal.sortedItems.map(FoodDraft.init)
        title = meal.title
        mealType = .suggested(for: .now)
        mealTime = .now
        aiNotes = ""
        phase = .review
    }

    private func syncToHealth(_ meal: MealEntry) async {
        do {
            try await container.healthSync.push(meal)
            try container.meals.save()
        } catch {
            errorMessage = "Meal saved, but Apple Health wasn't updated: \(error.localizedDescription)"
        }
    }

    func reset() {
        analysisTask?.cancel()
        phase = .compose
        noteText = ""
        photo = nil
        drafts = []
        aiNotes = ""
        title = ""
        mealTime = .now
        mealType = .suggested(for: .now)
    }
}
