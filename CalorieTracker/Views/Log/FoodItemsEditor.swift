import SwiftUI

/// Editable list of food items, shared by the AI review screen and the meal editor.
struct FoodItemsEditor: View {
    @Binding var drafts: [FoodDraft]
    let onAdd: () -> Void
    let onRemove: (IndexSet) -> Void
    var onAddFromLibrary: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(title: "Items", systemImage: "list.bullet.rectangle.fill")
                addControl
                    .buttonStyle(.glass)
            }
            ForEach($drafts) { $draft in
                FoodDraftCard(draft: $draft) {
                    guard let index = drafts.firstIndex(where: { $0.id == draft.id }) else { return }
                    withAnimation(.smooth) { onRemove(IndexSet(integer: index)) }
                }
                .transition(.asymmetric(insertion: .scale(scale: 0.95).combined(with: .opacity), removal: .opacity))
            }
        }
        .animation(.smooth, value: drafts.count)
    }

    private var addLabel: some View {
        Label("Add", systemImage: "plus")
            .font(.subheadline.weight(.semibold))
    }

    @ViewBuilder
    private var addControl: some View {
        if let onAddFromLibrary {
            Menu {
                Button("From My Foods", systemImage: "star.fill", action: onAddFromLibrary)
                Button("New item", systemImage: "square.and.pencil", action: onAdd)
            } label: {
                addLabel
            }
        } else {
            Button(action: onAdd) { addLabel }
        }
    }
}

private struct FoodDraftCard: View {
    @Binding var draft: FoodDraft
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    TextField("Food name", text: $draft.name)
                        .font(.headline)
                    TextField("Portion (e.g. 150 g / 1 cup)", text: $draft.portion)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                ConfidenceBadge(confidence: draft.confidence)
                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .tint(Palette.surplus)
                .accessibilityLabel("Remove \(draft.name)")
            }

            HStack(spacing: 8) {
                NumberField(title: "kcal", value: $draft.calories, color: Palette.calories)
                NumberField(title: "Protein", value: $draft.proteinG, color: Palette.protein)
                NumberField(title: "Carbs", value: $draft.carbsG, color: Palette.carbs)
                NumberField(title: "Fat", value: $draft.fatG, color: Palette.fat)
            }
        }
        .card(padding: 16)
    }
}

private struct NumberField: View {
    let title: String
    @Binding var value: Double
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2.weight(.bold))
                .foregroundStyle(color)
            TextField(title, value: $value, format: .number.precision(.fractionLength(0...1)))
                .keyboardType(.decimalPad)
                .font(.subheadline.weight(.semibold).monospacedDigit())
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.10), in: .rect(cornerRadius: 12, style: .continuous))
    }
}
