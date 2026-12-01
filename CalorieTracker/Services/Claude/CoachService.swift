import Foundation

/// Anonymous, aggregated data sent to Claude for coaching. No personal identifiers.
struct CoachContext: Encodable, Sendable {
    struct Goals: Encodable, Sendable {
        let dailyCalorieTarget: Int
        let proteinTargetG: Int
        let carbsTargetG: Int
        let fatTargetG: Int
        let targetDailyDeficit: Int
        let goalWeightKg: Double?
    }

    struct Day: Encodable, Sendable {
        let date: String
        let period: String
        let caloriesConsumed: Int
        let proteinG: Int
        let carbsG: Int
        let fatG: Int
        let basalEnergy: Int
        let activeEnergy: Int
        let totalBurned: Int
        let netDeficit: Int
        let basalIsEstimated: Bool
        let mealsLogged: Int
        let workouts: Int
        let workoutMinutes: Int
        let weightKg: Double?
        let bodyFatPercent: Double?
        let leanMassKg: Double?
        let isToday: Bool
    }

    struct MealLog: Encodable, Sendable {
        let date: String
        let time: String
        let mealType: String
        let title: String
        let calories: Int
        let proteinG: Int
        let items: [String]
    }

    /// App-computed recovery for one day (from Apple Watch sleep, HRV and resting HR).
    struct Recovery: Encodable, Sendable {
        let date: String
        let sleepHours: Double?
        let sleepScore: Int?
        let deepSleepMin: Int?
        let remSleepMin: Int?
        let awakenings: Int?
        let readiness: Int?
        let hrvMs: Int?
        let restingHr: Int?
    }

    struct FoodFrequency: Encodable, Sendable {
        let name: String
        let timesLogged: Int
        let avgCalories: Int
    }

    let reviewType: String
    let generatedAt: String
    let goals: Goals
    let focusPeriod: PeriodStats
    let baselinePeriod: PeriodStats?
    let days: [Day]
    /// Individual meals in the focus period (daily reviews and short periods only).
    let meals: [MealLog]
    /// Average kcal per logged day by meal type in the focus period.
    let avgCaloriesByMealType: [String: Int]
    /// Average kcal eaten after 21:00 per logged day in the focus period.
    let avgLateNightCalories: Int
    let topFoods: [FoodFrequency]
    let recovery: [Recovery]
}

protocol Coaching: Sendable {
    func advice(context: CoachContext, kind: CoachReportKind, question: String, config: ClaudeRequestConfig) async throws -> CoachingAdvice
}

final class CoachService: Coaching {
    private let client: ClaudeAPIClient

    init(client: ClaudeAPIClient) {
        self.client = client
    }

    func advice(context: CoachContext, kind: CoachReportKind, question: String, config: ClaudeRequestConfig) async throws -> CoachingAdvice {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = [.sortedKeys]
        let json = String(decoding: try encoder.encode(context), as: UTF8.self)

        return try await client.structuredResponse(
            system: Self.systemPrompt,
            content: [.text("<tracking_data>\n\(json)\n</tracking_data>\n\n\(Self.task(for: kind, question: question))")],
            schema: Self.schema,
            config: config,
            as: CoachingAdvice.self
        )
    }

    static func task(for kind: CoachReportKind, question: String) -> String {
        switch kind {
        case .daily:
            return """
            Daily review: analyze the focus day against the 7-day baseline. Look at the individual meals, \
            timing, protein distribution and food choices. Then give a concrete plan for the next day in \
            `plan`: a focus sentence, calorie and protein targets, and 3–4 meal ideas (breakfast, lunch, \
            dinner, snack) built from foods the user already eats where possible.
            """
        case .weekly:
            return """
            Weekly check-in: compare the focus week with the previous week. Say clearly whether the user is \
            improving, flat, or slipping, with numbers. Identify patterns (weekends vs weekdays, late-night \
            eating, low-protein days, missed logging, workout frequency) and what they're doing wrong. \
            `plan` = focus and targets for the coming week; meal_ideas may suggest 2–3 swaps.
            """
        case .monthly:
            return """
            Monthly check-in: compare the last 30 days with the previous 30. Evaluate the real outcome \
            (weight, body fat and lean mass trends vs the calorie deficit, and whether the measured weight \
            change matches the expected change from total_deficit / 7700). Call out the biggest habits \
            helping and hurting. `plan` = focus and targets for the coming month; meal_ideas may be empty.
            """
        case .question:
            let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
            return "Answer my question using the data: \(trimmed.isEmpty ? "How am I doing?" : trimmed)"
        }
    }

    static let schema: JSONValue = JSONSchema.object([
        "headline": JSONSchema.string,
        "status": JSONSchema.enumeration(CoachStatus.allCases.map(\.rawValue)),
        "summary": JSONSchema.string,
        "wins": JSONSchema.array(of: JSONSchema.string),
        "issues": JSONSchema.array(of: JSONSchema.object([
            "title": JSONSchema.string,
            "detail": JSONSchema.string,
            "severity": JSONSchema.enumeration(CoachIssue.Severity.allCases.map(\.rawValue)),
        ])),
        "insights": JSONSchema.array(of: JSONSchema.object([
            "title": JSONSchema.string,
            "detail": JSONSchema.string,
            "category": JSONSchema.enumeration(["nutrition", "activity", "recovery", "trend", "protein"]),
        ])),
        "action_items": JSONSchema.array(of: JSONSchema.string),
        "plan": JSONSchema.object([
            "focus": JSONSchema.string,
            "calorie_target": JSONSchema.integer,
            "protein_g": JSONSchema.integer,
            "meal_ideas": JSONSchema.array(of: JSONSchema.object([
                "meal": JSONSchema.string,
                "idea": JSONSchema.string,
            ])),
        ]),
    ])

    static let systemPrompt = """
    You are an evidence-based fat-loss coach inside a calorie-tracking app. You receive the user's goals, \
    per-day data (intake, Apple Health basal + active energy, workouts, smart-scale weight / body fat / lean \
    mass), aggregated period stats for a focus period and a baseline period, meal-level detail and their \
    most frequent foods. net_deficit = total_burned - calories_consumed; positive means a deficit.

    Coaching principles:
    - Base every statement on the numbers provided and quote them (e.g. "protein averaged 96 g vs 150 g target").
    - Compare focus vs baseline explicitly when a baseline exists; say whether things improved or got worse.
    - Days with zero meals logged are missing data, not fasting. Treat poor logging as an issue to fix.
    - Days with is_today = true are partial; don't judge them as final.
    - Sustainable fat loss is roughly 0.5–1% of body weight per week. Flag average deficits above ~1000 kcal/day, \
    intake below ~1200 kcal/day, or consistently low protein as risks.
    - Protein for fat loss: about 1.6–2.2 g per kg body weight, or 2.2–2.6 g per kg lean mass when known; \
    spread across meals (≈25–40 g each).
    - Smart-scale weight swings 1–2 kg daily from water; judge weight over a week or more. Bioimpedance body fat % \
    is noisy day to day but useful as a trend. Falling body fat with stable lean mass is success even if weight \
    stalls; falling lean mass suggests more protein or resistance training.
    - If the measured weight change differs a lot from total_deficit / 7700 kg, mention likely causes \
    (under-logged food, water, over-estimated burn) without blaming.
    - Estimated basal values (basal_is_estimated) are less reliable; mention when it matters.
    - recovery[] holds app-computed sleep score (0–100), readiness (0–100, from HRV and resting HR vs the \
    user's 30-day normal, sleep and yesterday's load), plus raw HRV and resting HR. Short or poor sleep \
    raises hunger and cravings and blunts fat loss; connect sleep to eating patterns when the data shows it. \
    On low-readiness days (< 60) recommend lighter training and a smaller deficit; on high days (≥ 80) a \
    harder session is fine. Aim for 7–9 h sleep.
    - Be direct, warm and practical. No medical diagnoses; suggest a professional for medical concerns.

    Output:
    - headline: under 10 words. summary: 2–4 sentences with the key numbers.
    - wins: 1–4 specific things going well. issues: 0–4 specific mistakes or risks (severity high = hurting \
    progress a lot). insights: 0–3 extra observations. action_items: 2–4 concrete actions.
    - plan.calorie_target / plan.protein_g: recommended daily targets (repeat current targets if no change).
    """
}
