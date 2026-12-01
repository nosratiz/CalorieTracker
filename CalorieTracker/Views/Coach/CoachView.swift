import SwiftUI

struct CoachView: View {
    @Bindable var viewModel: CoachViewModel
    let openSettings: () -> Void

    @FocusState private var questionFocused: Bool

    private var kind: CoachReportKind { viewModel.selectedKind }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    KindPicker(viewModel: viewModel)

                    if !viewModel.hasAPIKey {
                        SetupCard(
                            title: "Connect Claude",
                            message: "Your coach needs an Anthropic API key.",
                            systemImage: "key.fill",
                            buttonTitle: "Open Settings",
                            tint: Palette.brand,
                            action: openSettings
                        )
                    }

                    if kind == .question {
                        askCard
                    } else {
                        CheckInHeader(viewModel: viewModel, kind: kind)
                    }

                    if viewModel.isGenerating(kind) {
                        ThinkingCard(kind: kind)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    if let latest = viewModel.latest(kind) {
                        CoachReportCard(report: latest) { viewModel.applyTargets(from: latest) }
                    } else if !viewModel.isGenerating(kind) {
                        ContentUnavailableView(
                            "No \(kind.title.lowercased()) report yet",
                            systemImage: kind.symbol,
                            description: Text(viewModel.dueDescription(kind))
                        )
                    }

                    historySection
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
                .animation(.smooth, value: viewModel.generating)
                .animation(.smooth, value: kind)
            }
            .scrollDismissesKeyboard(.interactively)
            .screenBackground()
            .navigationTitle("Coach")
            .task {
                viewModel.load()
                await viewModel.autoGenerateIfNeeded()
            }
            .errorAlert($viewModel.errorMessage)
            .alert("Targets updated", isPresented: Binding(
                get: { viewModel.confirmation != nil },
                set: { if !$0 { viewModel.confirmation = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(viewModel.confirmation ?? "")
            }
        }
    }

    @ViewBuilder
    private var historySection: some View {
        let history = viewModel.history(kind)
        if !history.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Earlier", systemImage: "clock.arrow.circlepath")
                ForEach(history) { report in
                    DisclosureGroup {
                        CoachReportBody(report: report, onApplyTargets: nil)
                            .padding(.top, 8)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(report.headline).font(.subheadline.weight(.semibold))
                            Text(report.periodLabel.isEmpty
                                 ? report.createdAt.formatted(date: .abbreviated, time: .shortened)
                                 : report.periodLabel)
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .contextMenu {
                        Button("Delete", systemImage: "trash", role: .destructive) { viewModel.delete(report) }
                    }
                }
            }
            .card()
        }
    }

    private var askCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Ask your coach", systemImage: "bubble.left.and.text.bubble.right.fill")
            TextField("e.g. “Why isn't my weight moving?”", text: $viewModel.question, axis: .vertical)
                .lineLimit(1...4)
                .focused($questionFocused)
                .padding(12)
                .background(Color.secondary.opacity(0.08), in: .rect(cornerRadius: 14, style: .continuous))
            Button {
                questionFocused = false
                Task { await viewModel.generate(.question) }
            } label: {
                Label("Ask Claude", systemImage: "sparkles")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.glassProminent)
            .tint(Palette.brand)
            .disabled(viewModel.isGenerating(.question) || !viewModel.hasAPIKey
                      || viewModel.question.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .card()
    }
}

// MARK: - Picker & header

private struct KindPicker: View {
    @Bindable var viewModel: CoachViewModel

    var body: some View {
        HStack(spacing: 8) {
            ForEach(CoachReportKind.allCases) { kind in
                let selected = viewModel.selectedKind == kind
                Button {
                    viewModel.selectedKind = kind
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: kind.symbol)
                            .font(.subheadline)
                        Text(kind.title)
                            .font(.caption.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .overlay(alignment: .topTrailing) {
                        if viewModel.isDue(kind) {
                            Circle().fill(Palette.brand).frame(width: 8, height: 8)
                                .accessibilityLabel("Due")
                        }
                    }
                }
                .buttonStyle(.glass)
                .tint(selected ? Palette.brand : nil)
                .foregroundStyle(selected ? Palette.brand : .primary)
            }
        }
        .sensoryFeedback(.selection, trigger: viewModel.selectedKind)
    }
}

private struct CheckInHeader: View {
    let viewModel: CoachViewModel
    let kind: CoachReportKind

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(title: "\(kind.title) check-in", systemImage: kind.symbol)
                if viewModel.isDue(kind) {
                    Text("Due")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Palette.brand)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Palette.brand.opacity(0.15), in: .capsule)
                }
            }
            Text(viewModel.dueDescription(kind))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button {
                Task { await viewModel.generate(kind) }
            } label: {
                Label(viewModel.latest(kind) == nil || viewModel.isDue(kind) ? "Run check-in" : "Refresh",
                      systemImage: "sparkles")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.glassProminent)
            .tint(Palette.brand)
            .disabled(viewModel.isGenerating(kind) || !viewModel.hasAPIKey)
        }
        .card()
    }
}

private struct ThinkingCard: View {
    let kind: CoachReportKind

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "sparkles")
                .font(.title2)
                .foregroundStyle(Palette.brandGradient)
                .symbolEffect(.variableColor.iterative, options: .repeat(.continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text("Analyzing your \(kind == .question ? "data" : kind.title.lowercased() + " data")…").font(.headline)
                Text("Meals, energy, workouts, weight and body composition").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .card()
    }
}

// MARK: - Report

struct CoachReportCard: View {
    let report: CoachingReport
    let onApplyTargets: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                StatusBadge(status: report.status)
                Spacer()
                Text(report.createdAt.formatted(.relative(presentation: .named)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !report.periodLabel.isEmpty {
                Text(report.periodLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            Text(report.headline)
                .font(.title2.weight(.bold))
            if !report.question.isEmpty {
                Label(report.question, systemImage: "quote.opening")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            CoachReportBody(report: report, onApplyTargets: onApplyTargets)
        }
        .card(padding: 20)
    }
}

private struct StatusBadge: View {
    let status: CoachStatus

    private var color: Color {
        switch status {
        case .onTrack: Palette.deficit
        case .needsAttention: Palette.fat
        case .offTrack: Palette.surplus
        }
    }

    var body: some View {
        Text(status.title)
            .font(.caption.weight(.bold))
            .textCase(.uppercase)
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(color.opacity(0.15), in: .capsule)
    }
}

struct CoachReportBody: View {
    let report: CoachingReport
    let onApplyTargets: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(report.summary)

            if !report.metrics.isEmpty {
                ProgressGrid(metrics: report.metrics)
            }

            if !report.wins.isEmpty {
                ReportSection(title: "What's working", systemImage: "hand.thumbsup.fill", color: Palette.deficit) {
                    ForEach(report.wins, id: \.self) { win in
                        Label(win, systemImage: "checkmark.circle.fill")
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(Palette.deficit)
                            .font(.subheadline)
                    }
                }
            }

            if !report.issues.isEmpty {
                ReportSection(title: "What to fix", systemImage: "exclamationmark.triangle.fill", color: Palette.surplus) {
                    ForEach(report.issues, id: \.self) { issue in
                        IssueRow(issue: issue)
                    }
                }
            }

            if !report.planFocus.isEmpty || report.suggestedCalorieTarget > 0 {
                PlanSection(report: report, onApplyTargets: onApplyTargets)
            }

            if !report.actionItems.isEmpty {
                ReportSection(title: "Do next", systemImage: "list.bullet", color: Palette.brand) {
                    ForEach(Array(report.actionItems.enumerated()), id: \.offset) { index, item in
                        HStack(alignment: .top, spacing: 10) {
                            Text("\(index + 1)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(width: 20, height: 20)
                                .background(Palette.brand.gradient, in: .circle)
                            Text(item).font(.subheadline)
                        }
                    }
                }
            }

            if !report.insights.isEmpty {
                ReportSection(title: "Insights", systemImage: "lightbulb.fill", color: Palette.carbs) {
                    ForEach(report.insights, id: \.self) { insight in
                        InsightRow(insight: insight)
                    }
                }
            }
        }
    }
}

private struct ReportSection<Content: View>: View {
    let title: String
    let systemImage: String
    let color: Color
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: systemImage)
                .font(.headline)
                .foregroundStyle(color)
            content
        }
    }
}

/// Exact numbers for the period vs the comparison period, with better/worse arrows.
private struct ProgressGrid: View {
    let metrics: [CoachMetricSnapshot]

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Progress", systemImage: "chart.bar.xaxis")
                .font(.headline)
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(metrics) { MetricTile(metric: $0) }
            }
        }
    }
}

private struct MetricTile: View {
    let metric: CoachMetricSnapshot

    private var trendColor: Color {
        switch metric.trend {
        case .better: Palette.deficit
        case .worse: Palette.surplus
        case .same, .neutral: .secondary
        }
    }

    private var arrow: String {
        guard let delta = metric.delta else { return "minus" }
        if metric.trend == .same { return "equal" }
        return delta > 0 ? "arrow.up.right" : "arrow.down.right"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(metric.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(metric.formatted(metric.current))
                .font(.headline.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let previous = metric.previous {
                HStack(spacing: 4) {
                    Image(systemName: arrow)
                        .font(.caption2.weight(.bold))
                    Text("was \(metric.formatted(previous))")
                        .font(.caption2.monospacedDigit())
                        .lineLimit(1)
                }
                .foregroundStyle(trendColor)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(trendColor.opacity(metric.trend == .neutral || metric.trend == .same ? 0.06 : 0.12),
                    in: .rect(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct IssueRow: View {
    let issue: CoachIssue

    private var color: Color {
        switch issue.severity {
        case .high: Palette.surplus
        case .medium: Palette.fat
        case .low: Palette.carbs
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(color)
                .frame(width: 4)
            VStack(alignment: .leading, spacing: 2) {
                Text(issue.title).font(.subheadline.weight(.semibold))
                Text(issue.detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct PlanSection: View {
    let report: CoachingReport
    let onApplyTargets: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(report.planLabel.isEmpty ? "Plan" : report.planLabel, systemImage: "target")
                .font(.headline)
                .foregroundStyle(Palette.basal)
            if !report.planFocus.isEmpty {
                Text(report.planFocus).font(.subheadline.weight(.medium))
            }
            if report.suggestedCalorieTarget > 0 {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Targets").font(.caption).foregroundStyle(.secondary)
                        Text("\(report.suggestedCalorieTarget.kcal) · \(report.suggestedProteinG.grams) protein")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                    }
                    Spacer()
                    if let onApplyTargets {
                        Button("Apply", action: onApplyTargets)
                            .buttonStyle(.glass)
                    }
                }
            }
            ForEach(report.mealIdeas, id: \.self) { idea in
                HStack(alignment: .top, spacing: 10) {
                    Text(idea.meal.capitalized)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Palette.brand)
                        .frame(width: 70, alignment: .leading)
                    Text(idea.idea).font(.subheadline)
                }
            }
        }
        .padding(14)
        .background(Palette.basal.opacity(0.08), in: .rect(cornerRadius: 16, style: .continuous))
    }
}

private struct InsightRow: View {
    let insight: CoachInsight

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(color)
                .frame(width: 32, height: 32)
                .background(color.opacity(0.14), in: .rect(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(insight.title).font(.subheadline.weight(.semibold))
                Text(insight.detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private var symbol: String {
        switch insight.category {
        case "nutrition": "fork.knife"
        case "activity": "figure.run"
        case "recovery": "bed.double.fill"
        case "protein": "bolt.heart.fill"
        default: "chart.line.uptrend.xyaxis"
        }
    }

    private var color: Color {
        switch insight.category {
        case "nutrition": Palette.calories
        case "activity": Palette.active
        case "recovery": Palette.basal
        case "protein": Palette.protein
        default: Palette.carbs
        }
    }
}
