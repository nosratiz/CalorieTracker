import SwiftUI

enum Palette {
    static let calories = Color(red: 1.00, green: 0.48, blue: 0.20)
    static let protein = Color(red: 0.98, green: 0.33, blue: 0.47)
    static let carbs = Color(red: 0.22, green: 0.70, blue: 1.00)
    static let fat = Color(red: 1.00, green: 0.78, blue: 0.20)
    static let basal = Color(red: 0.49, green: 0.42, blue: 1.00)
    static let active = Color(red: 0.20, green: 0.85, blue: 0.55)
    static let deficit = Color(red: 0.16, green: 0.82, blue: 0.62)
    static let surplus = Color(red: 1.00, green: 0.36, blue: 0.36)
    static let brand = Color(red: 0.98, green: 0.45, blue: 0.24)

    static func status(_ status: EnergyBalance.Status) -> Color {
        switch status {
        case .deficit: deficit
        case .surplus: surplus
        case .balanced: carbs
        }
    }

    static func confidence(_ confidence: Confidence) -> Color {
        switch confidence {
        case .high: deficit
        case .medium: fat
        case .low: surplus
        }
    }

    static let brandGradient = LinearGradient(
        colors: [Color(red: 1.0, green: 0.55, blue: 0.25), Color(red: 0.96, green: 0.27, blue: 0.47)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

/// Soft animated mesh background shared by every screen.
struct AppBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        MeshGradient(
            width: 3,
            height: 3,
            points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, 0.5], [0.6, 0.45], [1, 0.5],
                [0, 1], [0.5, 1], [1, 1],
            ],
            colors: dark ? [
                .black, Color(red: 0.12, green: 0.05, blue: 0.10), .black,
                Color(red: 0.05, green: 0.06, blue: 0.14), .black, Color(red: 0.14, green: 0.06, blue: 0.03),
                .black, Color(red: 0.03, green: 0.10, blue: 0.09), .black,
            ] : [
                Color(red: 1.0, green: 0.96, blue: 0.93), Color(red: 1.0, green: 0.93, blue: 0.95), Color(red: 0.96, green: 0.96, blue: 1.0),
                Color(red: 0.95, green: 0.97, blue: 1.0), Color(red: 0.98, green: 0.98, blue: 0.99), Color(red: 1.0, green: 0.95, blue: 0.90),
                Color(red: 0.94, green: 0.99, blue: 0.97), Color(red: 0.97, green: 0.97, blue: 1.0), Color(red: 1.0, green: 0.97, blue: 0.95),
            ]
        )
        .ignoresSafeArea()
    }
}

struct CardModifier: ViewModifier {
    var padding: CGFloat = 18

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: .rect(cornerRadius: 28, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(.white.opacity(0.12), lineWidth: 0.5)
            }
            .shadow(color: .black.opacity(0.06), radius: 16, y: 8)
    }
}

extension View {
    func card(padding: CGFloat = 18) -> some View {
        modifier(CardModifier(padding: padding))
    }

    func screenBackground() -> some View {
        scrollContentBackground(.hidden)
            .background { AppBackground() }
    }
}

struct SectionHeader: View {
    let title: String
    var systemImage: String?
    var trailing: String?

    var body: some View {
        HStack(spacing: 8) {
            if let systemImage {
                Image(systemName: systemImage)
                    .foregroundStyle(.secondary)
            }
            Text(title)
                .font(.headline)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }
}

extension Double {
    var kcal: String { "\(Int(self.rounded()).formatted()) kcal" }
    var wholeNumber: String { Int(self.rounded()).formatted() }
    var grams: String { "\(Int(self.rounded()))g" }
}
