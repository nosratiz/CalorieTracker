import Charts
import SwiftUI

// MARK: - Activity

struct ActivityCard: View {
    let activeEnergy: Double
    let activity: ActivitySnapshot?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Activity", systemImage: "flame.circle.fill", trailing: "Apple Health")

            HStack(spacing: 18) {
                ZStack {
                    ProgressRing(progress: moveProgress, color: Palette.active, lineWidth: 12)
                    VStack(spacing: 0) {
                        Text(activeEnergy.wholeNumber)
                            .font(.title3.weight(.bold).monospacedDigit())
                            .contentTransition(.numericText())
                        Text("active kcal")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 104, height: 104)

                VStack(alignment: .leading, spacing: 10) {
                    if let goal = activity?.moveGoal {
                        statRow("Move", "\(activeEnergy.wholeNumber)/\(goal.wholeNumber) kcal", Palette.active, "flame.fill")
                    }
                    statRow("Exercise", minutesText, Palette.carbs, "figure.run")
                    if let stand = activity?.standHours {
                        statRow("Stand", "\(Int(stand))\(activity?.standGoal.map { "/\(Int($0))" } ?? "") h", Palette.basal, "figure.stand")
                    }
                    statRow("Steps", (activity?.steps ?? 0).wholeNumber, Palette.fat, "shoeprints.fill")
                }
            }

            if let hourly = activity?.hourly, hourly.contains(where: { $0.kcal > 0 }) {
                Chart(hourly) { bucket in
                    BarMark(x: .value("Hour", bucket.hour, unit: .hour), y: .value("kcal", bucket.kcal))
                        .foregroundStyle(Palette.active.gradient)
                        .cornerRadius(3)
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .hour, count: 6)) {
                        AxisValueLabel(format: .dateTime.hour())
                    }
                }
                .chartYAxis(.hidden)
                .frame(height: 80)
            }
        }
        .card()
    }

    private var moveProgress: Double {
        guard let goal = activity?.moveGoal, goal > 0 else { return 0 }
        return activeEnergy / goal
    }

    private var minutesText: String {
        let minutes = Int(activity?.exerciseMinutes ?? 0)
        guard let goal = activity?.exerciseGoal else { return "\(minutes) min" }
        return "\(minutes)/\(Int(goal)) min"
    }

    private func statRow(_ title: String, _ value: String, _ color: Color, _ symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.caption)
                .foregroundStyle(color)
                .frame(width: 16)
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.subheadline.weight(.semibold).monospacedDigit())
        }
    }
}

// MARK: - Readiness

struct ReadinessCard: View {
    let recovery: RecoveryDay?

    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Readiness", systemImage: "bolt.heart.fill")

            if let readiness = recovery?.readiness {
                Button { withAnimation(.smooth) { expanded.toggle() } } label: {
                    HStack(spacing: 18) {
                        ScoreRing(score: readiness.score, color: color(for: readiness.score))
                            .frame(width: 92, height: 92)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(readiness.label)
                                .font(.title3.weight(.bold))
                                .foregroundStyle(color(for: readiness.score))
                            Text(readiness.advice)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down")
                            .rotationEffect(.degrees(expanded ? 180 : 0))
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)

                if expanded {
                    ComponentBreakdown(components: readiness.components, color: color(for: readiness.score))
                    Text("Calculated by this app from Apple Health HRV, resting heart rate, sleep and activity, compared with your own 30-day normal.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("Readiness needs about a week of Apple Watch data (overnight HRV or resting heart rate). Wear your Watch to sleep and it will appear here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .card()
    }

    private func color(for score: Int) -> Color {
        switch score {
        case 80...: Palette.deficit
        case 60..<80: Palette.fat
        default: Palette.surplus
        }
    }
}

// MARK: - Sleep

struct SleepCard: View {
    let recovery: RecoveryDay?

    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Sleep", systemImage: "bed.double.fill", trailing: recovery?.sleep?.source)

            if let night = recovery?.sleep, let score = recovery?.sleepScore {
                Button { withAnimation(.smooth) { expanded.toggle() } } label: {
                    HStack(spacing: 18) {
                        ScoreRing(score: score.total, color: Palette.basal)
                            .frame(width: 92, height: 92)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(formatDuration(night.asleep))
                                .font(.title2.weight(.bold).monospacedDigit())
                            Text("\(score.label) · \(night.start.formatted(date: .omitted, time: .shortened)) – \(night.end.formatted(date: .omitted, time: .shortened))")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down")
                            .rotationEffect(.degrees(expanded ? 180 : 0))
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)

                if night.hasStages {
                    SleepStagesBar(night: night)
                }

                if expanded {
                    ComponentBreakdown(components: score.components, color: Palette.basal)
                    Text("Sleep score is calculated by this app from your Apple Health sleep data. Apple doesn't share its own Sleep Score with other apps, so numbers may differ slightly.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("No sleep recorded for last night. Wear your Apple Watch to bed with Sleep Focus on, or use any sleep app that saves to Apple Health.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .card()
    }
}

private struct SleepStagesBar: View {
    let night: SleepNight

    private var stages: [(String, TimeInterval, Color)] {
        [
            ("Deep", night.deep, Palette.basal),
            ("Core", night.core, Palette.carbs),
            ("REM", night.rem, Palette.protein),
            ("Awake", night.awake, Palette.fat),
        ]
    }

    var body: some View {
        let total = max(stages.reduce(0) { $0 + $1.1 }, 1)
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { proxy in
                HStack(spacing: 2) {
                    ForEach(stages, id: \.0) { stage in
                        Capsule()
                            .fill(stage.2.gradient)
                            .frame(width: max(0, proxy.size.width * stage.1 / total - 2))
                    }
                }
            }
            .frame(height: 10)
            HStack(spacing: 12) {
                ForEach(stages, id: \.0) { stage in
                    HStack(spacing: 4) {
                        Circle().fill(stage.2).frame(width: 6, height: 6)
                        Text("\(stage.0) \(formatDuration(stage.1))")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

// MARK: - Shared

struct ScoreRing: View {
    let score: Int
    let color: Color

    var body: some View {
        ZStack {
            ProgressRing(progress: Double(score) / 100, color: color, lineWidth: 11)
            Text("\(score)")
                .font(.title.weight(.heavy).monospacedDigit())
                .contentTransition(.numericText(value: Double(score)))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Score \(score) out of 100")
    }
}

private struct ComponentBreakdown: View {
    let components: [ScoreComponent]
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(components) { component in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(component.title).font(.subheadline.weight(.semibold))
                        Spacer()
                        Text("\(Int(component.points.rounded()))/\(Int(component.maxPoints))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    ProgressView(value: component.fraction)
                        .tint(color)
                    Text(component.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .transition(.opacity.combined(with: .move(edge: .top)))
    }
}
