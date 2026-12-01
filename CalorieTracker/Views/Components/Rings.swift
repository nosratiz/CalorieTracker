import SwiftUI

/// Gradient progress ring with rounded caps; shows an overflow lap when progress > 1.
struct ProgressRing: View {
    let progress: Double
    let color: Color
    var lineWidth: CGFloat = 14

    @State private var animatedProgress: Double = 0

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.16), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(animatedProgress, 1))
                .stroke(
                    AngularGradient(
                        colors: [color.opacity(0.75), color],
                        center: .center,
                        startAngle: .degrees(0),
                        endAngle: .degrees(360 * max(min(animatedProgress, 1), 0.01))
                    ),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
            if animatedProgress > 1 {
                Circle()
                    .trim(from: 0, to: min(animatedProgress - 1, 1))
                    .stroke(color.mix(with: .black, by: 0.25), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: .black.opacity(0.3), radius: 2)
            }
        }
        .onAppear { animate(to: progress) }
        .onChange(of: progress) { _, newValue in animate(to: newValue) }
        .accessibilityElement()
        .accessibilityValue("\(Int(progress * 100)) percent")
    }

    private func animate(to value: Double) {
        withAnimation(.spring(response: 0.9, dampingFraction: 0.85)) {
            animatedProgress = value.isFinite ? max(value, 0) : 0
        }
    }
}

struct MacroProgress: Identifiable {
    let id: String
    let title: String
    let value: Double
    let target: Double
    let color: Color

    var progress: Double { target > 0 ? value / target : 0 }
}

/// Three concentric macro rings with a legend, Activity-style.
struct MacroRingsCard: View {
    let totals: NutritionTotals
    let targets: NutritionTotals

    private var macros: [MacroProgress] {
        [
            MacroProgress(id: "protein", title: "Protein", value: totals.proteinG, target: targets.proteinG, color: Palette.protein),
            MacroProgress(id: "carbs", title: "Carbs", value: totals.carbsG, target: targets.carbsG, color: Palette.carbs),
            MacroProgress(id: "fat", title: "Fat", value: totals.fatG, target: targets.fatG, color: Palette.fat),
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader(title: "Macros", systemImage: "chart.pie.fill")
            HStack(spacing: 22) {
                ZStack {
                    ForEach(Array(macros.enumerated()), id: \.element.id) { index, macro in
                        ProgressRing(progress: macro.progress, color: macro.color, lineWidth: 13)
                            .padding(CGFloat(index) * 17)
                    }
                }
                .frame(width: 128, height: 128)

                VStack(alignment: .leading, spacing: 12) {
                    ForEach(macros) { macro in
                        MacroLegendRow(macro: macro)
                    }
                }
            }
        }
        .card()
    }
}

private struct MacroLegendRow: View {
    let macro: MacroProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Circle().fill(macro.color).frame(width: 8, height: 8)
                Text(macro.title).font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(macro.value.wholeNumber)/\(macro.target.wholeNumber)g")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }
            Capsule()
                .fill(macro.color.opacity(0.16))
                .frame(height: 6)
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        Capsule()
                            .fill(macro.color.gradient)
                            .frame(width: proxy.size.width * min(macro.progress, 1))
                    }
                }
        }
    }
}
