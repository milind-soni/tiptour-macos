import AVFoundation
import Combine
import SwiftUI

enum SettingsSection: String, CaseIterable, Identifiable {
    case models = "Voice"
    case actions = "Desktop actions"
    case privacy = "Privacy"
    case permissions = "Permissions"
    case advanced = "Advanced"

    var id: Self { self }
    var title: String { rawValue }

    var systemImage: String {
        switch self {
        case .models: return "waveform"
        case .actions: return "cursorarrow.click"
        case .privacy: return "lock"
        case .permissions: return "checkmark.shield"
        case .advanced: return "slider.horizontal.3"
        }
    }

    func open() {
        NotificationCenter.default.post(name: .tipTourOpenSettings, object: self)
        NotificationCenter.default.post(name: .tipTourDismissPanel, object: nil)
    }
}

@MainActor
final class SettingsNavigation: ObservableObject {
    @Published var section: SettingsSection = .models
}

struct TipTourSettingsView: View {
    @ObservedObject var companionManager: CompanionManager
    @ObservedObject var navigation: SettingsNavigation

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(DS.Colors.borderSubtle).frame(width: 0.5)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(navigation.section.title)
                        .font(.system(size: 21, weight: .semibold))
                    selectedContent
                }
                .padding(28)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .id(navigation.section)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 700, minHeight: 500)
        .foregroundStyle(DS.Colors.textPrimary)
        .background(DS.Colors.background)
        .environment(\.colorScheme, .dark)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                TipTourPointerIcon(color: DS.Colors.accentText, size: 22)
                Text("TipTour").font(.system(size: 15, weight: .semibold))
            }
            .padding(.leading, 8)
            .padding(.bottom, 18)

            ForEach(SettingsSection.allCases) { section in
                let isSelected = navigation.section == section
                Button { navigation.section = section } label: {
                    HStack(spacing: 9) {
                        Image(systemName: section.systemImage)
                            .foregroundStyle(isSelected ? DS.Colors.accentText : DS.Colors.textSecondary)
                            .frame(width: 18)
                        Text(section.title)
                        Spacer(minLength: 0)
                    }
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .padding(.horizontal, 10)
                    .frame(height: 33)
                }
                .buttonStyle(PanelRowStyle())
                .background(isSelected ? DS.Colors.surface4 : .clear, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
            Spacer()
            HStack {
                Text(companionManager.voiceProvider.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DS.Colors.textSecondary)
                Spacer()
                ShortcutKeys(shortcut: "Ctrl+Option")
            }
            .padding(8)
        }
        .padding(.horizontal, 12)
        .padding(.top, 38)
        .padding(.bottom, 14)
        .frame(width: 186)
        .background(DS.Colors.surface1)
    }

    @ViewBuilder
    private var selectedContent: some View {
        switch navigation.section {
        case .models:
            ProviderSetupView(companionManager: companionManager)
        case .actions:
            settingsRow(
                title: "Allow desktop actions",
                subtitle: "Let TipTour click, type, open apps and use shortcuts.",
                systemImage: "cursorarrow.motionlines",
                isOn: Binding(
                    get: { companionManager.isCuaActionDriverEnabled },
                    set: { companionManager.setCuaActionDriverEnabled($0) }
                )
            )
            settingsRow(
                title: "Auto-click",
                subtitle: "Turn off to have TipTour point while you click.",
                systemImage: "hand.tap",
                isOn: Binding(
                    get: { companionManager.isAutopilotEnabled },
                    set: { companionManager.setAutopilotEnabled($0) }
                )
            )
            .disabled(!companionManager.isCuaActionDriverEnabled)
        case .privacy:
            settingsRow(
                title: "Remote Screenshots",
                subtitle: "Share screen images with Gemini or OpenAI during live voice sessions. JEV and ChatGPT always use local detection.",
                systemImage: "eye",
                isOn: Binding(
                    get: { companionManager.isScreenshotStreamingEnabled },
                    set: { companionManager.setScreenshotStreamingEnabled($0) }
                )
            )
            settingsRow(
                title: "Accurate Grounding",
                subtitle: "Use local image and text recognition to find controls.",
                systemImage: "scope",
                isOn: Binding(
                    get: { companionManager.isAccurateGroundingEnabled },
                    set: { companionManager.setAccurateGroundingEnabled($0) }
                )
            )
        case .permissions:
            PermissionRows(companionManager: companionManager)
        case .advanced:
            advancedSection
        }
    }

    private var advancedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            settingsRow(
                title: "Business Hand",
                subtitle: "Use a hand to point at controls.",
                systemImage: "hand.point.up.left.fill",
                isOn: Binding(
                    get: { companionManager.isBusinessHandModeEnabled },
                    set: { companionManager.setBusinessHandModeEnabled($0) }
                )
            )

            settingsRow(
                title: "Neko Mode",
                subtitle: "Use a pixel-art cat to point at controls.",
                systemImage: "cat.fill",
                isOn: Binding(
                    get: { companionManager.isNekoModeEnabled },
                    set: { companionManager.setNekoModeEnabled($0) }
                )
            )

            #if DEBUG
            settingsRow(
                title: "Detection Overlay",
                subtitle: "Show local CoreML and OCR boxes for debugging.",
                systemImage: "viewfinder",
                isOn: Binding(
                    get: { companionManager.isDetectionOverlayEnabled },
                    set: { companionManager.setDetectionOverlayEnabled($0) }
                )
            )

            Button {
                let screen = NSScreen.main
                companionManager.detectedElementScreenLocation = screen.map {
                    CGPoint(x: $0.frame.midX, y: $0.frame.midY)
                }
                companionManager.detectedElementDisplayFrame = screen?.frame
                companionManager.detectedElementBubbleText = "Test"
            } label: {
                settingsActionLabel(
                    title: "Test Cursor Flight",
                    subtitle: "Send the overlay pointer to the center of the main screen.",
                    systemImage: "arrow.up.right"
                )
            }
            .buttonStyle(PanelRowStyle())
            #endif
        }
    }

    private func settingsRow(
        title: String,
        subtitle: String,
        systemImage: String,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            rowIcon(systemImage)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(DS.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: 12)

            Toggle(title, isOn: isOn)
                .toggleStyle(.switch)
                .labelsHidden()
                .tint(DS.Colors.accent)
                .controlSize(.small)
                .pointerCursor()
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func settingsActionLabel(
        title: String,
        subtitle: String,
        systemImage: String
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            rowIcon(systemImage)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(DS.Colors.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Spacer()
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func rowIcon(_ systemImage: String) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: 13, weight: .medium))
            .foregroundColor(DS.Colors.textSecondary)
            .frame(width: 22)
    }
}

struct PermissionRows: View {
    @ObservedObject var companionManager: CompanionManager

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            permission("Accessibility", icon: "hand.raised", reason: "Read controls and perform actions.",
                       isGranted: companionManager.hasAccessibilityPermission) {
                WindowPositionManager.requestAccessibilityPermission()
            }
            if !companionManager.hasAccessibilityPermission {
                Button("Show TipTour in Finder…") {
                    WindowPositionManager.revealAppInFinder()
                    WindowPositionManager.openAccessibilitySettings()
                }
                .buttonStyle(.link)
                .font(.system(size: 12))
                .padding(.leading, 28)
                .pointerCursor()
            }

            permission("Screen Recording", icon: "macwindow",
                       reason: companionManager.hasScreenRecordingPermission
                           ? "Find controls on your screen."
                           : "Find controls on your screen. Reopen TipTour after granting access.",
                       isGranted: companionManager.hasScreenRecordingPermission) {
                WindowPositionManager.requestScreenRecordingPermission()
            }
            if companionManager.hasScreenRecordingPermission {
                permission("Screen Content", icon: "eye", reason: "Read the screen without picking a window each time.",
                           isGranted: companionManager.hasScreenContentPermission) {
                    companionManager.requestScreenContentPermission()
                }
            }
            permission("Microphone", icon: "mic", reason: "Talk with Control + Option.",
                       isGranted: companionManager.hasMicrophonePermission) {
                if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
                    Task { await AVCaptureDevice.requestAccess(for: .audio) }
                } else if let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                    NSWorkspace.shared.open(settingsURL)
                }
            }
        }
    }

    private func permission(_ title: String, icon: String, reason: String, isGranted: Bool,
                            action: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).frame(width: 18, height: 18).foregroundStyle(DS.Colors.textSecondary)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(reason)
                    .font(.system(size: 12))
                    .foregroundStyle(DS.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if isGranted {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(DS.Colors.success)
                    .accessibilityLabel("\(title) granted")
            } else {
                Button("Allow", action: action)
                    .pointerCursor()
                    .accessibilityLabel("Allow \(title)")
            }
        }
    }
}
