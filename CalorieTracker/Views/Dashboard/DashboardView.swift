import SwiftUI

struct DashboardView: View {
    @Bindable var viewModel: DashboardViewModel
    let container: AppContainer
    let navigate: (AppTab) -> Void

    @State private var editingMeal: MealEntry?
    @State private var showingEnergyDetails = false

    private struct ReloadKey: Equatable {
        let day: Date
        let version: Int
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    DayNavigator(viewModel: viewModel)
                    setupCards
                    DeficitHeroCard(
                        balance: viewModel.balance,
                        targetDeficit: viewModel.targetDeficit,
                        basalFootnote: viewModel.basalFootnote,
                        isToday: viewModel.isToday,
                        onShowDetails: { showingEnergyDetails = true }
                    )
                    ActivityCard(activeEnergy: viewModel.health.activeEnergy, activity: viewModel.activity)
                    ReadinessCard(recovery: viewModel.recovery)
                    SleepCard(recovery: viewModel.recovery)
                    CalorieBudgetCard(
                        consumed: viewModel.totals.calories,
                        target: viewModel.goals.calories
                    )
                    MacroRingsCard(totals: viewModel.totals, targets: viewModel.goals)
                    BodyCompositionCard(composition: viewModel.health.body, goalWeightKg: viewModel.goalWeightKg)
                    WorkoutsCard(workouts: viewModel.health.workouts, activeEnergy: viewModel.health.activeEnergy)
                    MealsSection(
                        meals: viewModel.meals,
                        onEdit: { editingMeal = $0 },
                        onDelete: { meal in Task { await viewModel.delete(meal) } },
                        onAdd: { navigate(.log) }
                    )
                    if let notice = viewModel.healthNotice {
                        InlineNotice(message: notice, systemImage: "heart.text.square")
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
                .animation(.smooth, value: viewModel.meals.count)
            }
            .screenBackground()
            .navigationTitle(viewModel.dayTitle)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await viewModel.load() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .symbolEffect(.rotate, isActive: viewModel.isLoading)
                    }
                    .accessibilityLabel("Refresh")
                }
            }
            .refreshable { await viewModel.load() }
            .task(id: ReloadKey(day: viewModel.selectedDay, version: container.dataVersion)) {
                await viewModel.load()
            }
            .sheet(item: $editingMeal) { meal in
                MealEditorView(viewModel: MealEditorViewModel(meal: meal, container: container))
            }
            .sheet(isPresented: $showingEnergyDetails) {
                EnergyDetailsView(viewModel: viewModel)
                    .presentationDetents([.medium, .large])
            }
            .errorAlert($viewModel.errorMessage)
        }
    }

    @ViewBuilder
    private var setupCards: some View {
        if !viewModel.hasAPIKey {
            SetupCard(
                title: "Connect Claude",
                message: "Add your Anthropic API key to log food from photos and get coaching.",
                systemImage: "sparkles",
                buttonTitle: "Add API key",
                tint: Palette.brand
            ) { navigate(.settings) }
        }
        if viewModel.needsHealthAuthorization {
            SetupCard(
                title: "Connect Apple Health",
                message: "Read basal & active energy, workouts and weight to calculate your real deficit.",
                systemImage: "heart.fill",
                buttonTitle: "Connect",
                tint: Palette.surplus
            ) { Task { await viewModel.connectHealth() } }
        }
    }
}

// MARK: - Day navigator

private struct DayNavigator: View {
    @Bindable var viewModel: DashboardViewModel

    var body: some View {
        HStack {
            Button { viewModel.shiftDay(by: -1) } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 36, height: 36)
            }
            .accessibilityLabel("Previous day")

            Spacer()
            VStack(spacing: 2) {
                Text(viewModel.daySubtitle)
                    .font(.subheadline.weight(.semibold))
                if !viewModel.isToday {
                    Button("Back to today") { viewModel.jumpToToday() }
                        .font(.caption)
                }
            }
            Spacer()

            Button { viewModel.shiftDay(by: 1) } label: {
                Image(systemName: "chevron.right")
                    .frame(width: 36, height: 36)
            }
            .disabled(!viewModel.canGoForward)
            .accessibilityLabel("Next day")
        }
        .buttonStyle(.glass)
        .sensoryFeedback(.selection, trigger: viewModel.selectedDay)
    }
}

// MARK: - Hero

struct DeficitHeroCard: View {
    let balance: EnergyBalance
    let targetDeficit: Double
    let basalFootnote: String?
    let isToday: Bool
    let onShowDetails: () -> Void

    private var statusColor: Color { Palette.status(balance.status) }

    private var statusTitle: String {
        switch balance.status {
        case .deficit: "Deficit"
        case .surplus: "Surplus"
        case .balanced: "Maintenance"
        }
    }

    private var statusSymbol: String {
        switch balance.status {
        case .deficit: "arrow.down.right.circle.fill"
        case .surplus: "arrow.up.right.circle.fill"
        case .balanced: "equal.circle.fill"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Label(statusTitle, systemImage: statusSymbol)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(statusColor)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(statusColor.opacity(0.15), in: .capsule)
                    .contentTransition(.symbolEffect(.replace))
                Spacer()
                if isToday {
                    Text("so far today")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button("Details", systemImage: "list.bullet.rectangle", action: onShowDetails)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.glass)
                    .accessibilityLabel("Energy details")
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(balance.magnitude.wholeNumber)
                    .font(.system(size: 60, weight: .heavy, design: .rounded).monospacedDigit())
                    .foregroundStyle(statusColor.gradient)
                    .contentTransition(.numericText(value: balance.magnitude))
                Text("kcal")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .animation(.snappy, value: balance.magnitude)

            if balance.status == .deficit, targetDeficit > 0 {
                GoalProgressBar(value: balance.net, target: targetDeficit, color: statusColor)
            }

            EnergyBreakdownBar(balance: balance)

            HStack(spacing: 10) {
                StatTile(title: "Eaten", value: balance.consumed.wholeNumber, systemImage: "fork.knife", color: Palette.calories)
                StatTile(
                    title: "BMR",
                    value: balance.basal.wholeNumber,
                    systemImage: "bed.double.fill",
                    color: Palette.basal,
                    footnote: basalFootnote
                )
                StatTile(title: "Active", value: balance.active.wholeNumber, systemImage: "figure.run", color: Palette.active)
            }
        }
        .card(padding: 20)
    }
}

private struct GoalProgressBar: View {
    let value: Double
    let target: Double
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Goal \(target.wholeNumber) kcal deficit")
                Spacer()
                Text("\(Int(min(value / target, 9.99) * 100))%")
                    .monospacedDigit()
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            ProgressView(value: min(value / target, 1))
                .tint(color)
        }
    }
}

/// Burned (BMR + Active) vs eaten, as two proportional capsules.
private struct EnergyBreakdownBar: View {
    let balance: EnergyBalance

    var body: some View {
        let scale = max(balance.totalBurned, balance.consumed, 1)
        VStack(alignment: .leading, spacing: 8) {
            row(label: "Burned", total: balance.totalBurned) {
                GeometryReader { proxy in
                    HStack(spacing: 2) {
                        Capsule().fill(Palette.basal.gradient)
                            .frame(width: proxy.size.width * balance.basal / scale)
                        Capsule().fill(Palette.active.gradient)
                            .frame(width: proxy.size.width * balance.active / scale)
                    }
                }
            }
            row(label: "Eaten", total: balance.consumed) {
                GeometryReader { proxy in
                    Capsule().fill(Palette.calories.gradient)
                        .frame(width: proxy.size.width * balance.consumed / scale)
                }
            }
        }
        .animation(.spring, value: balance)
    }

    private func row<Bar: View>(label: String, total: Double, @ViewBuilder bar: () -> Bar) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 52, alignment: .leading)
            bar()
                .frame(height: 12)
                .background(Color.secondary.opacity(0.12), in: .capsule)
            Text(total.wholeNumber)
                .font(.caption.monospacedDigit())
                .frame(width: 48, alignment: .trailing)
        }
    }
}

// MARK: - Budget

private struct CalorieBudgetCard: View {
    let consumed: Double
    let target: Double

    private var remaining: Double { target - consumed }

    var body: some View {
        HStack(spacing: 20) {
            ZStack {
                ProgressRing(progress: target > 0 ? consumed / target : 0, color: Palette.calories, lineWidth: 12)
                Image(systemName: "flame.fill")
                    .font(.title2)
                    .foregroundStyle(Palette.brandGradient)
            }
            .frame(width: 74, height: 74)

            VStack(alignment: .leading, spacing: 4) {
                Text(remaining >= 0 ? "Remaining" : "Over budget")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(abs(remaining).kcal)
                    .font(.title2.weight(.bold).monospacedDigit())
                    .foregroundStyle(remaining >= 0 ? Color.primary : Palette.surplus)
                    .contentTransition(.numericText())
                Text("\(consumed.wholeNumber) of \(target.wholeNumber) kcal target")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .card()
    }
}

// MARK: - Workouts

private struct WorkoutsCard: View {
    let workouts: [WorkoutSummary]
    let activeEnergy: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Workouts", systemImage: "figure.run", trailing: workouts.isEmpty ? nil : "\(workouts.count)")
            if workouts.isEmpty {
                Text("No workouts in Apple Health. Track gym sessions with Apple Watch (Strength Training) or any app that saves workouts to Health.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(workouts) { workout in
                    WorkoutRow(workout: workout)
                }
            }
        }
        .card()
    }
}

private struct WorkoutRow: View {
    let workout: WorkoutSummary

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: workout.symbol)
                .font(.title3)
                .foregroundStyle(Palette.active)
                .frame(width: 42, height: 42)
                .background(Palette.active.opacity(0.14), in: .rect(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(workout.activityName).font(.subheadline.weight(.semibold))
                Text("\(workout.start.formatted(date: .omitted, time: .shortened)) · \(Duration.seconds(workout.duration).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))) · \(workout.sourceName)")
                    .lineLimit(1)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(workout.calories.kcal)
                .font(.subheadline.weight(.semibold).monospacedDigit())
        }
    }
}
