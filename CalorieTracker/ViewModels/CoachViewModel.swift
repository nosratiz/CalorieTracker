import Foundation
import Observation

@Observable
@MainActor
final class CoachViewModel {
    private let container: AppContainer
    private let calendar = Calendar.current

    var selectedKind: CoachReportKind = .daily
    var question = ""
    private(set) var reports: [CoachReportKind: [CoachingReport]] = [:]
    private(set) var generating: Set<CoachReportKind> = []
    var errorMessage: String?
    var confirmation: String?
    /// Prevents repeated automatic attempts (e.g. after an error) within a day.
    private var lastAutoAttempt: Date?

    init(container: AppContainer) {
        self.container = container
    }

    var hasAPIKey: Bool { container.hasAPIKey }

    func latest(_ kind: CoachReportKind) -> CoachingReport? { reports[kind]?.first }
    func history(_ kind: CoachReportKind) -> [CoachingReport] { Array((reports[kind] ?? []).dropFirst()) }
    func isGenerating(_ kind: CoachReportKind) -> Bool { generating.contains(kind) }

    // MARK: Due state

    /// Daily: once per calendar day. Weekly: every 7 days. Monthly: every 30 days.
    func isDue(_ kind: CoachReportKind, now: Date = .now) -> Bool {
        guard kind != .question else { return false }
        guard let last = latest(kind)?.createdAt else { return true }
        switch kind {
        case .daily: return !calendar.isDate(last, inSameDayAs: now)
        case .weekly: return now.timeIntervalSince(last) >= 7 * 86_400
        case .monthly: return now.timeIntervalSince(last) >= 30 * 86_400
        case .question: return false
        }
    }

    func dueDescription(_ kind: CoachReportKind) -> String {
        switch kind {
        case .daily: "Reviews yesterday (or today after 8 PM) and plans your next day. Updates automatically each day."
        case .weekly: "Compares your last 7 days with the week before: what improved and what slipped."
        case .monthly: "Compares your last 30 days with the 30 before, including weight and body composition."
        case .question: "Ask anything about your last 14 days."
        }
    }

    // MARK: Loading

    func load() {
        do {
            for kind in CoachReportKind.allCases {
                reports[kind] = try container.reports.recent(kind: kind)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Generates today's daily review automatically when the Coach tab opens.
    func autoGenerateIfNeeded() async {
        guard hasAPIKey, isDue(.daily), !isGenerating(.daily) else { return }
        if let lastAutoAttempt, calendar.isDateInToday(lastAutoAttempt) { return }
        lastAutoAttempt = .now
        await generate(.daily, surfaceErrors: false)
    }

    func generate(_ kind: CoachReportKind, surfaceErrors: Bool = true) async {
        guard !isGenerating(kind) else { return }
        generating.insert(kind)
        defer { generating.remove(kind) }

        do {
            let config = try container.claudeConfig(for: .coach)
            let built = try await container.coachContext.build(kind: kind)
            guard built.context.focusPeriod.loggedDays > 0 || kind == .question else {
                throw CoachError.noData
            }
            let asked = kind == .question ? question : ""
            let advice = try await container.coach.advice(context: built.context, kind: kind, question: asked, config: config)
            let report = CoachingReport(
                advice: advice,
                kind: kind,
                question: asked,
                periods: built.periods,
                metrics: built.metrics,
                model: config.model
            )
            try container.reports.insert(report)
            if kind == .question { question = "" }
            load()
        } catch {
            if surfaceErrors { errorMessage = error.localizedDescription }
        }
    }

    // MARK: Actions

    func applyTargets(from report: CoachingReport) {
        guard report.suggestedCalorieTarget > 0 else { return }
        do {
            let goals = try container.settings.goals()
            goals.dailyCalorieTarget = report.suggestedCalorieTarget
            if report.suggestedProteinG > 0 {
                goals.proteinTargetG = report.suggestedProteinG
            }
            goals.updatedAt = .now
            try container.settings.save()
            container.notifyDataChanged()
            confirmation = "Targets updated to \(Int(report.suggestedCalorieTarget)) kcal and \(Int(goals.proteinTargetG)) g protein."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func delete(_ report: CoachingReport) {
        do {
            try container.reports.delete(report)
            load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

enum CoachError: LocalizedError {
    case noData

    var errorDescription: String? {
        "No meals are logged for this period yet. Log some food first so your coach has something to review."
    }
}
