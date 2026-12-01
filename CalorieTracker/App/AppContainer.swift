import Foundation
import Observation
import SwiftData

/// Composition root: owns services and repositories and wires view models.
@Observable
@MainActor
final class AppContainer {
    let secrets: SecretStoring
    let health: HealthDataProviding
    let claude: ClaudeAPIClient
    let foodRecognition: FoodRecognizing
    let coach: Coaching

    let meals: MealRepository
    let settings: SettingsRepository
    let summaries: SummaryRepository
    let reports: CoachingReportRepository
    let foodLibrary: FoodLibraryRepository
    let summaryBuilder: DailySummaryBuilder
    let healthSync: MealHealthSync
    let coachContext: CoachContextBuilder
    let recovery: RecoveryService

    /// Bumped whenever meals or settings change so other screens reload.
    private(set) var dataVersion = 0

    init(context: ModelContext) {
        let claude = ClaudeAPIClient()
        let health = HealthKitService()
        let settings = SettingsRepository(context: context)
        let meals = MealRepository(context: context)
        let summaries = SummaryRepository(context: context)
        let recovery = RecoveryService(health: health)

        self.secrets = KeychainService()
        self.health = health
        self.claude = claude
        self.foodRecognition = FoodRecognitionService(client: claude)
        self.coach = CoachService(client: claude)
        self.meals = meals
        self.settings = settings
        self.summaries = summaries
        self.reports = CoachingReportRepository(context: context)
        self.foodLibrary = FoodLibraryRepository(context: context)
        let summaryBuilder = DailySummaryBuilder(meals: meals, summaries: summaries, settings: settings, health: health)
        self.summaryBuilder = summaryBuilder
        self.healthSync = MealHealthSync(health: health, settings: settings)
        self.recovery = recovery
        self.coachContext = CoachContextBuilder(summaryBuilder: summaryBuilder, meals: meals, settings: settings, recovery: recovery)
    }

    func notifyDataChanged() {
        dataVersion += 1
    }

    /// Builds the per-request Claude config from SwiftData settings + Keychain.
    func claudeConfig(for purpose: ClaudePurpose) throws -> ClaudeRequestConfig {
        guard let key = try secrets.readAPIKey(), !key.isEmpty else { throw ClaudeError.missingAPIKey }
        let appSettings = try settings.settings()
        let model = purpose == .food ? appSettings.foodModel : appSettings.coachModel
        return ClaudeRequestConfig(apiKey: key, model: model, effort: appSettings.effort)
    }

    var hasAPIKey: Bool {
        ((try? secrets.readAPIKey()) ?? nil)?.isEmpty == false
    }
}

enum ClaudePurpose { case food, coach }
