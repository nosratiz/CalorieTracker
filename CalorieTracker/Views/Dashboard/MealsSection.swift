import SwiftUI

struct MealsSection: View {
    let meals: [MealEntry]
    let onEdit: (MealEntry) -> Void
    let onDelete: (MealEntry) -> Void
    let onAdd: () -> Void

    @State private var pendingDelete: MealEntry?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(title: "Meals", systemImage: "fork.knife")
                Button(action: onAdd) {
                    Image(systemName: "plus")
                        .font(.subheadline.weight(.bold))
                }
                .buttonStyle(.glass)
                .accessibilityLabel("Log food")
            }

            if meals.isEmpty {
                ContentUnavailableView {
                    Label("Nothing logged yet", systemImage: "takeoutbag.and.cup.and.straw")
                } description: {
                    Text("Snap a photo or describe what you ate.")
                } actions: {
                    Button("Log food", action: onAdd)
                        .buttonStyle(.glassProminent)
                }
            } else {
                ForEach(meals) { meal in
                    MealRow(meal: meal)
                        .contentShape(.rect)
                        .onTapGesture { onEdit(meal) }
                        .contextMenu {
                            Button("Edit", systemImage: "pencil") { onEdit(meal) }
                            Button("Delete", systemImage: "trash", role: .destructive) { pendingDelete = meal }
                        }
                    if meal.id != meals.last?.id {
                        Divider().padding(.leading, 64)
                    }
                }
            }
        }
        .card()
        .confirmationDialog(
            "Delete this meal?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { meal in
            Button("Delete \(meal.title)", role: .destructive) { onDelete(meal) }
        }
    }
}

struct MealRow: View {
    let meal: MealEntry

    var body: some View {
        HStack(spacing: 12) {
            MealThumbnail(photoData: meal.photoData, mealType: meal.mealType)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(meal.mealType.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.brand)
                    Text(meal.timestamp.formatted(date: .omitted, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(meal.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                MacroChips(nutrition: meal.totals)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 0) {
                Text(meal.totals.calories.wholeNumber)
                    .font(.headline.monospacedDigit())
                Text("kcal").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

struct MealThumbnail: View {
    let photoData: Data?
    let mealType: MealType
    var size: CGFloat = 52

    var body: some View {
        Group {
            if let photoData, let image = UIImage(data: photoData) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: mealType.symbol)
                    .font(.title3)
                    .foregroundStyle(Palette.brandGradient)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Palette.brand.opacity(0.12))
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: 14, style: .continuous))
    }
}
