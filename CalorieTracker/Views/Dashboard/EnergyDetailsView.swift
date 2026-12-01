import SwiftUI

/// Exact, per-source breakdown of the numbers behind the deficit.
struct EnergyDetailsView: View {
    let viewModel: DashboardViewModel
    @Environment(\.dismiss) private var dismiss

    private var balance: EnergyBalance { viewModel.balance }
    private var health: HealthDaySnapshot { viewModel.health }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    row("Eaten", balance.consumed, color: Palette.calories)
                    row("Resting (BMR)", balance.basal, color: Palette.basal)
                    row("Active", balance.active, color: Palette.active)
                    row("Total burned", balance.totalBurned, bold: true)
                    row(balance.net >= 0 ? "Deficit" : "Surplus", balance.magnitude, color: Palette.status(balance.status), bold: true)
                } header: {
                    Text(viewModel.daySubtitle)
                } footer: {
                    Text("Total burned = resting + active. Deficit = total burned − eaten.")
                }

                energySection(
                    title: "Resting energy (BMR)",
                    reading: health.basal,
                    used: balance.basal,
                    explanation: viewModel.basalExplanation,
                    healthLabel: viewModel.basalSource == .fixed ? "Apple Health resting (not used)" : "Apple Health total"
                )

                if let scale = viewModel.scaleBMR {
                    Section {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(scale.name) BMR")
                                Text("Full-day estimate from your scale").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(scale.kcal.kcal).monospacedDigit()
                        }
                        if abs(scale.kcal - viewModel.fallbackBMR) >= 1 || viewModel.basalSource != .fixed {
                            Button("Use \(scale.kcal.wholeNumber) kcal as my BMR", systemImage: "checkmark.circle") {
                                Task { await viewModel.useAsFixedBMR(scale.kcal) }
                            }
                        } else {
                            Label("This is your current BMR", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(Palette.deficit)
                        }
                    } header: {
                        Text("Smart scale")
                    }
                }

                energySection(
                    title: "Active energy",
                    reading: health.active,
                    used: balance.active,
                    explanation: "Apple Health active energy, including workouts and everyday movement."
                )

                Section {
                    if health.workouts.isEmpty {
                        Text("No workouts").foregroundStyle(.secondary)
                    }
                    ForEach(health.workouts) { workout in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(workout.activityName)
                                Text("\(workout.start.formatted(date: .omitted, time: .shortened)) · \(workout.sourceName)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(workout.calories.kcal).monospacedDigit()
                        }
                    }
                } header: {
                    Text("Workouts")
                } footer: {
                    Text("Workout calories are already part of active energy, so they aren't added again.")
                }
            }
            .navigationTitle("Energy details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func energySection(
        title: String,
        reading: EnergyReading,
        used: Double,
        explanation: String,
        healthLabel: String = "Apple Health total"
    ) -> some View {
        Section {
            row("Used in deficit", used, bold: true)
            row(healthLabel, reading.total)
            ForEach(reading.sources) { source in
                HStack {
                    Image(systemName: "app.badge")
                        .foregroundStyle(.secondary)
                    Text(source.name)
                    Spacer()
                    Text(source.kcal.kcal)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline)
            }
            ForEach(Array(reading.excluded.enumerated()), id: \.offset) { _, snapshot in
                HStack {
                    Image(systemName: "nosign")
                        .foregroundStyle(Palette.surplus)
                    Text("\(snapshot.name) (excluded)")
                    Spacer()
                    Text(snapshot.kcal.kcal)
                        .monospacedDigit()
                        .strikethrough()
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline)
            }
        } header: {
            Text(title)
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text(explanation)
                if !reading.excluded.isEmpty {
                    Text("Excluded readings are full-day estimates saved as a single moment (common for smart scales). Counting them would add a whole day of energy on top of your real data.")
                }
                if reading.hadOverlap {
                    Text("Several apps recorded overlapping data (\(reading.sourceSum.wholeNumber) kcal combined). Apple Health keeps only the highest-priority app for each time period, giving \(reading.total.wholeNumber) kcal. To change which app wins, open Health → Browse → \(title.contains("Active") ? "Active Energy" : "Resting Energy") → Data Sources & Access.")
                }
            }
        }
    }

    private func row(_ title: String, _ value: Double, color: Color? = nil, bold: Bool = false) -> some View {
        HStack {
            if let color {
                Circle().fill(color).frame(width: 8, height: 8)
            }
            Text(title)
            Spacer()
            Text(value.kcal).monospacedDigit()
        }
        .fontWeight(bold ? .semibold : .regular)
    }
}
