import SwiftUI

struct StatTile: View {
    let title: String
    let value: String
    let systemImage: String
    let color: Color
    var footnote: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: systemImage)
                .font(.caption.weight(.semibold))
                .foregroundStyle(color)
            Text(value)
                .font(.title3.weight(.bold).monospacedDigit())
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let footnote {
                Text(footnote)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(color.opacity(0.10), in: .rect(cornerRadius: 18, style: .continuous))
    }
}

struct ConfidenceBadge: View {
    let confidence: Confidence

    var body: some View {
        Text(confidence.title)
            .font(.caption2.weight(.bold))
            .textCase(.uppercase)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(Palette.confidence(confidence))
            .background(Palette.confidence(confidence).opacity(0.15), in: .capsule)
    }
}

struct MacroChips: View {
    let nutrition: NutritionTotals

    var body: some View {
        HStack(spacing: 6) {
            chip("P", nutrition.proteinG, Palette.protein)
            chip("C", nutrition.carbsG, Palette.carbs)
            chip("F", nutrition.fatG, Palette.fat)
        }
    }

    private func chip(_ label: String, _ value: Double, _ color: Color) -> some View {
        HStack(spacing: 3) {
            Text(label).fontWeight(.bold).foregroundStyle(color)
            Text(value.grams).foregroundStyle(.secondary)
        }
        .font(.caption2.monospacedDigit())
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(color.opacity(0.10), in: .capsule)
    }
}

/// Call-to-action card used for setup steps (API key, Health access).
struct SetupCard: View {
    let title: String
    let message: String
    let systemImage: String
    let buttonTitle: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(.white)
                .frame(width: 46, height: 46)
                .background(tint.gradient, in: .rect(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.headline)
                Text(message).font(.subheadline).foregroundStyle(.secondary)
                Button(buttonTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .tint(tint)
                    .controlSize(.small)
                    .padding(.top, 4)
            }
        }
        .card()
    }
}

struct InlineNotice: View {
    let message: String
    var systemImage = "info.circle.fill"
    var tint: Color = .secondary

    var body: some View {
        Label(message, systemImage: systemImage)
            .font(.footnote)
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(.thinMaterial, in: .rect(cornerRadius: 14, style: .continuous))
    }
}

extension View {
    /// Presents an alert bound to an optional error message.
    func errorAlert(_ message: Binding<String?>, title: String = "Something went wrong") -> some View {
        alert(
            title,
            isPresented: Binding(
                get: { message.wrappedValue != nil },
                set: { if !$0 { message.wrappedValue = nil } }
            ),
            actions: { Button("OK", role: .cancel) {} },
            message: { Text(message.wrappedValue ?? "") }
        )
    }
}
