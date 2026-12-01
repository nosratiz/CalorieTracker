import Foundation
import Testing
@testable import CalorieTracker

struct EnergyBalanceTests {
    @Test func deficitWhenBurnedExceedsConsumed() {
        let balance = EnergyBalance(consumed: 1800, basal: 1700, active: 600)
        #expect(balance.totalBurned == 2300)
        #expect(balance.net == 500)
        #expect(balance.status == .deficit)
        #expect(balance.magnitude == 500)
    }

    @Test func surplusWhenConsumedExceedsBurned() {
        let balance = EnergyBalance(consumed: 3000, basal: 1700, active: 300)
        #expect(balance.status == .surplus)
        #expect(balance.net == -1000)
    }

    @Test func smallDifferenceIsMaintenance() {
        #expect(EnergyBalance(consumed: 2010, basal: 1700, active: 300).status == .balanced)
    }
}

struct RecoveryTests {
    private let calendar = Calendar(identifier: .gregorian)

    private func time(day: Int, hour: Int, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    private func segment(_ start: Date, _ minutes: Double, _ stage: SleepStage, _ source: String = "Watch") -> SleepSegment {
        SleepSegment(start: start, end: start.addingTimeInterval(minutes * 60), stage: stage, source: source)
    }

    @Test func buildsNightAssignedToWakeDayAndPrefersStagedSource() throws {
        let bed = time(day: 9, hour: 23)
        let segments = [
            segment(bed, 90, .core),
            segment(bed.addingTimeInterval(90 * 60), 5, .awake),
            segment(bed.addingTimeInterval(95 * 60), 60, .deep),
            segment(bed.addingTimeInterval(155 * 60), 300, .rem),
            // iPhone recorded the same night without stages and longer: must not win.
            segment(bed, 500, .asleepUnspecified, "iPhone"),
        ]
        let nights = SleepNightBuilder.nights(from: segments, calendar: calendar)
        let night = try #require(nights[calendar.startOfDay(for: time(day: 10, hour: 0))])
        #expect(night.source == "Watch")
        #expect(night.asleep == (90 + 60 + 300) * 60)
        #expect(night.awakenings == 1)
        #expect(nights.count == 1)
    }

    @Test func napsAreIgnored() {
        let nap = [segment(time(day: 10, hour: 14), 40, .core)]
        #expect(SleepNightBuilder.nights(from: nap, calendar: calendar).isEmpty)
    }

    @Test func fullNightScoresHigh() {
        let night = SleepNight(
            wakeDay: calendar.startOfDay(for: time(day: 10, hour: 7)),
            start: time(day: 9, hour: 23), end: time(day: 10, hour: 7),
            asleep: 7.8 * 3600, awake: 12 * 60, awakenings: 2,
            deep: 3600, rem: 6000, core: 18000, source: "Watch"
        )
        let previous = (1...5).map { offset -> SleepNight in
            let wake = calendar.date(byAdding: .day, value: -offset, to: night.wakeDay)!
            return SleepNight(wakeDay: wake, start: wake.addingTimeInterval(-3600), end: wake.addingTimeInterval(7 * 3600),
                              asleep: 7.5 * 3600, awake: 0, awakenings: 0, deep: 0, rem: 0, core: 0, source: "Watch")
        }
        let score = SleepScorer.score(night, previous: previous, calendar: calendar)
        #expect(score.total == 100)
    }

    @Test func shortNightLosesDurationPoints() {
        let night = SleepNight(
            wakeDay: calendar.startOfDay(for: time(day: 10, hour: 6)),
            start: time(day: 10, hour: 1), end: time(day: 10, hour: 6),
            asleep: 5 * 3600, awake: 0, awakenings: 0, deep: 0, rem: 0, core: 0, source: "Watch"
        )
        let score = SleepScorer.score(night, previous: [], calendar: calendar)
        let duration = score.components.first { $0.title == "Duration" }?.points
        #expect(duration == 20)   // 50 − 2.5h × 12
    }

    @Test func readinessDropsWhenHRVFallsAndHeartRateRises() throws {
        let baselineHRV = [50.0, 52, 48, 51, 49, 50, 50]
        let baselineRHR = [55.0, 56, 54, 55, 55, 56, 54]
        let good = try #require(ReadinessScorer.score(
            hrv: 55, hrvBaseline: baselineHRV, restingHR: 53, restingHRBaseline: baselineRHR,
            sleepScore: 90, yesterdayActive: 500, activeBaseline: [500, 520, 480, 510, 490]
        ))
        let bad = try #require(ReadinessScorer.score(
            hrv: 35, hrvBaseline: baselineHRV, restingHR: 62, restingHRBaseline: baselineRHR,
            sleepScore: 55, yesterdayActive: 1100, activeBaseline: [500, 520, 480, 510, 490]
        ))
        #expect(good.score >= 80)
        #expect(bad.score < 60)
    }

    @Test func readinessNeedsHeartData() {
        #expect(ReadinessScorer.score(hrv: nil, hrvBaseline: [], restingHR: nil, restingHRBaseline: [],
                                      sleepScore: 90, yesterdayActive: 400, activeBaseline: [400, 400, 400, 400, 400]) == nil)
    }
}

struct EnergySampleClassifierTests {
    @Test func scaleDailyBMRIsSnapshot() {
        // Renpho-style: 1,850 kcal stamped at one moment.
        #expect(EnergySampleClassifier.isDailySnapshot(kcal: 1850, duration: 0))
        // Same total spread over a whole day is real data.
        #expect(!EnergySampleClassifier.isDailySnapshot(kcal: 1850, duration: 86_400))
    }

    @Test func continuousRestingSamplesAreNotSnapshots() {
        #expect(!EnergySampleClassifier.isDailySnapshot(kcal: 1.2, duration: 60))
        #expect(!EnergySampleClassifier.isDailySnapshot(kcal: 75, duration: 3600))
        // Small samples are never snapshots, whatever their rate.
        #expect(!EnergySampleClassifier.isDailySnapshot(kcal: 290, duration: 600))
    }
}

struct BasalEstimatorTests {
    private let calendar = Calendar(identifier: .gregorian)

    private func date(_ hour: Int, dayOffset: Int = 0) -> Date {
        let base = calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: hour))!
        return calendar.date(byAdding: .day, value: dayOffset, to: base)!
    }

    @Test func usesHealthKitValueForPastDays() {
        let result = BasalEstimator.resolve(
            healthKitBasal: 1650, fallbackBMR: 1800, day: date(0), now: date(12, dayOffset: 1), project: true, calendar: calendar
        )
        #expect(result == .init(value: 1650, isEstimated: false))
    }

    @Test func projectsTodaysBasalWhenEnabled() {
        let result = BasalEstimator.resolve(
            healthKitBasal: 850, fallbackBMR: 1800, day: date(0), now: date(12), project: true, calendar: calendar
        )
        #expect(result.isEstimated)
        #expect(abs(result.value - 1700) < 0.001)
    }

    @Test func proratesFallbackForTodayWithoutHealthData() {
        let result = BasalEstimator.resolve(
            healthKitBasal: 0, fallbackBMR: 1800, day: date(0), now: date(6), project: false, calendar: calendar
        )
        #expect(result.isEstimated)
        #expect(abs(result.value - 450) < 0.001)
    }
}

struct BodyCompositionTests {
    private let now = Date(timeIntervalSince1970: 1_780_000_000)

    private func measure(_ value: Double, minutesAgo: Double = 0) -> BodyMeasurement {
        BodyMeasurement(value: value, date: now.addingTimeInterval(-minutesAgo * 60), sourceName: "Renpho Health")
    }

    @Test func derivesFatAndLeanMassFromWeightAndBodyFat() throws {
        let body = BodyComposition(weightKg: measure(80), bodyFatFraction: measure(0.25))
        #expect(body.bodyFatPercent == 25)
        #expect(try #require(body.fatMassKg) == 20)
        #expect(try #require(body.resolvedLeanMassKg) == 60)
    }

    @Test func prefersMeasuredLeanMass() {
        let body = BodyComposition(weightKg: measure(80), bodyFatFraction: measure(0.25), leanMassKg: measure(57.5))
        #expect(body.resolvedLeanMassKg == 57.5)
    }

    @Test func latestPicksMostRecentReading() {
        let body = BodyComposition(weightKg: measure(80, minutesAgo: 60), bmi: measure(24.1, minutesAgo: 5))
        #expect(body.latest?.value == 24.1)
        #expect(!body.isEmpty)
        #expect(BodyComposition.empty.isEmpty)
    }
}

struct ProgressTests {
    private let goals = GoalsSnapshot(calorieTarget: 2000, proteinTargetG: 150, targetDeficit: 500)
    private let calendar = Calendar(identifier: .gregorian)

    private func day(_ offset: Int, eaten: Double, protein: Double, meals: Int = 3, weight: Double? = nil) -> DayRecord {
        let base = calendar.date(from: DateComponents(year: 2026, month: 11, day: 1))!
        return DayRecord(
            day: calendar.date(byAdding: .day, value: offset, to: base)!,
            consumed: eaten, proteinG: protein, basal: 1800, active: 500, mealCount: meals, weightKg: weight
        )
    }

    @Test func averagesIgnoreUnloggedDays() {
        let stats = PeriodStats.make([
            day(0, eaten: 1800, protein: 150, weight: 82),
            day(1, eaten: 0, protein: 0, meals: 0),
            day(2, eaten: 2200, protein: 100, weight: 81.4),
        ], goals: goals)
        #expect(stats.loggedDays == 2)
        #expect(stats.avgIntake == 2000)
        #expect(stats.avgDeficit == 300)
        #expect(stats.loggingRate == 2.0 / 3.0)
        #expect(stats.calorieTargetRate == 0.5)   // 1800 on target, 2200 over 105%
        #expect(stats.proteinTargetRate == 0.5)
        #expect(abs((stats.weightChangeKg ?? 0) + 0.6) < 0.0001)
    }

    @Test func metricsMarkBetterAndWorse() {
        let current = PeriodStats.make([day(0, eaten: 1800, protein: 160)], goals: goals)
        let previous = PeriodStats.make([day(0, eaten: 2300, protein: 100)], goals: goals)
        let metrics = ProgressAnalyzer.metrics(focus: current, baseline: previous, kind: .weekly)
        let byTitle = Dictionary(uniqueKeysWithValues: metrics.map { ($0.title, $0) })
        #expect(byTitle["Avg deficit"]?.trend == .better)
        #expect(byTitle["Avg protein"]?.trend == .better)
        #expect(byTitle["Avg intake"]?.trend == .neutral)
    }

    @Test func dailyReviewsYesterdayMorningAndTodayEvening() {
        let morning = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 8))!
        let evening = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 21))!
        let am = CoachPeriods.make(for: .daily, now: morning, calendar: calendar)
        let pm = CoachPeriods.make(for: .daily, now: evening, calendar: calendar)
        #expect(calendar.component(.day, from: am.focus[0]) == 30)
        #expect(am.planLabel == "Plan for today")
        #expect(calendar.component(.day, from: pm.focus[0]) == 1)
        #expect(pm.planLabel == "Plan for tomorrow")
        #expect(am.baseline.count == 7)
    }

    @Test func weeklyComparesTwoAdjacentWeeks() {
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 10))!
        let periods = CoachPeriods.make(for: .weekly, now: now, calendar: calendar)
        #expect(periods.focus.count == 7)
        #expect(periods.baseline.count == 7)
        let gap = calendar.dateComponents([.day], from: periods.baseline.last!, to: periods.focus.first!).day
        #expect(gap == 1)
    }
}

struct SavedFoodTests {
    @Test func keyIgnoresCaseAndExtraSpaces() {
        #expect(SavedFood.key(name: "Chicken  Breast ", portion: "200 G") == SavedFood.key(name: "chicken breast", portion: "200 g"))
        #expect(SavedFood.key(name: "Rice", portion: "100 g") != SavedFood.key(name: "Rice", portion: "200 g"))
    }

    @Test func scalesServings() {
        let food = SavedFood(draft: FoodDraft(
            name: "Greek yogurt", portion: "170 g", calories: 100, proteinG: 17, carbsG: 6, fatG: 0.7, confidence: .medium
        ))
        let half = food.draft(servings: 0.5)
        #expect(half.calories == 50)
        #expect(half.proteinG == 8.5)
        // The multiplier is shown in the user's locale ("0.5" or "0,5").
        #expect(half.portion == "\(0.5.formatted(.number.precision(.fractionLength(0...2)))) × 170 g")
        #expect(food.draft().portion == "170 g")
    }
}

struct FoodAnalysisTests {
    private let json = """
    {
      "items": [
        {"name": "Grilled chicken breast", "estimated_portion": "200 g", "calories": 330, "protein_g": 62, "carbs_g": 0, "fat_g": 7.2, "confidence": "high"},
        {"name": "Basmati rice", "estimated_portion": "150 g cooked", "calories": 195, "protein_g": 4.1, "carbs_g": 42, "fat_g": 0.5, "confidence": "medium"}
      ],
      "total_calories": 999,
      "notes": "Assumed skinless chicken."
    }
    """

    @Test func decodesStrictJSON() throws {
        let analysis = try ClaudeAPIClient.decodeJSON(json, as: FoodAnalysis.self)
        #expect(analysis.items.count == 2)
        #expect(analysis.items[0].confidence == .high)
        #expect(analysis.items[1].estimatedPortion == "150 g cooked")
    }

    @Test func sanitizingReconcilesTotal() throws {
        let analysis = try ClaudeAPIClient.decodeJSON(json, as: FoodAnalysis.self)
        #expect(FoodRecognitionService.sanitized(analysis).totalCalories == 525)
    }

    @Test func malformedJSONThrowsTypedError() {
        #expect(throws: ClaudeError.self) {
            try ClaudeAPIClient.decodeJSON("{\"items\": 3}", as: FoodAnalysis.self)
        }
    }
}

struct ClaudeClientTests {
    private let config = ClaudeRequestConfig(apiKey: "sk-ant-test", model: "claude-sonnet-5-5", effort: .medium)

    @Test func requestBodyUsesStructuredOutputAndImageBlock() throws {
        let body = try ClaudeAPIClient.makeRequestBody(
            system: "sys",
            content: [.jpegImage(Data([0xFF, 0xD8])), .text("half portion")],
            schema: FoodRecognitionService.schema,
            config: config
        )
        let object = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(object["model"] as? String == "claude-sonnet-5-5")
        #expect(object["fallbacks"] as? String == "default")
        #expect(object["temperature"] == nil)

        let outputConfig = try #require(object["output_config"] as? [String: Any])
        let format = try #require(outputConfig["format"] as? [String: Any])
        #expect(format["type"] as? String == "json_schema")

        let messages = try #require(object["messages"] as? [[String: Any]])
        let content = try #require(messages.first?["content"] as? [[String: Any]])
        #expect(content.first?["type"] as? String == "image")
        let source = try #require(content.first?["source"] as? [String: Any])
        #expect(source["media_type"] as? String == "image/jpeg")
    }

    @Test func refusalIsSurfaced() {
        let data = Data("""
        {"content": [], "stop_reason": "refusal", "stop_details": {"type": "refusal", "category": "cyber", "explanation": "nope"}}
        """.utf8)
        #expect(throws: ClaudeError.refusal(category: "cyber", explanation: "nope")) {
            try ClaudeAPIClient.extractText(from: data)
        }
    }

    @Test func textBlocksAreExtractedIgnoringThinking() throws {
        let data = Data("""
        {"content": [{"type": "thinking", "thinking": ""}, {"type": "text", "text": "{}"}], "stop_reason": "end_turn"}
        """.utf8)
        #expect(try ClaudeAPIClient.extractText(from: data) == "{}")
    }

    @Test func httpStatusMapping() {
        #expect(throws: ClaudeError.invalidAPIKey) { try ClaudeAPIClient.validate(status: 401, data: Data()) }
        #expect(throws: ClaudeError.overloaded) { try ClaudeAPIClient.validate(status: 529, data: Data()) }
    }
}
