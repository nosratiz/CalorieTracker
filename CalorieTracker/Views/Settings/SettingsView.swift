import SwiftUI

struct SettingsView: View {
    @Bindable var viewModel: SettingsViewModel

    var body: some View {
        NavigationStack {
            Form {
                APIKeySection(viewModel: viewModel)
                if let settings = viewModel.settings {
                    ModelSection(settings: settings, choices: viewModel.modelChoices, onChange: viewModel.persist)
                }
                if let goals = viewModel.goals {
                    GoalsSection(goals: goals, onChange: viewModel.persist)
                }
                if let settings = viewModel.settings {
                    HealthSection(settings: settings, viewModel: viewModel)
                    PhotoSection(settings: settings, onChange: viewModel.persist)
                }
                Section {
                    LabeledContent("API version", value: ClaudeAPIClient.apiVersion)
                } footer: {
                    Text("Meal photos are resized and compressed before upload. Your API key is stored in the iOS Keychain on this device only.")
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .screenBackground()
            .navigationTitle("Settings")
            .onAppear { viewModel.load() }
            .errorAlert($viewModel.errorMessage)
        }
    }
}

private struct APIKeySection: View {
    @Bindable var viewModel: SettingsViewModel

    var body: some View {
        Section {
            HStack {
                Label("Status", systemImage: "key.fill")
                Spacer()
                statusView
            }
            SecureField(viewModel.keyStatus == .none ? "sk-ant-…" : "Replace key", text: $viewModel.apiKeyInput)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textContentType(.password)
            Button("Save key", systemImage: "checkmark.shield.fill") {
                Task { await viewModel.saveAPIKey() }
            }
            .disabled(viewModel.apiKeyInput.trimmingCharacters(in: .whitespaces).isEmpty)

            if viewModel.keyStatus != .none {
                Button("Verify key", systemImage: "checkmark.seal") {
                    Task { await viewModel.verifyAPIKey() }
                }
                Button("Remove key", systemImage: "trash", role: .destructive) {
                    viewModel.deleteAPIKey()
                }
            }
        } header: {
            Text("Claude API")
        } footer: {
            Text("Get a key at console.anthropic.com. Verification uses the free Models endpoint.")
        }
    }

    @ViewBuilder
    private var statusView: some View {
        switch viewModel.keyStatus {
        case .none:
            Text("Not set").foregroundStyle(.secondary)
        case .stored:
            Text("Saved").foregroundStyle(.secondary)
        case .verifying:
            ProgressView()
        case .verified(let count):
            Label("Verified · \(count) models", systemImage: "checkmark.circle.fill")
                .foregroundStyle(Palette.deficit)
                .font(.subheadline)
        case .failed(let message):
            Text(message)
                .font(.caption)
                .foregroundStyle(Palette.surplus)
                .multilineTextAlignment(.trailing)
        }
    }
}

private struct ModelSection: View {
    @Bindable var settings: AppSettings
    let choices: [String]
    let onChange: () -> Void

    var body: some View {
        Section {
            ModelPicker(title: "Food recognition", selection: $settings.foodModel, choices: choices)
            ModelPicker(title: "Coaching", selection: $settings.coachModel, choices: choices)
            Picker("Effort", selection: $settings.effortRaw) {
                ForEach(AIEffort.allCases) { Text($0.title).tag($0.rawValue) }
            }
        } header: {
            Text("AI Models")
        } footer: {
            Text("Higher effort is more thorough but slower and uses more tokens.")
        }
        .onChange(of: settings.foodModel) { onChange() }
        .onChange(of: settings.coachModel) { onChange() }
        .onChange(of: settings.effortRaw) { onChange() }
    }
}

private struct ModelPicker: View {
    let title: String
    @Binding var selection: String
    let choices: [String]

    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(allChoices, id: \.self) { Text($0).tag($0) }
        }
        .pickerStyle(.navigationLink)
    }

    private var allChoices: [String] {
        choices.contains(selection) ? choices : [selection] + choices
    }
}

private struct GoalsSection: View {
    @Bindable var goals: UserGoals
    let onChange: () -> Void

    var body: some View {
        Section("Daily Goals") {
            GoalField(title: "Calories", unit: "kcal", value: $goals.dailyCalorieTarget, color: Palette.calories)
            GoalField(title: "Protein", unit: "g", value: $goals.proteinTargetG, color: Palette.protein)
            GoalField(title: "Carbs", unit: "g", value: $goals.carbsTargetG, color: Palette.carbs)
            GoalField(title: "Fat", unit: "g", value: $goals.fatTargetG, color: Palette.fat)
            GoalField(title: "Target deficit", unit: "kcal", value: $goals.targetDailyDeficit, color: Palette.deficit)
            GoalField(title: "Goal weight", unit: "kg", value: $goals.goalWeightKg, color: Palette.basal)
        }
        .onChange(of: goals.dailyCalorieTarget) { onChange() }
        .onChange(of: goals.proteinTargetG) { onChange() }
        .onChange(of: goals.carbsTargetG) { onChange() }
        .onChange(of: goals.fatTargetG) { onChange() }
        .onChange(of: goals.targetDailyDeficit) { onChange() }
        .onChange(of: goals.goalWeightKg) { onChange() }
    }
}

private struct GoalField: View {
    let title: String
    let unit: String
    @Binding var value: Double
    let color: Color

    var body: some View {
        HStack {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title)
            Spacer()
            TextField(title, value: $value, format: .number.precision(.fractionLength(0...1)))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 90)
                .monospacedDigit()
            Text(unit).foregroundStyle(.secondary).frame(width: 36, alignment: .leading)
        }
    }
}

private struct HealthSection: View {
    @Bindable var settings: AppSettings
    let viewModel: SettingsViewModel

    var body: some View {
        Section {
            if viewModel.healthAvailable {
                Button("Grant Apple Health access", systemImage: "heart.fill") {
                    Task { await viewModel.requestHealthAccess() }
                }
                Toggle("Write meals to Apple Health", isOn: Binding(
                    get: { settings.writeToHealth },
                    set: { newValue in Task { await viewModel.setWriteToHealth(newValue) } }
                ))
            } else {
                Text("Apple Health isn't available on this device.").foregroundStyle(.secondary)
            }
            Picker("Calories burned", selection: $settings.basalSourceRaw) {
                ForEach(BasalSource.allCases) { Text($0.title).tag($0.rawValue) }
            }
            GoalField(
                title: settings.basalSource == .fixed ? "My BMR" : "Fallback BMR",
                unit: "kcal",
                value: $settings.fallbackBMR,
                color: Palette.basal
            )
            Toggle("Count full-day BMR today", isOn: $settings.projectBasalForToday)
        } header: {
            Text("Apple Health")
        } footer: {
            Text(footer)
        }
        .onChange(of: settings.fallbackBMR) { viewModel.persist() }
        .onChange(of: settings.projectBasalForToday) { viewModel.persist() }
        .onChange(of: settings.basalSourceRaw) { viewModel.persist() }
    }

    private var footer: String {
        let mode = settings.basalSource == .fixed
            ? "Burned = My BMR + Apple Health active energy. Apple Health resting energy is ignored. Tip: Today → Energy details can copy your Renpho BMR here."
            : "Burned = Apple Health resting + active energy. Full-day estimates from scale apps are excluded automatically. Fallback BMR is used when Health has no resting data."
        return mode + " With “Count full-day BMR today” off, today's BMR grows through the day. Writing saves energy, protein, carbs and fat for each meal."
    }
}

private struct PhotoSection: View {
    @Bindable var settings: AppSettings
    let onChange: () -> Void

    var body: some View {
        Section {
            Picker("Max image size", selection: $settings.imageMaxDimension) {
                Text("768 px").tag(768)
                Text("1024 px").tag(1024)
                Text("1568 px").tag(1568)
            }
            VStack(alignment: .leading) {
                HStack {
                    Text("JPEG quality")
                    Spacer()
                    Text("\(Int(settings.imageJPEGQuality * 100))%").monospacedDigit().foregroundStyle(.secondary)
                }
                Slider(value: $settings.imageJPEGQuality, in: 0.4...0.9, step: 0.05)
            }
        } header: {
            Text("Photo Upload")
        } footer: {
            Text("Smaller images use fewer tokens. 1024 px is plenty for food recognition.")
        }
        .onChange(of: settings.imageMaxDimension) { onChange() }
        .onChange(of: settings.imageJPEGQuality) { onChange() }
    }
}
