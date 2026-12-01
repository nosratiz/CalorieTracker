import SwiftUI

/// "My Foods": pick saved foods (with servings) or re-log a previous meal.
struct FoodLibraryView: View {
    @State var viewModel: FoodLibraryViewModel
    let onAdd: ([FoodDraft]) -> Void
    /// When nil, the Meals tab is hidden (e.g. when editing an existing meal).
    var onPickMeal: ((MealEntry) -> Void)?

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if onPickMeal != nil {
                    Picker("Show", selection: $viewModel.tab) {
                        ForEach(FoodLibraryViewModel.Tab.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                switch viewModel.tab {
                case .foods: foodsContent
                case .meals: mealsContent
                }
            }
            .searchable(text: $viewModel.searchText, prompt: viewModel.tab == .foods ? "Search foods" : "Search meals")
            .navigationTitle("My Foods")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) { addBar }
            .onAppear { viewModel.load() }
            .errorAlert($viewModel.errorMessage)
            .animation(.smooth, value: viewModel.selectionCount)
        }
    }

    // MARK: Foods

    @ViewBuilder
    private var foodsContent: some View {
        if viewModel.filteredFoods.isEmpty {
            ContentUnavailableView(
                viewModel.searchText.isEmpty ? "No saved foods yet" : "No matches",
                systemImage: "fork.knife",
                description: Text(viewModel.searchText.isEmpty
                    ? "Every food you log is saved here automatically. Star your favorites to keep them on top."
                    : "Try a different name.")
            )
            .listRowBackground(Color.clear)
        }
        if !viewModel.favorites.isEmpty {
            Section("Favorites") {
                ForEach(viewModel.favorites) { foodRow($0) }
            }
        }
        if !viewModel.others.isEmpty {
            Section(viewModel.favorites.isEmpty ? "All foods" : "Others") {
                ForEach(viewModel.others) { foodRow($0) }
            }
        }
    }

    private func foodRow(_ food: SavedFood) -> some View {
        SavedFoodRow(
            food: food,
            isSelected: viewModel.isSelected(food),
            servings: Binding(
                get: { viewModel.servings(for: food) },
                set: { viewModel.setServings($0, for: food) }
            ),
            onToggle: { viewModel.toggle(food) },
            onFavorite: { viewModel.toggleFavorite(food) }
        )
        .swipeActions(edge: .trailing) {
            Button("Delete", systemImage: "trash", role: .destructive) { viewModel.delete(food) }
        }
        .swipeActions(edge: .leading) {
            Button(food.isFavorite ? "Unstar" : "Star", systemImage: food.isFavorite ? "star.slash" : "star.fill") {
                viewModel.toggleFavorite(food)
            }
            .tint(Palette.fat)
        }
    }

    // MARK: Meals

    @ViewBuilder
    private var mealsContent: some View {
        if viewModel.filteredMeals.isEmpty {
            ContentUnavailableView("No meals yet", systemImage: "takeoutbag.and.cup.and.straw",
                                   description: Text("Meals you log appear here so you can log them again in one tap."))
                .listRowBackground(Color.clear)
        }
        Section {
            ForEach(viewModel.filteredMeals) { meal in
                Button {
                    onPickMeal?(meal)
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        MealThumbnail(photoData: meal.photoData, mealType: meal.mealType, size: 44)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(meal.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text("\(meal.items.count) items · last \(meal.timestamp.formatted(.relative(presentation: .named)))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(meal.totals.calories.kcal).font(.subheadline.monospacedDigit())
                        Image(systemName: "arrow.uturn.forward.circle.fill")
                            .foregroundStyle(Palette.brand)
                    }
                }
                .tint(.primary)
            }
        } footer: {
            if !viewModel.filteredMeals.isEmpty {
                Text("Tap a meal to log it again now. You can adjust items before saving.")
            }
        }
    }

    // MARK: Add bar

    @ViewBuilder
    private var addBar: some View {
        if viewModel.tab == .foods && viewModel.selectionCount > 0 {
            Button {
                onAdd(viewModel.selectedDrafts())
                dismiss()
            } label: {
                HStack {
                    Label("Add \(viewModel.selectionCount) item\(viewModel.selectionCount == 1 ? "" : "s")", systemImage: "plus.circle.fill")
                    Spacer()
                    Text(viewModel.selectionTotals.calories.kcal).monospacedDigit()
                }
                .font(.headline)
                .padding(.vertical, 6)
                .padding(.horizontal, 8)
            }
            .buttonStyle(.glassProminent)
            .tint(Palette.brand)
            .padding(.horizontal)
            .padding(.bottom, 8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

private struct SavedFoodRow: View {
    let food: SavedFood
    let isSelected: Bool
    @Binding var servings: Double
    let onToggle: () -> Void
    let onFavorite: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Button(action: onFavorite) {
                    Image(systemName: food.isFavorite ? "star.fill" : "star")
                        .foregroundStyle(food.isFavorite ? Palette.fat : .secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(food.isFavorite ? "Remove from favorites" : "Add to favorites")

                VStack(alignment: .leading, spacing: 4) {
                    Text(food.name).font(.subheadline.weight(.semibold))
                    HStack(spacing: 6) {
                        if !food.portion.isEmpty {
                            Text(food.portion).font(.caption).foregroundStyle(.secondary)
                        }
                        MacroChips(nutrition: food.nutrition)
                    }
                }
                Spacer()
                Text(food.calories.wholeNumber)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Palette.brand : .secondary)
                    .contentTransition(.symbolEffect(.replace))
            }
            .contentShape(.rect)
            .onTapGesture(perform: onToggle)

            if isSelected {
                Stepper(value: $servings, in: 0.25...20, step: 0.25) {
                    HStack {
                        Text("Servings")
                        Text(servings.formatted(.number.precision(.fractionLength(0...2))))
                            .monospacedDigit()
                            .fontWeight(.semibold)
                        Spacer()
                        Text((food.calories * servings).kcal)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .font(.subheadline)
                }
                .padding(.leading, 30)
            }
        }
        .sensoryFeedback(.selection, trigger: isSelected)
    }
}
