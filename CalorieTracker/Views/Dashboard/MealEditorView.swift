import SwiftUI

struct MealEditorView: View {
    @State var viewModel: MealEditorViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingDelete = false
    @State private var showingLibrary = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let data = viewModel.photoData, let image = UIImage(data: data) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(height: 180)
                            .frame(maxWidth: .infinity)
                            .clipShape(.rect(cornerRadius: 28, style: .continuous))
                    }
                    MealTotalsHeader(totals: viewModel.totals, itemCount: viewModel.drafts.count)
                    if !viewModel.aiNotes.isEmpty {
                        InlineNotice(message: viewModel.aiNotes, systemImage: "sparkles", tint: .primary)
                    }
                    MealDetailsCard(title: $viewModel.title, mealType: $viewModel.mealType, time: $viewModel.timestamp)
                    FoodItemsEditor(
                        drafts: $viewModel.drafts,
                        onAdd: viewModel.addItem,
                        onRemove: viewModel.removeItems,
                        onAddFromLibrary: { showingLibrary = true }
                    )

                    Button("Delete meal", systemImage: "trash", role: .destructive) { confirmingDelete = true }
                        .buttonStyle(.glass)
                        .tint(Palette.surplus)
                }
                .padding(.horizontal)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
            .screenBackground()
            .navigationTitle("Edit Meal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task { if await viewModel.save() { dismiss() } }
                    }
                    .disabled(!viewModel.canSave)
                }
            }
            .confirmationDialog("Delete this meal?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    Task { if await viewModel.delete() { dismiss() } }
                }
            }
            .sheet(isPresented: $showingLibrary) {
                FoodLibraryView(viewModel: viewModel.makeLibraryViewModel(), onAdd: viewModel.addFromLibrary)
            }
            .errorAlert($viewModel.errorMessage)
        }
    }
}
