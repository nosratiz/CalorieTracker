import Charts
import SwiftUI

struct TrendsView: View {
    @Bindable var viewModel: TrendsViewModel
    let dataVersion: Int

    private struct ReloadKey: Equatable {
        let range: TrendsViewModel.Range
        let version: Int
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Picker("Range", selection: $viewModel.range) {
                        ForEach(TrendsViewModel.Range.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    summaryGrid
                    DailyBreakdownCard(summaries: viewModel.summaries)
                    EnergyChartCard(summaries: viewModel.summaries)
                    DeficitChartCard(summaries: viewModel.summaries)
                    if !viewModel.availableBodyMetrics.isEmpty {
                        BodyTrendCard(viewModel: viewModel)
                    }
                    if viewModel.loggedDays.count < viewModel.summaries.count {
                        InlineNotice(message: "Averages only include days with at least one logged meal.")
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
            }
            .screenBackground()
            .navigationTitle("Trends")
            .overlay {
                if viewModel.isLoading && viewModel.summaries.isEmpty { ProgressView() }
            }
            .refreshable { await viewModel.load() }
            .task(id: ReloadKey(range: viewModel.range, version: dataVersion)) {
                await viewModel.load()
            }
            .errorAlert($viewModel.errorMessage)
        }
    }

    private var summaryGrid: some View {
        Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            GridRow {
                StatTile(title: "Avg intake", value: viewModel.averageIntake.kcal, systemImage: "fork.knife", color: Palette.calories)
                StatTile(title: "Avg burned", value: viewModel.averageBurned.kcal, systemImage: "flame.fill", color: Palette.basal)
            }
            GridRow {
                StatTile(
                    title: viewModel.averageDeficit >= 0 ? "Avg deficit" : "Avg surplus",
                    value: abs(viewModel.averageDeficit).kcal,
                    systemImage: "arrow.down.right",
                    color: viewModel.averageDeficit >= 0 ? Palette.deficit : Palette.surplus
                )
                StatTile(
                    title: "Est. fat change",
                    value: String(format: "%+.2f kg", -viewModel.estimatedFatLossKg),
                    systemImage: "scalemass.fill",
                    color: Palette.active,
                    footnote: "7,700 kcal ≈ 1 kg"
                )
            }
        }
    }
}

/// Exact per-day numbers (newest first) behind the averages and charts.
private struct DailyBreakdownCard: View {
    let summaries: [DailySummary]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Day by day", systemImage: "tablecells", trailing: "kcal")
            Grid(alignment: .trailing, horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    Text("Day").gridColumnAlignment(.leading)
                    Text("Eaten")
                    Text("BMR")
                    Text("Active")
                    Text("Burned")
                    Text("Net")
                }
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)

                Divider()

                ForEach(summaries.reversed()) { day in
                    let balance = day.balance
                    GridRow {
                        Text(day.day.formatted(.dateTime.weekday(.abbreviated).day()))
                            .gridColumnAlignment(.leading)
                        Text(day.mealCount > 0 ? balance.consumed.wholeNumber : "—")
                            .foregroundStyle(Palette.calories)
                        Text(balance.basal.wholeNumber + (day.basalIsEstimated ? "*" : ""))
                            .foregroundStyle(Palette.basal)
                        Text(balance.active.wholeNumber)
                            .foregroundStyle(Palette.active)
                        Text(balance.totalBurned.wholeNumber)
                        Text(day.mealCount > 0 ? String(format: "%+d", Int(-balance.net.rounded())) : "—")
                            .foregroundStyle(day.mealCount == 0 ? .secondary : Palette.status(balance.status))
                    }
                    .font(.caption.monospacedDigit())
                }
            }
            Text("Net: − = deficit, + = surplus. * BMR estimated (no Apple Health resting energy, or today projected). — no meals logged.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .card()
    }
}

private struct EnergyChartCard: View {
    let summaries: [DailySummary]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Eaten vs burned", systemImage: "chart.bar.fill")
            Chart {
                ForEach(summaries) { day in
                    BarMark(
                        x: .value("Day", day.day, unit: .day),
                        y: .value("kcal", day.consumedCalories)
                    )
                    .foregroundStyle(by: .value("Type", "Eaten"))
                    .position(by: .value("Type", "Eaten"))
                    .cornerRadius(4)

                    BarMark(
                        x: .value("Day", day.day, unit: .day),
                        y: .value("kcal", day.balance.totalBurned)
                    )
                    .foregroundStyle(by: .value("Type", "Burned"))
                    .position(by: .value("Type", "Burned"))
                    .cornerRadius(4)
                }
            }
            .chartForegroundStyleScale(["Eaten": Palette.calories, "Burned": Palette.basal])
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: summaries.count > 14 ? 7 : 2)) {
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                }
            }
            .frame(height: 220)
        }
        .card()
    }
}

private struct DeficitChartCard: View {
    let summaries: [DailySummary]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Daily balance", systemImage: "plusminus")
            Chart(summaries) { day in
                BarMark(
                    x: .value("Day", day.day, unit: .day),
                    y: .value("Net", day.mealCount > 0 ? day.balance.net : 0)
                )
                .foregroundStyle(day.balance.net >= 0 ? Palette.deficit.gradient : Palette.surplus.gradient)
                .cornerRadius(4)
                RuleMark(y: .value("Zero", 0))
                    .foregroundStyle(.secondary.opacity(0.4))
            }
            .chartYAxisLabel("kcal deficit (+) / surplus (−)")
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: summaries.count > 14 ? 7 : 2)) {
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                }
            }
            .frame(height: 180)
        }
        .card()
    }
}

/// Weight / body fat / lean mass over time (e.g. from a Renpho scale via Apple Health).
private struct BodyTrendCard: View {
    @Bindable var viewModel: TrendsViewModel

    private var metric: TrendsViewModel.BodyMetric {
        let available = viewModel.availableBodyMetrics
        return available.contains(viewModel.bodyMetric) ? viewModel.bodyMetric : (available.first ?? .weight)
    }

    private var points: [(Date, Double)] { viewModel.points(for: metric) }

    private var color: Color {
        switch metric {
        case .weight: Palette.carbs
        case .bodyFat: Palette.fat
        case .leanMass: Palette.protein
        }
    }

    private var domain: ClosedRange<Double> {
        let values = points.map(\.1)
        let padding = metric == .bodyFat ? 0.5 : 1
        let low = (values.min() ?? 0) - padding
        let high = (values.max() ?? 1) + padding
        return low...high
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(
                title: "Body",
                systemImage: "figure.stand",
                trailing: viewModel.change(for: metric).map { String(format: "%+.1f %@", $0, metric.unit) }
            )
            if viewModel.availableBodyMetrics.count > 1 {
                Picker("Metric", selection: $viewModel.bodyMetric) {
                    ForEach(viewModel.availableBodyMetrics) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Chart {
                ForEach(points, id: \.0) { point in
                    LineMark(x: .value("Day", point.0, unit: .day), y: .value(metric.rawValue, point.1))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(color)
                    AreaMark(
                        x: .value("Day", point.0, unit: .day),
                        yStart: .value("min", domain.lowerBound),
                        yEnd: .value(metric.rawValue, point.1)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(color.opacity(0.15).gradient)
                    PointMark(x: .value("Day", point.0, unit: .day), y: .value(metric.rawValue, point.1))
                        .foregroundStyle(color)
                        .symbolSize(24)
                }
            }
            .chartYScale(domain: domain)
            .frame(height: 180)
            .animation(.smooth, value: metric)

            if let source = viewModel.bodySource {
                Text("Source: \(source) via Apple Health")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .card()
    }
}
