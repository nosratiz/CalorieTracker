import PhotosUI
import SwiftUI

struct LogView: View {
    @Bindable var viewModel: LogViewModel
    let onSaved: () -> Void

    var body: some View {
        NavigationStack {
            Group {
                switch viewModel.phase {
                case .compose, .analyzing:
                    ComposeView(viewModel: viewModel)
                case .review:
                    ReviewView(viewModel: viewModel, onSaved: onSaved)
                }
            }
            .screenBackground()
            .animation(.smooth, value: viewModel.phase)
            .errorAlert($viewModel.errorMessage)
        }
    }
}

// MARK: - Compose

private struct ComposeView: View {
    @Bindable var viewModel: LogViewModel

    @State private var pickerItem: PhotosPickerItem?
    @State private var showingCamera = false
    @State private var showingLibrary = false
    @FocusState private var noteFocused: Bool

    private let quickNotes = ["Half portion", "Cooked with olive oil", "Large portion", "No sauce", "Shared with 1 person"]
    private var isAnalyzing: Bool { viewModel.phase == .analyzing }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                PhotoDropZone(
                    image: viewModel.photo,
                    isAnalyzing: isAnalyzing,
                    pickerItem: $pickerItem,
                    onCamera: { showingCamera = true },
                    onRemove: { viewModel.setPhoto(nil) }
                )

                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: "Describe it", systemImage: "text.bubble.fill")
                    TextField(
                        "e.g. 200g grilled chicken breast, 150g cooked basmati rice, 1 tbsp olive oil",
                        text: $viewModel.noteText,
                        axis: .vertical
                    )
                    .lineLimit(3...8)
                    .focused($noteFocused)
                    .padding(14)
                    .background(Color.secondary.opacity(0.08), in: .rect(cornerRadius: 16, style: .continuous))

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(quickNotes, id: \.self) { note in
                                Button(note) { appendNote(note) }
                                    .buttonStyle(.glass)
                                    .controlSize(.small)
                            }
                        }
                    }
                }
                .card()
                .disabled(isAnalyzing)

                MyFoodsCard(
                    foods: viewModel.quickFoods,
                    onPick: viewModel.addQuickFood,
                    onBrowse: { showingLibrary = true }
                )
                .disabled(isAnalyzing)

                if !viewModel.hasAPIKey {
                    InlineNotice(
                        message: "Add your Anthropic API key in Settings to analyze food with Claude.",
                        systemImage: "key.fill",
                        tint: Palette.brand
                    )
                }

                analyzeButton

                Button("Enter manually instead") { viewModel.startManualEntry() }
                    .font(.subheadline)
                    .disabled(isAnalyzing)
            }
            .padding(.horizontal)
            .padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Log Food")
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { noteFocused = false }
            }
        }
        .onChange(of: pickerItem) { _, item in
            Task { await loadPickedPhoto(item) }
        }
        .fullScreenCover(isPresented: $showingCamera) {
            CameraPicker { image in viewModel.setPhoto(image) }
                .ignoresSafeArea()
        }
        .sheet(isPresented: $showingLibrary) {
            FoodLibraryView(
                viewModel: viewModel.makeLibraryViewModel(),
                onAdd: viewModel.addFromLibrary,
                onPickMeal: viewModel.logAgain
            )
        }
        .onAppear { viewModel.loadQuickFoods() }
    }

    @ViewBuilder
    private var analyzeButton: some View {
        if isAnalyzing {
            HStack(spacing: 12) {
                ProgressView()
                Text("Claude is analyzing your meal…")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button("Cancel", role: .cancel) { viewModel.cancelAnalysis() }
                    .buttonStyle(.glass)
            }
            .card()
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
        } else {
            Button {
                noteFocused = false
                viewModel.analyze()
            } label: {
                Label("Analyze with Claude", systemImage: "sparkles")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            .tint(Palette.brand)
            .controlSize(.large)
            .disabled(!viewModel.canAnalyze)
            .sensoryFeedback(.impact(weight: .medium), trigger: viewModel.phase)
        }
    }

    private func appendNote(_ note: String) {
        let trimmed = viewModel.noteText.trimmingCharacters(in: .whitespacesAndNewlines)
        viewModel.noteText = trimmed.isEmpty ? note : "\(trimmed), \(note.lowercased())"
    }

    private func loadPickedPhoto(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                viewModel.errorMessage = "That photo couldn't be loaded."
                return
            }
            viewModel.loadPhoto(from: data)
        } catch {
            viewModel.errorMessage = error.localizedDescription
        }
        pickerItem = nil
    }
}

/// Quick picks from the food library on the compose screen.
private struct MyFoodsCard: View {
    let foods: [SavedFood]
    let onPick: (SavedFood) -> Void
    let onBrowse: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(title: "My Foods", systemImage: "star.fill")
                Button("Browse", systemImage: "books.vertical.fill", action: onBrowse)
                    .buttonStyle(.glass)
                    .controlSize(.small)
            }
            if foods.isEmpty {
                Text("Foods you log are saved here so you can add them again in one tap.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(foods) { food in
                            Button { onPick(food) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 4) {
                                        if food.isFavorite {
                                            Image(systemName: "star.fill").font(.caption2).foregroundStyle(Palette.fat)
                                        }
                                        Text(food.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                    }
                                    Text("\(food.calories.wholeNumber) kcal\(food.portion.isEmpty ? "" : " · \(food.portion)")")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: 170, alignment: .leading)
                            }
                            .buttonStyle(.glass)
                        }
                    }
                }
            }
        }
        .card()
    }
}

private struct PhotoDropZone: View {
    let image: UIImage?
    let isAnalyzing: Bool
    @Binding var pickerItem: PhotosPickerItem?
    let onCamera: () -> Void
    let onRemove: () -> Void

    private var cameraAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(height: 280)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .overlay {
                        if isAnalyzing { ScanningOverlay() }
                    }
                    .overlay(alignment: .topTrailing) {
                        if !isAnalyzing {
                            Button(action: onRemove) {
                                Image(systemName: "xmark")
                                    .font(.subheadline.weight(.bold))
                            }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.circle)
                            .padding(12)
                            .accessibilityLabel("Remove photo")
                        }
                    }
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "camera.macro")
                        .font(.system(size: 44, weight: .semibold))
                        .foregroundStyle(Palette.brandGradient)
                        .symbolEffect(.bounce, options: .nonRepeating)
                    Text("Snap your meal")
                        .font(.title3.weight(.bold))
                    Text("Add a photo, a description, or both.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        if cameraAvailable {
                            Button(action: onCamera) {
                                Label("Camera", systemImage: "camera.fill")
                            }
                            .buttonStyle(.glassProminent)
                            .tint(Palette.brand)
                        }
                        PhotosPicker(selection: $pickerItem, matching: .images) {
                            Label("Library", systemImage: "photo.on.rectangle")
                        }
                        .buttonStyle(.glass)
                    }
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 280)
            }
        }
        .background(.regularMaterial)
        .clipShape(.rect(cornerRadius: 28, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(
                    image == nil ? AnyShapeStyle(Palette.brand.opacity(0.35)) : AnyShapeStyle(.white.opacity(0.12)),
                    style: StrokeStyle(lineWidth: image == nil ? 1.5 : 0.5, dash: image == nil ? [8, 6] : [])
                )
        }
    }
}

/// Animated scan line shown over the photo while Claude works.
private struct ScanningOverlay: View {
    @State private var offset: CGFloat = -1

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black.opacity(0.25)
                LinearGradient(
                    colors: [.clear, Palette.brand.opacity(0.7), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 90)
                .offset(y: offset * proxy.size.height / 2)
                .blendMode(.plusLighter)
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) {
                offset = 1
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Review

private struct ReviewView: View {
    @Bindable var viewModel: LogViewModel
    let onSaved: () -> Void

    @State private var savedTrigger = 0
    @State private var showingLibrary = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                MealTotalsHeader(totals: viewModel.totals, itemCount: viewModel.drafts.count)

                if !viewModel.aiNotes.isEmpty {
                    InlineNotice(message: viewModel.aiNotes, systemImage: "sparkles", tint: .primary)
                }

                MealDetailsCard(title: $viewModel.title, mealType: $viewModel.mealType, time: $viewModel.mealTime)

                FoodItemsEditor(
                    drafts: $viewModel.drafts,
                    onAdd: viewModel.addItem,
                    onRemove: viewModel.removeItems,
                    onAddFromLibrary: { showingLibrary = true }
                )

                Button {
                    Task {
                        if await viewModel.save() {
                            savedTrigger += 1
                            onSaved()
                        }
                    }
                } label: {
                    Group {
                        if viewModel.isSaving {
                            ProgressView()
                        } else {
                            Label("Save meal", systemImage: "checkmark.circle.fill")
                        }
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)
                .tint(Palette.deficit)
                .controlSize(.large)
                .disabled(!viewModel.canSave)
            }
            .padding(.horizontal)
            .padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Review")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Back", systemImage: "chevron.left") { viewModel.backToCompose() }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Discard", role: .destructive) { viewModel.reset() }
            }
        }
        .sensoryFeedback(.success, trigger: savedTrigger)
        .sheet(isPresented: $showingLibrary) {
            FoodLibraryView(viewModel: viewModel.makeLibraryViewModel(), onAdd: viewModel.addFromLibrary)
        }
    }
}

struct MealTotalsHeader: View {
    let totals: NutritionTotals
    let itemCount: Int

    var body: some View {
        VStack(spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(totals.calories.wholeNumber)
                    .font(.system(size: 48, weight: .heavy, design: .rounded).monospacedDigit())
                    .foregroundStyle(Palette.brandGradient)
                    .contentTransition(.numericText(value: totals.calories))
                Text("kcal").font(.title3.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Text("\(itemCount) item\(itemCount == 1 ? "" : "s")")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                StatTile(title: "Protein", value: totals.proteinG.grams, systemImage: "p.circle.fill", color: Palette.protein)
                StatTile(title: "Carbs", value: totals.carbsG.grams, systemImage: "c.circle.fill", color: Palette.carbs)
                StatTile(title: "Fat", value: totals.fatG.grams, systemImage: "f.circle.fill", color: Palette.fat)
            }
        }
        .card(padding: 20)
        .animation(.snappy, value: totals)
    }
}

struct MealDetailsCard: View {
    @Binding var title: String
    @Binding var mealType: MealType
    @Binding var time: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            TextField("Meal name", text: $title)
                .font(.headline)
                .padding(12)
                .background(Color.secondary.opacity(0.08), in: .rect(cornerRadius: 14, style: .continuous))
            Picker("Meal", selection: $mealType) {
                ForEach(MealType.allCases) { type in
                    Label(type.title, systemImage: type.symbol).tag(type)
                }
            }
            .pickerStyle(.segmented)
            DatePicker("Time", selection: $time, in: ...Date.now)
                .font(.subheadline)
        }
        .card()
    }
}
