import SwiftUI

struct CompanionPanelView: View {
    @ObservedObject var companionManager: CompanionManager
    @State private var setupStep: SetupStep = .key

    private enum SetupStep: Int {
        case key = 1, permissions

        var title: String {
            switch self {
            case .key: return "Set up voice"
            case .permissions: return "Allow Mac access"
            }
        }
    }

    private var isReady: Bool {
        companionManager.hasCompletedOnboarding && companionManager.hasVoiceKey
            && companionManager.allPermissionsGranted
    }

    private var isBusy: Bool { companionManager.voiceState != .idle }

    var body: some View {
        VStack(spacing: 0) {
            header
            separator
            if isReady {
                actions
                separator
                quickControls
            } else {
                onboarding
            }
            separator
            footer
        }
        .foregroundStyle(DS.Colors.textPrimary)
        .background(DS.Colors.background, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous)
            .strokeBorder(DS.Colors.borderStrong, lineWidth: 1))
        .environment(\.colorScheme, .dark)
        .onExitCommand(perform: dismissPanel)
        .onAppear {
            companionManager.refreshProviderKeyStatus()
            resumeSetup()
        }
        .onChange(of: isReady) { _, ready in
            if !ready { resumeSetup() }
        }
        .onChange(of: companionManager.hasVoiceKey) { _, hasKey in
            if !hasKey && setupStep == .permissions { setupStep = .key }
            if hasKey && setupStep == .key { setupStep = .permissions }
        }
    }

    private func resumeSetup() {
        if companionManager.hasCompletedOnboarding {
            setupStep = companionManager.hasVoiceKey ? .permissions : .key
        }
    }

    private var separator: some View {
        Rectangle().fill(DS.Colors.borderSubtle).frame(height: 0.5).padding(.horizontal, 16)
    }

    private var header: some View {
        HStack(spacing: 6) {
            TipTourPointerIcon(color: DS.Colors.accentText, size: 21)
            Text("TipTour").font(.system(size: 14, weight: .semibold))
            Spacer()
            if isReady {
                Circle().fill(isBusy ? DS.Colors.accentText : DS.Colors.success)
                    .frame(width: 6, height: 6)
                Text(statusText)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DS.Colors.textSecondary)
            } else {
                Text("Step \(setupStep.rawValue) of 2")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DS.Colors.textSecondary)
            }
            let isPinned = companionManager.isPanelPinned
            utilityButton(isPinned ? "Unpin panel" : "Keep panel open", icon: isPinned ? "pin.fill" : "pin") {
                companionManager.setPanelPinned(!isPinned)
            }
            utilityButton("Close panel", icon: "xmark", action: dismissPanel)
        }
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .padding(.vertical, 10)
    }

    private var statusText: String {
        switch companionManager.voiceState {
        case .idle: return companionManager.voiceProvider.title
        case .starting: return "Starting"
        case .listening: return "Listening"
        case .processing: return "Thinking"
        case .responding: return "Speaking"
        }
    }

    private var actions: some View {
        VStack(spacing: 1) {
            let submit = companionManager.canSubmitRecording
            actionRow(submit ? "Send recording" : (isBusy ? "Stop voice" : "Start voice"),
                      icon: submit ? "arrow.up.circle.fill" : (isBusy ? "stop.circle.fill" : "waveform"),
                      shortcut: "Ctrl+Option", action: companionManager.toggleVoice)
            Button { SettingsSection.models.open() } label: {
                HStack(spacing: 10) {
                    Image(systemName: "mic").frame(width: 18)
                    Text(companionManager.speechModel?.name ?? companionManager.voiceProvider.modelTitle)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 10))
                }
                .font(.system(size: 12))
                .foregroundStyle(DS.Colors.textSecondary)
                .padding(.horizontal, 10)
                .frame(height: 30)
            }
            .buttonStyle(PanelRowStyle())
            .help("Choose a voice provider and speech model")
        }
        .padding(7)
    }

    private func actionRow(_ title: String, icon: String, shortcut: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .foregroundStyle(DS.Colors.textSecondary)
                    .frame(width: 18)
                Text(title)
                Spacer()
                if let shortcut { ShortcutKeys(shortcut: shortcut) }
            }
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 10)
            .frame(height: 36)
        }
        .buttonStyle(PanelRowStyle())
    }

    private var quickControls: some View {
        VStack(alignment: .leading, spacing: 9) {
            if companionManager.isCuaActionDriverEnabled {
                quickToggle("Auto-click", isOn: Binding(
                    get: { companionManager.isAutopilotEnabled },
                    set: { companionManager.setAutopilotEnabled($0) }
                ))
                .help("Allow TipTour to act on your commands")
                if !companionManager.isAutopilotEnabled {
                    Text("TipTour will only point.")
                        .foregroundStyle(DS.Colors.textSecondary)
                }
            } else {
                Button("Desktop actions are off. Open Settings…") {
                    SettingsSection.actions.open()
                }
                .buttonStyle(.link)
                .pointerCursor()
            }
            if companionManager.voiceProvider.selectsControls {
                Label("Audio and images stay on this Mac", systemImage: "lock")
                    .foregroundStyle(DS.Colors.textSecondary)
            } else {
                quickToggle("Remote Screenshots", isOn: Binding(
                    get: { companionManager.isScreenshotStreamingEnabled },
                    set: { companionManager.setScreenshotStreamingEnabled($0) }
                ))
                .help("Send screen context to your voice provider")
            }
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .font(.system(size: 12, weight: .medium))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private func quickToggle(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
            Spacer()
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .pointerCursor()
        }
    }

    private var onboarding: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text(setupStep.title)
                .font(.system(size: 18, weight: .semibold))
            switch setupStep {
            case .key:
                ProviderSetupView(companionManager: companionManager, showSpeechModels: false)
            case .permissions:
                PermissionRows(companionManager: companionManager)
            }

            HStack {
                if setupStep == .permissions {
                    Button("Back") { setupStep = .key }
                        .pointerCursor()
                }
                Spacer()
                if setupStep != .key || companionManager.hasVoiceKey {
                    continueButton
                }
            }
            .controlSize(.large)
        }
        .padding(18)
    }

    private var continueButton: some View {
        Button(setupStep == .permissions ? "Finish setup" : "Continue") {
            switch setupStep {
            case .key: setupStep = .permissions
            case .permissions: companionManager.triggerOnboarding()
            }
        }
        .buttonStyle(.borderedProminent)
        .tint(DS.Colors.accent)
        .disabled(!canContinue)
        .pointerCursor(isEnabled: canContinue)
    }

    private var canContinue: Bool {
        switch setupStep {
        case .key: return companionManager.hasVoiceKey
        case .permissions: return companionManager.hasVoiceKey && companionManager.allPermissionsGranted
        }
    }

    private var footer: some View {
        HStack(spacing: 4) {
            Button { SettingsSection.models.open() } label: {
                Label("Settings…", systemImage: "gearshape")
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 8)
                    .frame(height: 28)
            }
            .buttonStyle(PanelRowStyle())
            .keyboardShortcut(",", modifiers: .command)
            Spacer()
            utilityButton("View logs", icon: "doc.text.magnifyingglass") {
                PipelineLogStore.shared.record(category: "ui", name: "open_logs_window", status: "ok",
                                               message: "Opened TipTour logs window.")
                NotificationCenter.default.post(name: .tipTourOpenLogs, object: nil)
                dismissPanel()
            }
            utilityButton("Quit TipTour", icon: "power") { NSApp.terminate(nil) }
        }
        .foregroundStyle(DS.Colors.textSecondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private func utilityButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(DS.Colors.textSecondary)
                .frame(width: 28, height: 28)
        }
        .buttonStyle(PanelRowStyle())
        .accessibilityLabel(title)
        .help(title)
    }

    private func dismissPanel() {
        NotificationCenter.default.post(name: .tipTourDismissPanel, object: nil)
    }
}
