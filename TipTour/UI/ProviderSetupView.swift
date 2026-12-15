import SwiftUI

struct ProviderSetupView: View {
    @ObservedObject var companionManager: CompanionManager
    var showSpeechModels = true

    var body: some View {
        let provider = companionManager.voiceProvider
        VStack(alignment: .leading, spacing: 16) {
            Picker("Voice provider", selection: Binding(
                get: { companionManager.voiceProvider },
                set: companionManager.selectVoiceProvider
            )) {
                ForEach(VoiceProvider.allCases) { choice in Text(choice.title).tag(choice) }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(showSpeechModels ? .large : .regular)
            .pointerCursor()
            if provider == .chatGPT {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("ChatGPT plan").fontWeight(.semibold)
                        Spacer()
                        Button("Check sign-in", action: companionManager.refreshProviderKeyStatus)
                            .buttonStyle(.link).pointerCursor()
                    }
                    Text(companionManager.codexStatus)
                        .foregroundStyle(companionManager.hasVoiceKey ? DS.Colors.success : DS.Colors.textSecondary)
                        .textSelection(.enabled)
                    Text("Codex uses your ChatGPT plan to choose a control from the transcript and screen labels with positions. Audio and images stay on your Mac.")
                        .foregroundStyle(DS.Colors.textSecondary)
                    Link("Set up Codex ↗", destination: URL(string: "https://developers.openai.com/codex/cli/")!)
                        .pointerCursor()
                }
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
                .padding(15)
                .background(DS.Colors.surface1, in: RoundedRectangle(cornerRadius: 10))
            } else if provider == .jev {
                let route = companionManager.jevRoute
                Picker("JEV via", selection: Binding(get: { companionManager.jevRoute }, set: companionManager.selectJevRoute)) {
                    ForEach(JevRoute.allCases, id: \.self) { choice in Text(choice.title).tag(choice) }
                }
                .pointerCursor()
                ProviderKeyCard(title: "\(route.title) API key",
                                detail: "\(route.modelID) chooses a control from the transcript and screen labels and positions found by YOLO and OCR. Audio and images stay on your Mac.",
                                keyName: route.keyName, keyPageURL: route.keyPageURL,
                                onKeyChanged: companionManager.refreshProviderKeyStatus)
                    .id(route)
            } else {
                ProviderKeyCard(title: "\(provider.title) API key",
                                detail: "\(provider.modelTitle) receives your speech or transcript and any enabled screen context. Your key stays in Keychain.",
                                keyName: provider.keyName, keyPageURL: provider.keyPageURL,
                                onKeyChanged: companionManager.refreshProviderKeyStatus)
                    .id(provider)
            }
            if showSpeechModels {
                SpeechModelPicker(companionManager: companionManager)
            }
        }
        .disabled(companionManager.voiceState != .idle)
        if companionManager.voiceState != .idle {
            Button("Stop voice to change settings", action: companionManager.stopVoiceSession)
                .buttonStyle(.link)
                .pointerCursor()
        }
    }
}

private struct SpeechModelPicker: View {
    @ObservedObject var companionManager: CompanionManager
    @ObservedObject private var store = SpeechModelStore.shared
    @State private var confirmRemoval = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Speech input").font(.system(size: 13, weight: .semibold))
                Spacer()
                Picker("Speech input", selection: Binding(
                    get: { companionManager.speechModel?.id ?? "" },
                    set: { identifier in
                        store.clearError()
                        companionManager.selectSpeechModel(LocalSpeechModel.catalog.first { $0.id == identifier })
                    }
                )) {
                    if !companionManager.voiceProvider.selectsControls {
                        Text("Direct audio").tag("")
                        Divider()
                    }
                    ForEach(LocalSpeechModel.catalog) { model in
                        Text(model.name + (model.isBundled ? " · Built in" : model.isInstalled ? "" : " · \(model.sizeLabel)"))
                            .tag(model.id)
                    }
                }
                .labelsHidden()
                .pointerCursor()
                .frame(maxWidth: 265)
                .disabled(store.downloadingID != nil)
            }
            if let model = companionManager.speechModel {
                Text(companionManager.voiceProvider.selectsControls
                    ? "Press Control + Option and name a control. Pause to send, or press again. TipTour clicks once or points when Auto-click is off."
                    : "Press Control + Option to record, then again to send. Audio stays on this Mac. \(companionManager.voiceProvider.title) receives the transcript and enabled screen context for a spoken reply.")
                    .fixedSize(horizontal: false, vertical: true)
                if !model.isBundled { modelControls(model) }
                if let error = store.errorMessage {
                    Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("Press Control + Option to talk. Press again to end the conversation.")
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(DS.Colors.textSecondary)
        .padding(15)
        .background(DS.Colors.surface1, in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder
    private func modelControls(_ model: LocalSpeechModel) -> some View {
        HStack {
            if store.downloadingID == model.id {
                ProgressView(value: store.progress).controlSize(.small)
                Text(store.progress == 1 ? "Verifying…" : store.progress.formatted(.percent))
                    .monospacedDigit()
                Button("Cancel", action: store.cancel).pointerCursor()
            } else {
                Link("Model details ↗", destination: model.sourceURL).pointerCursor()
                Spacer()
                if model.isInstalled {
                    Button("Remove \(model.sizeLabel)") { confirmRemoval = true }
                        .pointerCursor()
                        .confirmationDialog("Remove \(model.name) from this Mac?", isPresented: $confirmRemoval) {
                            Button("Remove", role: .destructive) {
                                store.remove(model)
                                if store.errorMessage == nil { companionManager.selectSpeechModel(.bundled) }
                            }.pointerCursor()
                        }
                } else {
                    Button("Download \(model.sizeLabel)") { store.download(model) }
                        .buttonStyle(.borderedProminent).pointerCursor()
                }
            }
        }
        .buttonStyle(.link)
    }
}

struct ProviderKeyCard: View {
    private let title: String
    private let detail: String
    private let keyName: String
    private let keyPageURL: URL?
    private let onKeyChanged: () -> Void
    @State private var input = ""
    @State private var hasSavedKey = false
    @State private var isEditing = false
    @State private var isConfirmingRemoval = false
    @State private var errorText: String?
    @FocusState private var isKeyFocused: Bool

    init(title: String, detail: String, keyName: String, keyPageURL: URL? = nil, onKeyChanged: @escaping () -> Void = {}) {
        self.title = title
        self.detail = detail
        self.keyName = keyName
        self.keyPageURL = keyPageURL
        self.onKeyChanged = onKeyChanged
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(.system(size: 13, weight: .semibold))
                Spacer()
                if hasSavedKey {
                    Label("Saved", systemImage: "checkmark")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DS.Colors.success)
                } else if let keyPageURL {
                    Link(destination: keyPageURL) {
                        HStack(spacing: 3) {
                            Text("Get key")
                            Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundStyle(DS.Colors.accentText)
                    }
                    .pointerCursor()
                    .help(keyPageURL.absoluteString)
                }
            }
            Text(detail)
                .foregroundStyle(DS.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if !hasSavedKey || isEditing {
                SecureField("Paste your API key", text: $input)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.large)
                    .focused($isKeyFocused)
                    .accessibilityLabel(title)
                    .onSubmit(save)
                HStack {
                    if hasSavedKey {
                        Button("Cancel", action: resetEditor).pointerCursor()
                    } else {
                        Label("macOS Keychain", systemImage: "lock")
                            .foregroundStyle(DS.Colors.textSecondary)
                    }
                    Spacer()
                    Button("Save key", action: save)
                        .buttonStyle(.borderedProminent)
                        .tint(DS.Colors.accent)
                        .disabled(trimmedInput.isEmpty)
                        .pointerCursor(isEnabled: !trimmedInput.isEmpty)
                }
            } else if isConfirmingRemoval {
                HStack {
                    Text("Remove this key?")
                    Spacer()
                    Button("Cancel", action: resetEditor).pointerCursor()
                    Button("Remove", role: .destructive, action: removeKey).pointerCursor()
                }
            } else {
                HStack {
                    Button("Replace…") {
                        isEditing = true
                        isKeyFocused = true
                    }
                    .pointerCursor()
                    Button("Remove…") { isConfirmingRemoval = true }.pointerCursor()
                }
            }
            if let errorText {
                Text(errorText)
                    .foregroundStyle(DS.Colors.warningText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.system(size: 12))
        .padding(15)
        .background(DS.Colors.surface1, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(DS.Colors.borderSubtle))
        .onAppear { hasSavedKey = !(KeychainStore.get(forKey: keyName) ?? "").isEmpty }
        .onReceive(NotificationCenter.default.publisher(for: Self.keyDidChange)) { notification in
            guard notification.object as? String == keyName else { return }
            hasSavedKey = !(KeychainStore.get(forKey: keyName) ?? "").isEmpty
            resetEditor()
        }
        .onDisappear(perform: resetEditor)
    }

    // Settings and the menu can both have the same key editor mounted.
    private static let keyDidChange = Notification.Name("TipTourProviderKeyDidChange")

    private var trimmedInput: String { input.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func resetEditor() {
        input = ""
        isEditing = false
        isConfirmingRemoval = false
        errorText = nil
    }

    private func save() {
        guard !trimmedInput.isEmpty else { return }
        guard KeychainStore.set(trimmedInput, forKey: keyName) else {
            errorText = "Couldn’t save to Keychain. Try again."
            return
        }
        didChangeKey()
    }

    private func removeKey() {
        guard KeychainStore.delete(forKey: keyName) else {
            errorText = "Couldn’t remove the key from Keychain. Try again."
            return
        }
        didChangeKey()
    }

    private func didChangeKey() {
        NotificationCenter.default.post(name: Self.keyDidChange, object: keyName)
        onKeyChanged()
    }
}
