import SwiftUI

enum AppTab: Hashable {
    case today, log, trends, coach, settings
}

struct RootTabView: View {
    let container: AppContainer

    @State private var selection: AppTab = .today
    @State private var dashboard: DashboardViewModel
    @State private var log: LogViewModel
    @State private var trends: TrendsViewModel
    @State private var coach: CoachViewModel
    @State private var settings: SettingsViewModel

    init(container: AppContainer) {
        self.container = container
        _dashboard = State(initialValue: DashboardViewModel(container: container))
        _log = State(initialValue: LogViewModel(container: container))
        _trends = State(initialValue: TrendsViewModel(container: container))
        _coach = State(initialValue: CoachViewModel(container: container))
        _settings = State(initialValue: SettingsViewModel(container: container))
    }

    var body: some View {
        TabView(selection: $selection) {
            Tab("Today", systemImage: "flame.fill", value: .today) {
                DashboardView(viewModel: dashboard, container: container) { tab in selection = tab }
            }
            Tab("Log", systemImage: "plus.viewfinder", value: .log) {
                LogView(viewModel: log) { selection = .today }
            }
            Tab("Trends", systemImage: "chart.xyaxis.line", value: .trends) {
                TrendsView(viewModel: trends, dataVersion: container.dataVersion)
            }
            Tab("Coach", systemImage: "sparkles", value: .coach) {
                CoachView(viewModel: coach) { selection = .settings }
            }
            Tab("Settings", systemImage: "gearshape.fill", value: .settings) {
                SettingsView(viewModel: settings)
            }
        }
        .tint(Palette.brand)
        .tabBarMinimizeBehavior(.onScrollDown)
    }
}
