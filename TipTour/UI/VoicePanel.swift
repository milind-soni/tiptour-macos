import AppKit
import SwiftUI

@MainActor
final class VoicePanelManager {
    private var canvas: NSPanel?
    private var panel: NSPanel?
    private var escapeMonitors: [Any] = []

    func show(companionManager: CompanionManager, screen: NSScreen) {
        hide()
        let canvas = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        canvas.isOpaque = false
        canvas.backgroundColor = .clear
        canvas.ignoresMouseEvents = true
        canvas.hasShadow = false
        canvas.hidesOnDeactivate = false
        canvas.level = .floating
        canvas.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        canvas.sharingType = .none
        canvas.contentView = NSHostingView(rootView: ScreenCanvas(companionManager: companionManager,
            topInset: screen.frame.maxY - screen.visibleFrame.maxY))
        canvas.setFrame(screen.frame, display: true)
        canvas.orderFrontRegardless()
        self.canvas = canvas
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
        canvas?.orderOut(nil)
        canvas?.contentView = nil
        canvas = nil
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
    }
}

struct VoicePanelView: View {
    @ObservedObject var companionManager: CompanionManager
    var resize: (CGSize) -> Void = { _ in }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: -5) {
            VoiceBloom(level: companionManager.level, working: companionManager.caption != "Listening")
            HStack(spacing: 7) {
                Text(companionManager.caption)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 240)
                    .fixedSize(horizontal: true, vertical: false)
                Button(action: companionManager.stopVoiceSession) {
                    RoundedRectangle(cornerRadius: 1.4)
                        .fill(Color(nsColor: .windowBackgroundColor))
                        .frame(width: 7, height: 7)
                        .frame(width: 18, height: 18)
                        .background(.primary, in: Circle())
                }
                .buttonStyle(.plain)
                .clickable()
                .help("Stop listening (Esc)")
                .accessibilityLabel("Stop listening")
            }
            .padding(.leading, 11)
            .padding(.trailing, 5)
            .padding(.vertical, 5)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.primary.opacity(0.12), lineWidth: 0.7))
            .shadow(color: .black.opacity(0.14), radius: 5, y: 2)
        }
        .fixedSize()
        .padding(.horizontal, 9)
        .padding(.bottom, 10)
        .background(GeometryReader { geometry in
            Color.clear.onChange(of: geometry.size, initial: true) { _, size in resize(size) }
        })
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: companionManager.caption)
    }
}

private struct VoiceBloom: View {
    let level: Float
    let working: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
            let phase = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            let energy = working ? 0.7 : min(1, sqrt(Double(level)) * 2.6)
            ZStack {
                Circle().fill(Color.cyan.opacity(0.28)).blur(radius: 6)
                ForEach(0..<7, id: \.self) { index in
                    let pulse = sin(phase * 3 + Double(index) * 2)
                    Circle()
                        .fill(LinearGradient(colors: [.white.opacity(0.94), .cyan.opacity(0.83), .blue],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(width: 21, height: 21)
                        .offset(y: -14 - energy * (3 + pulse * 3))
                        .rotationEffect(.degrees(Double(index) * 360 / 7 + phase * (working ? 95 : 13)))
                }
                .blur(radius: 1.6)
                Circle().fill(RadialGradient(colors: [.blue, .cyan.opacity(0)], center: .center, startRadius: 2, endRadius: 22))
                TipTourPointerMark()
                    .fill(Color(red: 0.025, green: 0.13, blue: 0.25))
                    .frame(width: 24, height: 24)
                    .shadow(color: .white.opacity(0.72), radius: 2)
            }
            .frame(width: 48, height: 48)
            .scaleEffect(reduceMotion ? 1 : 0.94 + 0.12 * energy)
            .frame(width: 62, height: 56)
        }
    }
}
