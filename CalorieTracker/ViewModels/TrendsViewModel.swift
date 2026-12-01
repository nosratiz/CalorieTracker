import Foundation
import Observation

@Observable
@MainActor
final class TrendsViewModel {
    enum Range: Int, CaseIterable, Identifiable {
        case week = 7, twoWeeks = 14, month = 30
        var id: Int { rawValue }
        var title: String {
            switch self {
            case .week: "7D"
            case .twoWeeks: "14D"
            case .month: "30D"
            }
        }
    }

    private let container: AppContainer

    var range: Range = .week
    private(set) var summaries: [DailySummary] = []
    private(set) var isLoading = false
    var errorMessage: String?

    init(container: AppContainer) {
        self.container = container
    }

    /// Days with at least one meal — days without logs would distort averages.
    var loggedDays: [DailySummary] { summaries.filter { $0.mealCount > 0 } }

    var averageIntake: Double { average(loggedDays.map(\.consumedCalories)) }
    var averageBurned: Double { average(summaries.map { $0.balance.totalBurned }) }
    var averageDeficit: Double { average(loggedDays.map { $0.balance.net }) }
    var averageProtein: Double { average(loggedDays.map(\.proteinG)) }
    var totalDeficit: Double { loggedDays.reduce(0) { $0 + $1.balance.net } }
    var estimatedFatLossKg: Double { totalDeficit / 7700 }

    enum BodyMetric: String, CaseIterable, Identifiable {
        case weight = "Weight", bodyFat = "Body fat", leanMass = "Lean mass"

        var id: String { rawValue }
        var unit: String { self == .bodyFat ? "%" : "kg" }
    }

    var bodyMetric: BodyMetric = .weight

    /// Daily values for a metric: each day holds the latest scale reading at or before that day.
    func points(for metric: BodyMetric) -> [(Date, Double)] {
        summaries.compactMap { summary in
            let value: Double? = switch metric {
            case .weight: summary.weightKg
            case .bodyFat: summary.bodyFatPercent
            case .leanMass: summary.leanMassKg
            }
            return value.map { (summary.day, $0) }
        }
    }

    var availableBodyMetrics: [BodyMetric] {
        BodyMetric.allCases.filter { !points(for: $0).isEmpty }
    }

    func change(for metric: BodyMetric) -> Double? {
        let values = points(for: metric)
        guard let first = values.first?.1, let last = values.last?.1 else { return nil }
        return last - first
    }

    var bodySource: String? { summaries.last { $0.bodySource != nil }?.bodySource }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        let days = Calendar.current.days(endingOn: .now, count: range.rawValue)
        do {
            summaries = try await container.summaryBuilder.refresh(days: days)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func average(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        return values.reduce(0, +) / Double(values.count)
    }
}
