import AppKit
import SwiftUI

@MainActor
final class VoicePanelManager {
    private var panel: NSPanel?
    private var escapeMonitors: [Any] = []

    func show(companionManager: CompanionManager) {
        hide()
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.sharingType = .none
        let anchor = CGPoint(x: screen.visibleFrame.midX, y: screen.visibleFrame.maxY - 4)
        let view = VoicePanelView(companionManager: companionManager) { [weak panel] size in
            guard let panel, size.width > 0, size.height > 0 else { return }
            // Keep the orb fixed while the transcript grows or the user drags it.
            let frame = panel.frame
            let center = frame.width > 0 ? frame.midX : anchor.x
            let top = frame.height > 0 ? frame.maxY : anchor.y
            let bounds = panel.screen?.visibleFrame ?? screen.visibleFrame
            let left = min(max(center - size.width / 2, bounds.minX), bounds.maxX - size.width)
            panel.setFrame(CGRect(x: left.rounded(), y: max(bounds.minY, top - size.height),
                                  width: size.width, height: size.height), display: true)
        }
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        let size = host.fittingSize
        panel.contentView = host
        panel.setFrame(CGRect(x: anchor.x - size.width / 2, y: anchor.y - size.height,
                              width: size.width, height: size.height), display: true)
        self.panel = panel
        panel.orderFrontRegardless()
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak companionManager] event in
            if event.keyCode == 53 { companionManager?.stopVoiceSession() }
        }) { escapeMonitors.append(monitor) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak companionManager] event in
            guard event.keyCode == 53 else { return event }
            companionManager?.stopVoiceSession()
            return nil
        }) { escapeMonitors.append(monitor) }
    }

    func hide() {
        escapeMonitors.forEach(NSEvent.removeMonitor)
        escapeMonitors.removeAll()
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
    }
}

struct VoicePanelView: View {
    @ObservedObject var companionManager: CompanionManager
    var resize: (CGSize) -> Void = { _ in }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    private var caption: String {
        if let error = companionManager.voiceError { return error }
        if let transcript = companionManager.lastTranscript, !transcript.isEmpty { return transcript }
        switch companionManager.voiceState {
        case .idle, .starting: return "Starting…"
        case .listening: return companionManager.voiceProvider.selectsControls ? "Listening · pause to send" : "Listening…"
        case .processing: return companionManager.speechModel == nil ? "Thinking…" : "Transcribing…"
        case .responding: return "Speaking…"
        }
    }

    var body: some View {
        let hasError = companionManager.voiceError != nil
        VStack(spacing: -3) {
            VoiceBloom(level: companionManager.currentAudioPowerLevel,
                       state: companionManager.voiceState, hasError: hasError)
                .accessibilityHidden(true)
                .zIndex(1)
                .allowsHitTesting(false)
            HStack(spacing: 8) {
                Text(caption)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .lineLimit(hasError ? 3 : 1)
                    .truncationMode(.head)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 295)
                    .help(caption)
                if companionManager.canSubmitRecording {
                    control("Send recording", icon: "arrow.up", action: companionManager.toggleVoice)
                }
                control(hasError ? "Dismiss" : "Stop voice", icon: hasError ? "xmark" : "stop.fill",
                        action: companionManager.stopVoiceSession)
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.primary.opacity(0.12), lineWidth: 0.7))
            .shadow(color: .black.opacity(0.14), radius: 7, y: 3)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 14)
        .fixedSize()
        .background(GeometryReader { geometry in
            Color.clear.onChange(of: geometry.size, initial: true) { _, size in resize(size) }
        })
        .scaleEffect(appeared || reduceMotion ? 1 : 0.86, anchor: .top)
        .onAppear { withAnimation(.spring(duration: 0.32, bounce: 0.26)) { appeared = true } }
    }

    private func control(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: icon == "stop.fill" ? 9 : 11, weight: .bold))
                .foregroundStyle(Color(nsColor: .windowBackgroundColor))
                .frame(width: 23, height: 23)
                .background(Color.primary, in: Circle())
        }
        .buttonStyle(VoiceControlStyle())
        .pointerCursor()
        .help(title)
        .accessibilityLabel(title)
    }
}

private struct VoiceControlStyle: ButtonStyle {
    @State private var hovered = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.55 : hovered ? 0.78 : 1)
            .onHover { hovered = $0 }
    }
}

private struct VoiceBloom: View {
    let level: CGFloat
    let state: CompanionVoiceState
    let hasError: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || hasError)) { timeline in
            let phase = reduceMotion || hasError ? 0 : timeline.date.timeIntervalSinceReferenceDate
            let energy = state == .responding ? 0.5 + 0.3 * sin(phase * 6) : min(1, sqrt(max(0, level)) * 1.7)
            let tint = hasError ? Color.orange : Color.cyan
            let core = hasError ? Color.red : Color.blue
            ZStack {
                Circle().fill(tint.opacity(0.35)).blur(radius: 6)
                ForEach(0..<6, id: \.self) { index in
                    let pulse = sin(phase * 3 + Double(index) * 2)
                    Circle()
                        .fill(LinearGradient(colors: [.white.opacity(0.9), tint.opacity(0.82), core],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(width: 26, height: 26)
                        .offset(y: -9 - energy * (4 + pulse * 3))
                        .rotationEffect(.degrees(Double(index) * 60 + phase * (state == .processing ? 95 : 14)))
                }
                .blur(radius: 2.2)
                Circle().fill(RadialGradient(colors: [core, tint.opacity(0)], center: .center, startRadius: 2, endRadius: 21))
                TipTourPointerIcon(color: .white, size: 20)
                    .shadow(color: core.opacity(0.8), radius: 3)
            }
            .frame(width: 48, height: 48)
            .scaleEffect(reduceMotion ? 1 : 0.91 + 0.13 * energy)
            .frame(width: 62, height: 60)
        }
    }
}
