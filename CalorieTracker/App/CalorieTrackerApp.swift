import SwiftData
import SwiftUI

@main
struct CalorieTrackerApp: App {
    @State private var bootstrap = AppBootstrap.make()

    var body: some Scene {
        WindowGroup {
            switch bootstrap {
            case .ready(let modelContainer, let appContainer):
                RootTabView(container: appContainer)
                    .modelContainer(modelContainer)
            case .failed(let message):
                StartupErrorView(message: message)
            }
        }
    }
}

enum AppBootstrap {
    case ready(ModelContainer, AppContainer)
    case failed(String)

    static let schema = Schema([
        MealEntry.self,
        FoodItem.self,
        AppSettings.self,
        UserGoals.self,
        DailySummary.self,
        CoachingReport.self,
        SavedFood.self,
    ])

    @MainActor
    static func make() -> AppBootstrap {
        do {
            let modelContainer = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema))
            return .ready(modelContainer, AppContainer(context: modelContainer.mainContext))
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}

private struct StartupErrorView: View {
    let message: String

    var body: some View {
        ContentUnavailableView {
            Label("Couldn't open your data", systemImage: "externaldrive.badge.exclamationmark")
        } description: {
            Text(message)
        }
    }
}
