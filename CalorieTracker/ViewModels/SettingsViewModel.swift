import Foundation
import Observation

@Observable
@MainActor
final class SettingsViewModel {
    enum KeyStatus: Equatable {
        case none
        case stored
        case verifying
        case verified(modelCount: Int)
        case failed(String)
    }

    private let container: AppContainer

    private(set) var settings: AppSettings?
    private(set) var goals: UserGoals?
    var apiKeyInput = ""
    private(set) var keyStatus: KeyStatus = .none
    private(set) var availableModels: [ClaudeAPIClient.ModelInfo] = []
    var errorMessage: String?

    static let suggestedModels = ["claude-sonnet-5-5", "claude-opus-5-5", "claude-haiku-5-5"]

    init(container: AppContainer) {
        self.container = container
    }

    var modelChoices: [String] {
        let fetched = availableModels.map(\.id)
        return fetched.isEmpty ? Self.suggestedModels : fetched
    }

    var healthAvailable: Bool { container.health.isAvailable }

    func load() {
        do {
            settings = try container.settings.settings()
            goals = try container.settings.goals()
            keyStatus = container.hasAPIKey ? .stored : .none
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: API key

    func saveAPIKey() async {
        let key = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        guard key.hasPrefix("sk-ant-") else {
            keyStatus = .failed("Anthropic keys start with “sk-ant-”.")
            return
        }
        do {
            try container.secrets.saveAPIKey(key)
            apiKeyInput = ""
            container.notifyDataChanged()
            await verifyAPIKey()
        } catch {
            keyStatus = .failed(error.localizedDescription)
        }
    }

    /// Validates the stored key with the free Models endpoint.
    func verifyAPIKey() async {
        do {
            guard let key = try container.secrets.readAPIKey() else {
                keyStatus = .none
                return
            }
            keyStatus = .verifying
            let models = try await container.claude.listModels(apiKey: key)
            availableModels = models.filter { $0.id.hasPrefix("claude-") }
            keyStatus = .verified(modelCount: availableModels.count)
        } catch {
            keyStatus = .failed(error.localizedDescription)
        }
    }

    func deleteAPIKey() {
        do {
            try container.secrets.deleteAPIKey()
            keyStatus = .none
            availableModels = []
            container.notifyDataChanged()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Health

    func setWriteToHealth(_ enabled: Bool) async {
        guard let settings else { return }
        guard enabled else {
            settings.writeToHealth = false
            persist()
            return
        }
        do {
            try await container.health.requestAuthorization(includeWrite: true)
            settings.hasRequestedHealthAccess = true
            settings.writeToHealth = container.health.canWriteNutrition()
            if !settings.writeToHealth {
                errorMessage = HealthKitError.writeNotAuthorized.localizedDescription
            }
            persist()
        } catch {
            settings.writeToHealth = false
            errorMessage = error.localizedDescription
        }
    }

    func requestHealthAccess() async {
        do {
            try await container.health.requestAuthorization(includeWrite: settings?.writeToHealth ?? false)
            settings?.hasRequestedHealthAccess = true
            persist()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Persistence

    func persist() {
        goals?.updatedAt = .now
        do {
            try container.settings.save()
            container.notifyDataChanged()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
