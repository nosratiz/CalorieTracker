import Foundation
import SwiftData

/// Cached per-day roll-up of nutrition + Apple Health energy, used by Trends and the Coach.
@Model
final class DailySummary {
    @Attribute(.unique) var day: Date = Date.now
    var consumedCalories: Double = 0
    var proteinG: Double = 0
    var carbsG: Double = 0
    var fatG: Double = 0
    var basalEnergy: Double = 0
    var activeEnergy: Double = 0
    var basalIsEstimated: Bool = false
    var weightKg: Double?
    var bodyFatPercent: Double?
    var leanMassKg: Double?
    var bmi: Double?
    /// App that recorded the latest body measurement (e.g. "Renpho Health").
    var bodySource: String?
    var workoutCount: Int = 0
    var workoutMinutes: Double = 0
    var mealCount: Int = 0
    var updatedAt: Date = Date.now

    init(day: Date) {
        self.day = day
    }

    var balance: EnergyBalance {
        EnergyBalance(consumed: consumedCalories, basal: basalEnergy, active: activeEnergy)
    }
}

struct CoachInsight: Codable, Hashable, Sendable {
    var title: String
    var detail: String
    var category: String
}

@Model
final class CoachingReport {
    var id: UUID = UUID()
    var createdAt: Date = Date.now
    var question: String = ""
    var headline: String = ""
    var statusRaw: String = CoachStatus.onTrack.rawValue
    var summary: String = ""
    var insights: [CoachInsight] = []
    var actionItems: [String] = []
    var suggestedCalorieTarget: Double = 0
    var suggestedProteinG: Double = 0
    var model: String = ""
    var kindRaw: String = CoachReportKind.question.rawValue
    var periodLabel: String = ""
    var planLabel: String = ""
    var planFocus: String = ""
    var wins: [String] = []
    var issues: [CoachIssue] = []
    var mealIdeas: [CoachMealIdea] = []
    var metrics: [CoachMetricSnapshot] = []

    init(
        advice: CoachingAdvice,
        kind: CoachReportKind,
        question: String,
        periods: CoachPeriods,
        metrics: [CoachMetricSnapshot],
        model: String
    ) {
        self.kindRaw = kind.rawValue
        self.question = question
        self.headline = advice.headline
        self.statusRaw = advice.status.rawValue
        self.summary = advice.summary
        self.wins = advice.wins
        self.issues = advice.issues
        self.insights = advice.insights.map {
            CoachInsight(title: $0.title, detail: $0.detail, category: $0.category)
        }
        self.actionItems = advice.actionItems
        self.planFocus = advice.plan.focus
        self.mealIdeas = advice.plan.mealIdeas
        self.suggestedCalorieTarget = Double(advice.plan.calorieTarget)
        self.suggestedProteinG = Double(advice.plan.proteinG)
        self.periodLabel = periods.label
        self.planLabel = periods.planLabel
        self.metrics = metrics
        self.model = model
    }

    var status: CoachStatus { CoachStatus(rawValue: statusRaw) ?? .onTrack }
    var kind: CoachReportKind { CoachReportKind(rawValue: kindRaw) ?? .question }
}
