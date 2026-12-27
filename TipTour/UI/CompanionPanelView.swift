import AVFoundation
import SwiftUI

private struct Clickable: ViewModifier {
    @State private var hovered = false
    func body(content: Content) -> some View {
        content.opacity(hovered ? 0.76 : 1)
            .onHover { inside in
                guard hovered != inside else { return }
                hovered = inside
                if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
            }
            .onDisappear {
                if hovered { NSCursor.pop(); hovered = false }
            }
    }
}

extension View {
    func clickable() -> some View { modifier(Clickable()) }
}

struct CompanionPanelView: View {
    @ObservedObject var companionManager: CompanionManager
    @State private var draft = ""
    @State private var editing = false
    @State private var requestedAccess = false
    @State private var requestedRecording = false
    @AppStorage("isCuaActionDriverEnabled") private var inputEnabled = true
    @AppStorage("isAutopilotEnabled") private var autoClick = true

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Image(systemName: "cursorarrow.rays").foregroundStyle(.blue)
                Text("TipTour").font(.headline)
                Spacer()
                Text("⌃ ⌥").foregroundStyle(.secondary)
            }
            if !companionManager.ready || editing {
                setup
            }
            if let error = companionManager.setupError {
                Text(error).foregroundStyle(.red).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            if companionManager.ready && !editing {
                Button {
                    if companionManager.active { companionManager.stopVoiceSession() } else { companionManager.toggle() }
                } label: {
                    Label(companionManager.active ? "Stop listening" : "Start listening",
                          systemImage: companionManager.active ? "stop.fill" : "waveform")
                        .frame(maxWidth: .infinity).padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent).clickable()
                Divider()
                Toggle("Allow desktop actions", isOn: $inputEnabled).clickable()
                Toggle("Auto-click", isOn: $autoClick).disabled(!inputEnabled).clickable()
            }
            Divider()
            HStack {
                if companionManager.ready {
                    Button(editing ? "Done" : "Settings") {
                        companionManager.stopVoiceSession()
                        editing.toggle()
                    }.clickable()
                }
                Spacer()
                Button("Quit TipTour") { NSApp.terminate(nil) }.clickable()
            }.buttonStyle(.plain).foregroundStyle(.secondary)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .padding(18)
        .frame(width: 322)
        .task {
            while !Task.isCancelled {
                companionManager.refreshPermissions()
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .onDisappear { draft = ""; editing = false }
    }

    private var setup: some View {
        Group {
            Text("Whisper, OmniParser and Apple OCR run on your Mac. JEV receives spoken requests, screen labels and their positions.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Picker("JEV", selection: $companionManager.route) {
                ForEach(JevRoute.allCases, id: \.rawValue) { route in Text(route.title).tag(route) }
            }
            .pickerStyle(.segmented).clickable()
            .onChange(of: companionManager.route) { _, _ in draft = "" }
            HStack {
                if companionManager.hasKey {
                    Label("Key saved", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    Spacer()
                    Button("Remove", action: companionManager.removeKey).clickable()
                } else {
                    SecureField("JEV API key", text: $draft)
                    Button("Save") {
                        companionManager.saveKey(draft)
                        if companionManager.hasKey { draft = "" }
                    }.disabled(draft.isEmpty).clickable()
                    if let url = companionManager.route.keyPageURL { Link("Get key", destination: url).clickable() }
                }
            }
            Divider()
            permission("Microphone", granted: companionManager.microphoneAllowed) {
                if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
                    Task {
                        _ = await AVCaptureDevice.requestAccess(for: .audio)
                        companionManager.refreshPermissions()
                    }
                } else { openPrivacy("Microphone") }
            }
            permission("Accessibility", granted: companionManager.accessibilityAllowed) {
                if requestedAccess { openPrivacy("Accessibility") }
                else {
                    requestedAccess = true
                    _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
                }
            }
            permission("Screen Recording", granted: companionManager.captureAllowed) {
                if requestedRecording { openPrivacy("ScreenCapture") }
                else {
                    requestedRecording = true
                    _ = CGRequestScreenCaptureAccess()
                }
            }
            Toggle("Allow screen content", isOn: $companionManager.contentAllowed).clickable()
        }
    }

    private func permission(_ title: String, granted: Bool, request: @escaping () -> Void) -> some View {
        HStack {
            Text(title)
            Spacer()
            if granted { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Allowed") }
            else { Button("Allow", action: request).clickable() }
        }
    }

    private func openPrivacy(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}
