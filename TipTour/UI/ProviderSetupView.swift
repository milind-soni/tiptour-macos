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
            .controlSize(.large)
            .pointerCursor()
            ProviderKeyCard(title: "\(provider.title) API key",
                            detail: "\(provider.modelTitle) receives your speech or transcript and any enabled screen context. Your key stays in Keychain.",
                            keyName: provider.keyName, keyPageURL: provider.keyPageURL,
                            onKeyChanged: companionManager.refreshProviderKeyStatus)
                .id(provider)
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
    @State private var availableModels = HexSpeechModel.commonModels
    @State private var refreshID = UUID()
    @State private var refreshError: String?

    private var models: [HexSpeechModel] {
        if let selected = companionManager.speechModel, !availableModels.contains(where: { $0.id == selected.id }) {
            return [selected] + availableModels
        }
        return availableModels
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Speech input").font(.system(size: 13, weight: .semibold))
                Spacer()
                Picker("Speech input", selection: Binding(
                    get: { companionManager.speechModel?.id ?? "" },
                    set: { identifier in companionManager.selectSpeechModel(models.first { $0.id == identifier }) }
                )) {
                    Text("Direct audio").tag("")
                    Divider()
                    ForEach(models) { model in
                        Text("Hex · \(model.name)" + (model.installed == false ? " (download in Hex)" : ""))
                            .tag(model.id)
                    }
                }
                .labelsHidden()
                .pointerCursor()
                .frame(maxWidth: 265)
            }
            Text(companionManager.speechModel == nil
                ? "Press Control + Option to talk. Press again to end the conversation."
                : "Press Control + Option to record, then again to send. Hex transcribes on this Mac. Only the transcript goes to \(companionManager.voiceProvider.title) for a spoken reply, along with enabled screen context.")
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                if HexSpeech.executable == nil {
                    Link("Get Hex ↗", destination: URL(string: "https://github.com/anomalyco/hex/releases")!)
                        .pointerCursor()
                } else {
                    Button("Open Hex ↗") {
                        if let executable = HexSpeech.executable, executable.path.contains(".app/") {
                            NSWorkspace.shared.open(executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent())
                        } else {
                            NSWorkspace.shared.open(URL(string: "https://github.com/anomalyco/hex/releases")!)
                        }
                    }.pointerCursor()
                    Button("Refresh models") { refreshID = UUID() }.pointerCursor()
                }
            }
            .buttonStyle(.link)
            if let refreshError { Text(refreshError).fixedSize(horizontal: false, vertical: true) }
        }
        .font(.system(size: 12))
        .foregroundStyle(DS.Colors.textSecondary)
        .padding(15)
        .background(DS.Colors.surface1, in: RoundedRectangle(cornerRadius: 10))
        .task(id: refreshID) {
            guard HexSpeech.executable != nil else { return }
            do {
                availableModels = try await HexSpeech.listModels()
                refreshError = nil
            } catch {
                if !Task.isCancelled { refreshError = error.localizedDescription }
            }
        }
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
