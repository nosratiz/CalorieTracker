import SwiftUI

/// Latest smart-scale readings (e.g. Renpho → Apple Health).
struct BodyCompositionCard: View {
    let composition: BodyComposition
    let goalWeightKg: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Body", systemImage: "figure.stand", trailing: sourceLabel)

            if composition.isEmpty {
                Text("No scale data yet. Turn on Apple Health sync in the Renpho app (Me → Settings → Apple Health) to see weight and body fat here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                    GridRow {
                        StatTile(
                            title: "Weight",
                            value: composition.weightKg.map { String(format: "%.1f kg", $0.value) } ?? "—",
                            systemImage: "scalemass.fill",
                            color: Palette.carbs,
                            footnote: goalFootnote
                        )
                        StatTile(
                            title: "Body fat",
                            value: composition.bodyFatPercent.map { String(format: "%.1f%%", $0) } ?? "—",
                            systemImage: "drop.fill",
                            color: Palette.fat,
                            footnote: composition.fatMassKg.map { String(format: "%.1f kg fat", $0) }
                        )
                    }
                    GridRow {
                        StatTile(
                            title: "Lean mass",
                            value: composition.resolvedLeanMassKg.map { String(format: "%.1f kg", $0) } ?? "—",
                            systemImage: "figure.strengthtraining.traditional",
                            color: Palette.protein,
                            footnote: composition.leanMassKg == nil && composition.resolvedLeanMassKg != nil ? "derived" : nil
                        )
                        StatTile(
                            title: "BMI",
                            value: composition.bmi.map { String(format: "%.1f", $0.value) } ?? "—",
                            systemImage: "person.fill",
                            color: Palette.basal
                        )
                    }
                }
            }
        }
        .card()
    }

    private var sourceLabel: String? {
        guard let latest = composition.latest else { return nil }
        let when = Calendar.current.isDateInToday(latest.date)
            ? latest.date.formatted(date: .omitted, time: .shortened)
            : latest.date.formatted(.dateTime.month(.abbreviated).day())
        return "\(latest.sourceName) · \(when)"
    }

    private var goalFootnote: String? {
        guard goalWeightKg > 0, let weight = composition.weightKg?.value else { return nil }
        let remaining = weight - goalWeightKg
        if abs(remaining) < 0.05 { return "at goal 🎯" }
        return String(format: "%.1f kg to goal", abs(remaining))
    }
}
