//
//  ActionExecutor.swift
//  TipTour
//
//  Autopilot action facade. TipTour core depends on ActionExecutor;
//  concrete action delivery lives behind TipTourActionDriver.
//

import AppKit
import Foundation

enum ActionExecutorError: Error, LocalizedError {
    case accessibilityRequired
    case inputRejected
    case targetAppUnavailable
    case unparseableKeyboardShortcut(String)
    case invalidScrollDirection(String)
    case highlightedTextRangeUnavailable
    case actionDriverDisabled(String)

    var errorDescription: String? {
        switch self {
        case .accessibilityRequired: return "Allow Accessibility for TipTour."
        case .inputRejected: return "CUA could not deliver the requested action."
        case .targetAppUnavailable:
            return "No target app is available for this autopilot action."
        case .unparseableKeyboardShortcut(let shortcutString):
            return "Couldn't parse keyboard shortcut \"\(shortcutString)\"."
        case .invalidScrollDirection(let direction):
            return "Invalid scroll direction \"\(direction)\"."
        case .highlightedTextRangeUnavailable:
            return "The highlighted text range is no longer available."
        case .actionDriverDisabled(let driverName):
            return "\(driverName) action driver is disabled."
        }
    }
}

@MainActor
final class ActionExecutor {

    static let shared = ActionExecutor(actionDriver: CuaActionDriver())

    private let actionDriver: TipTourActionDriver
    var isActionDriverEnabledProvider: (@MainActor () -> Bool)?
    var actionDriverDisplayName: String = "CUA"

    init(actionDriver: TipTourActionDriver) {
        self.actionDriver = actionDriver
    }

    func click(
        atGlobalScreenPoint globalScreenPoint: CGPoint,
        activatingTargetApp targetApp: NSRunningApplication? = nil
    ) async throws {
        let metadata = actionMetadata(
            targetApp: targetApp,
            extra: pointMetadata(globalScreenPoint)
        )
        recordActionEvent(name: "click", status: "started", metadata: metadata)
        do {
            try ensureActionDriverEnabled()
            try await actionDriver.click(
                atGlobalScreenPoint: globalScreenPoint,
                activatingTargetApp: targetApp
            )
            recordActionEvent(name: "click", status: "ok", metadata: metadata)
        } catch {
            recordActionEvent(
                name: "click",
                status: "failed",
                message: error.localizedDescription,
                metadata: metadata
            )
            throw error
        }
    }

    func rightClick(
        atGlobalScreenPoint globalScreenPoint: CGPoint,
        activatingTargetApp targetApp: NSRunningApplication? = nil
    ) async throws {
        let metadata = actionMetadata(
            targetApp: targetApp,
            extra: pointMetadata(globalScreenPoint)
        )
        recordActionEvent(name: "right_click", status: "started", metadata: metadata)
        do {
            try ensureActionDriverEnabled()
            try await actionDriver.rightClick(
                atGlobalScreenPoint: globalScreenPoint,
                activatingTargetApp: targetApp
            )
            recordActionEvent(name: "right_click", status: "ok", metadata: metadata)
        } catch {
            recordActionEvent(
                name: "right_click",
                status: "failed",
                message: error.localizedDescription,
                metadata: metadata
            )
            throw error
        }
    }

    func doubleClick(
        atGlobalScreenPoint globalScreenPoint: CGPoint,
        activatingTargetApp targetApp: NSRunningApplication? = nil
    ) async throws {
        let metadata = actionMetadata(
            targetApp: targetApp,
            extra: pointMetadata(globalScreenPoint)
        )
        recordActionEvent(name: "double_click", status: "started", metadata: metadata)
        do {
            try ensureActionDriverEnabled()
            try await actionDriver.doubleClick(
                atGlobalScreenPoint: globalScreenPoint,
                activatingTargetApp: targetApp
            )
            recordActionEvent(name: "double_click", status: "ok", metadata: metadata)
        } catch {
            recordActionEvent(
                name: "double_click",
                status: "failed",
                message: error.localizedDescription,
                metadata: metadata
            )
            throw error
        }
    }

    func pressKeyboardShortcut(
        _ shortcutString: String,
        activatingTargetApp targetApp: NSRunningApplication? = nil
    ) async throws {
        let metadata = actionMetadata(
            targetApp: targetApp,
            extra: ["shortcut": shortcutString]
        )
        recordActionEvent(name: "keyboard_shortcut", status: "started", metadata: metadata)
        do {
            try ensureActionDriverEnabled()
            try await actionDriver.pressKeyboardShortcut(
                shortcutString,
                activatingTargetApp: targetApp
            )
            recordActionEvent(name: "keyboard_shortcut", status: "ok", metadata: metadata)
        } catch {
            recordActionEvent(
                name: "keyboard_shortcut",
                status: "failed",
                message: error.localizedDescription,
                metadata: metadata
            )
            throw error
        }
    }

    func pressKey(
        _ keyName: String,
        activatingTargetApp targetApp: NSRunningApplication? = nil
    ) async throws {
        let metadata = actionMetadata(
            targetApp: targetApp,
            extra: ["key": keyName]
        )
        recordActionEvent(name: "press_key", status: "started", metadata: metadata)
        do {
            try ensureActionDriverEnabled()
            try await actionDriver.pressKey(
                keyName,
                activatingTargetApp: targetApp
            )
            recordActionEvent(name: "press_key", status: "ok", metadata: metadata)
        } catch {
            recordActionEvent(
                name: "press_key",
                status: "failed",
                message: error.localizedDescription,
                metadata: metadata
            )
            throw error
        }
    }

    func typeText(
        _ text: String,
        activatingTargetApp targetApp: NSRunningApplication? = nil
    ) async throws {
        let metadata = actionMetadata(
            targetApp: targetApp,
            extra: [
                "character_count": String(text.count),
                "preview": String(text.prefix(80))
            ]
        )
        recordActionEvent(name: "type_text", status: "started", metadata: metadata)
        do {
            try ensureActionDriverEnabled()
            try await actionDriver.typeText(
                text,
                activatingTargetApp: targetApp
            )
            recordActionEvent(name: "type_text", status: "ok", metadata: metadata)
        } catch {
            recordActionEvent(
                name: "type_text",
                status: "failed",
                message: error.localizedDescription,
                metadata: metadata
            )
            throw error
        }
    }

    func setFocusedValue(
        _ value: String,
        activatingTargetApp targetApp: NSRunningApplication? = nil
    ) async throws {
        let metadata = actionMetadata(
            targetApp: targetApp,
            extra: [
                "character_count": String(value.count),
                "preview": String(value.prefix(80))
            ]
        )
        recordActionEvent(name: "set_focused_value", status: "started", metadata: metadata)
        do {
            try ensureActionDriverEnabled()
            try await actionDriver.setFocusedValue(
                value,
                activatingTargetApp: targetApp
            )
            recordActionEvent(name: "set_focused_value", status: "ok", metadata: metadata)
        } catch {
            recordActionEvent(
                name: "set_focused_value",
                status: "failed",
                message: error.localizedDescription,
                metadata: metadata
            )
            throw error
        }
    }

    func scroll(
        direction: String,
        amount: Int = 3,
        by granularity: String = "line",
        activatingTargetApp targetApp: NSRunningApplication? = nil
    ) async throws {
        let metadata = actionMetadata(
            targetApp: targetApp,
            extra: [
                "direction": direction,
                "amount": String(amount),
                "granularity": granularity
            ]
        )
        recordActionEvent(name: "scroll", status: "started", metadata: metadata)
        do {
            try ensureActionDriverEnabled()
            try await actionDriver.scroll(
                direction: direction,
                amount: amount,
                by: granularity,
                activatingTargetApp: targetApp
            )
            recordActionEvent(name: "scroll", status: "ok", metadata: metadata)
        } catch {
            recordActionEvent(
                name: "scroll",
                status: "failed",
                message: error.localizedDescription,
                metadata: metadata
            )
            throw error
        }
    }

    func openApplication(named applicationName: String) async throws {
        let metadata = ["application": applicationName]
        recordActionEvent(name: "open_application", status: "started", metadata: metadata)
        do {
            try ensureActionDriverEnabled()
            try await actionDriver.openApplication(named: applicationName)
            recordActionEvent(name: "open_application", status: "ok", metadata: metadata)
        } catch {
            recordActionEvent(
                name: "open_application",
                status: "failed",
                message: error.localizedDescription,
                metadata: metadata
            )
            throw error
        }
    }

    func openURL(_ rawURLString: String, preferredApplicationName: String? = nil) async throws {
        var metadata = ["url": rawURLString]
        if let preferredApplicationName {
            metadata["preferred_application"] = preferredApplicationName
        }
        recordActionEvent(name: "open_url", status: "started", metadata: metadata)
        do {
            try ensureActionDriverEnabled()
            try await actionDriver.openURL(
                rawURLString,
                preferredApplicationName: preferredApplicationName
            )
            recordActionEvent(name: "open_url", status: "ok", metadata: metadata)
        } catch {
            recordActionEvent(
                name: "open_url",
                status: "failed",
                message: error.localizedDescription,
                metadata: metadata
            )
            throw error
        }
    }

    func setPendingTextReplacementRange(
        processIdentifier: pid_t,
        location: Int,
        length: Int
    ) {
        actionDriver.setPendingTextReplacementRange(
            processIdentifier: processIdentifier,
            location: location,
            length: length
        )
        recordActionEvent(
            name: "arm_text_replacement",
            status: "ok",
            metadata: [
                "target_pid": String(processIdentifier),
                "location": String(location),
                "length": String(length)
            ]
        )
    }

    private func ensureActionDriverEnabled() throws {
        guard isActionDriverEnabledProvider?() ?? true else {
            throw ActionExecutorError.actionDriverDisabled(actionDriverDisplayName)
        }
    }

    private func actionMetadata(
        targetApp: NSRunningApplication?,
        extra: [String: String]
    ) -> [String: String] {
        var metadata = extra
        if let targetApp {
            metadata["target_app"] = targetApp.localizedName ?? "unknown"
            metadata["target_bundle"] = targetApp.bundleIdentifier ?? "unknown"
            metadata["target_pid"] = String(targetApp.processIdentifier)
        }
        return metadata
    }

    private func pointMetadata(_ point: CGPoint) -> [String: String] {
        [
            "x": String(format: "%.1f", point.x),
            "y": String(format: "%.1f", point.y)
        ]
    }

    private func recordActionEvent(
        name: String,
        status: String,
        message: String? = nil,
        metadata: [String: String]
    ) {
        PipelineLogStore.shared.record(
            category: "action",
            name: name,
            status: status,
            message: message,
            metadata: metadata
        )
    }
}

@MainActor
final class CuaActionDriver: TipTourActionDriver {

    private let postActivationSettleSeconds: TimeInterval = 0.08
    private let postForegroundActivationSettleSeconds: TimeInterval = 0.35
    private var pendingTextReplacementRangeByProcessIdentifier: [pid_t: CFRange] = [:]

    // MARK: - Public API

    func click(
        atGlobalScreenPoint globalScreenPoint: CGPoint,
        activatingTargetApp targetApp: NSRunningApplication? = nil
    ) async throws {
        try RustCuaDriver.requireAuthorized()

        let targetApplication = try targetApplication(for: targetApp)
        try await activateTargetApplicationIfNeeded(targetApplication)

        let targetProcessIdentifier = targetApplication.processIdentifier
        let cuaScreenPoint = convertGlobalAppKitPointToCuaScreenPoint(globalScreenPoint)

        try RustCuaDriver.click(
            at: cuaScreenPoint,
            toPid: targetProcessIdentifier,
            button: .left,
            count: 1
        )
        print("[ActionExecutor] CUA clicked pid=\(targetProcessIdentifier) at \(cuaScreenPoint)")
        postUserInterfaceActionExecuted()
    }

    func rightClick(
        atGlobalScreenPoint globalScreenPoint: CGPoint,
        activatingTargetApp targetApp: NSRunningApplication? = nil
    ) async throws {
        try await click(
            atGlobalScreenPoint: globalScreenPoint,
            activatingTargetApp: targetApp,
            button: .right,
            count: 1
        )
    }

    func doubleClick(
        atGlobalScreenPoint globalScreenPoint: CGPoint,
        activatingTargetApp targetApp: NSRunningApplication? = nil
    ) async throws {
        try await click(
            atGlobalScreenPoint: globalScreenPoint,
            activatingTargetApp: targetApp,
            button: .left,
            count: 2
        )
    }

    func pressKeyboardShortcut(
        _ shortcutString: String,
        activatingTargetApp targetApp: NSRunningApplication? = nil
    ) async throws {
        try RustCuaDriver.requireAuthorized()

        let targetApplication = try targetApplication(for: targetApp)
        try await activateTargetApplicationIfNeeded(targetApplication)

        let targetProcessIdentifier = targetApplication.processIdentifier
        let hotkeyTokens = try normalizedHotkeyTokens(from: shortcutString)

        try RustCuaDriver.hotkey(hotkeyTokens, toPid: targetProcessIdentifier)
        postUserInterfaceActionExecuted()
    }

    func pressKey(
        _ keyName: String,
        activatingTargetApp targetApp: NSRunningApplication? = nil
    ) async throws {
        try RustCuaDriver.requireAuthorized()

        let targetApplication = try targetApplication(for: targetApp)
        try await activateTargetApplicationIfNeeded(targetApplication)
        let targetProcessIdentifier = targetApplication.processIdentifier

        if normalizeShortcutToken(keyName) == "delete",
           hasPendingTextReplacementRange(for: targetProcessIdentifier) {
            let focusedElement = try RustCuaDriver.focusedElement(pid: targetProcessIdentifier)
            try applyPendingTextReplacementRange(
                processIdentifier: targetProcessIdentifier,
                focusedElement: focusedElement
            )
        }

        let normalizedKeyName = normalizeShortcutToken(keyName)
        try RustCuaDriver.press(normalizedKeyName, toPid: targetProcessIdentifier)
        postUserInterfaceActionExecuted()
    }

    func typeText(
        _ text: String,
        activatingTargetApp targetApp: NSRunningApplication? = nil
    ) async throws {
        try RustCuaDriver.requireAuthorized()

        let targetApplication = try targetApplication(for: targetApp)
        try await activateTargetApplicationIfNeeded(targetApplication)

        let targetProcessIdentifier = targetApplication.processIdentifier

        if shouldTypeTextUsingPhysicalKeys(text, targetApplication: targetApplication) {
            try await typeTextUsingPhysicalKeys(text, pid: targetProcessIdentifier)
            print("[ActionExecutor] typed skill-directed modal input \"\(text)\" via physical key events on pid=\(targetProcessIdentifier)")
            postUserInterfaceActionExecuted()
            return
        }

        let hasArmedHighlightReplacementRange = hasPendingTextReplacementRange(
            for: targetProcessIdentifier
        )

        do {
            let focusedElement = try RustCuaDriver.focusedElement(pid: targetProcessIdentifier)
            if hasArmedHighlightReplacementRange {
                try applyPendingTextReplacementRange(
                    processIdentifier: targetProcessIdentifier,
                    focusedElement: focusedElement
                )
            }
            try RustCuaDriver.setAttribute(
                "AXSelectedText",
                on: focusedElement,
                value: text as CFString
            )
            print("[ActionExecutor] CUA inserted \(text.count) characters via AX on pid=\(targetProcessIdentifier)")
            postUserInterfaceActionExecuted()
        } catch {
            guard !hasArmedHighlightReplacementRange else {
                print("[ActionExecutor] refused key-event fallback because highlighted range could not be applied: \(error)")
                throw ActionExecutorError.highlightedTextRangeUnavailable
            }

            try await pasteTextUsingClipboard(
                text,
                toPid: targetProcessIdentifier
            )
            print("[ActionExecutor] CUA pasted \(text.count) characters via clipboard hotkey on pid=\(targetProcessIdentifier)")
            postUserInterfaceActionExecuted()
        }
    }

    func setFocusedValue(
        _ value: String,
        activatingTargetApp targetApp: NSRunningApplication? = nil
    ) async throws {
        try RustCuaDriver.requireAuthorized()

        let targetApplication = try targetApplication(for: targetApp)
        try await activateTargetApplicationIfNeeded(targetApplication)

        let targetProcessIdentifier = targetApplication.processIdentifier
        let focusedElement = try RustCuaDriver.focusedElement(pid: targetProcessIdentifier)

        if hasPendingTextReplacementRange(for: targetProcessIdentifier) {
            try applyPendingTextReplacementRange(
                processIdentifier: targetProcessIdentifier,
                focusedElement: focusedElement
            )
            try RustCuaDriver.setAttribute(
                "AXSelectedText",
                on: focusedElement,
                value: value as CFString
            )
            print("[ActionExecutor] CUA replaced highlighted text via setValue payload on pid=\(targetProcessIdentifier)")
            postUserInterfaceActionExecuted()
            return
        }

        try RustCuaDriver.setAttribute(
            "AXValue",
            on: focusedElement,
            value: value as CFString
        )
        print("[ActionExecutor] CUA set focused AXValue on pid=\(targetProcessIdentifier)")
        postUserInterfaceActionExecuted()
    }

    func scroll(
        direction: String,
        amount: Int = 3,
        by granularity: String = "line",
        activatingTargetApp targetApp: NSRunningApplication? = nil
    ) async throws {
        try RustCuaDriver.requireAuthorized()

        let targetApplication = try targetApplication(for: targetApp)
        try await activateTargetApplicationIfNeeded(targetApplication)

        guard let keyName = scrollKeyName(direction: direction, granularity: granularity) else {
            throw ActionExecutorError.invalidScrollDirection("\(direction)/\(granularity)")
        }

        let targetProcessIdentifier = targetApplication.processIdentifier
        let clampedAmount = max(1, min(amount, 50))
        for _ in 0..<clampedAmount {
            try RustCuaDriver.press(keyName, toPid: targetProcessIdentifier)
        }
        print("[ActionExecutor] CUA scrolled \(direction) via \(clampedAmount)x \(keyName) on pid=\(targetProcessIdentifier)")
        postUserInterfaceActionExecuted()
    }

    func openApplication(named applicationName: String) async throws {
        let launchedApplication = try await RustCuaDriver.launch(
            name: applicationName,
            additionalArguments: remoteDebuggingArgumentsIfChromiumBrowser(applicationName)
        )
        try await bringApplicationToForeground(launchedApplication)
        print("[ActionExecutor] CUA opened app \"\(applicationName)\" pid=\(launchedApplication.processIdentifier)")
        postUserInterfaceActionExecuted()
    }

    func openURL(_ rawURLString: String, preferredApplicationName: String? = nil) async throws {
        let url = normalizedURL(from: rawURLString)
        if let preferredApplicationName, !preferredApplicationName.isEmpty {
            let launchedApplication = try await RustCuaDriver.launch(
                name: preferredApplicationName,
                urls: [url],
                additionalArguments: remoteDebuggingArgumentsIfChromiumBrowser(preferredApplicationName)
            )
            try await bringApplicationToForeground(launchedApplication)
        } else {
            let launchedApplication = try await launchDefaultApplication(for: url)
            try await bringApplicationToForeground(launchedApplication)
        }

        if let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            try await Task.sleep(nanoseconds: 2_000_000_000)
        }

        print("[ActionExecutor] opened URL \(url.absoluteString)")
        postUserInterfaceActionExecuted()
    }

    func setPendingTextReplacementRange(
        processIdentifier: pid_t,
        location: Int,
        length: Int
    ) {
        guard location >= 0, length > 0 else { return }
        pendingTextReplacementRangeByProcessIdentifier[processIdentifier] = CFRange(
            location: location,
            length: length
        )
        print("[ActionExecutor] armed pending text replacement range pid=\(processIdentifier) location=\(location) length=\(length)")
    }

    private func click(
        atGlobalScreenPoint globalScreenPoint: CGPoint,
        activatingTargetApp targetApp: NSRunningApplication?,
        button: RustCuaDriver.Button,
        count: Int
    ) async throws {
        try RustCuaDriver.requireAuthorized()

        let targetApplication = try targetApplication(for: targetApp)
        try await activateTargetApplicationIfNeeded(targetApplication)

        let targetProcessIdentifier = targetApplication.processIdentifier
        let cuaScreenPoint = convertGlobalAppKitPointToCuaScreenPoint(globalScreenPoint)

        try RustCuaDriver.click(
            at: cuaScreenPoint,
            toPid: targetProcessIdentifier,
            button: button,
            count: count
        )
        print("[ActionExecutor] CUA \(button.rawValue)-clicked pid=\(targetProcessIdentifier) at \(cuaScreenPoint)")
        postUserInterfaceActionExecuted()
    }

    private func postUserInterfaceActionExecuted() {
        NotificationCenter.default.post(name: .tipTourUserInterfaceActionExecuted, object: nil)
    }

    // MARK: - Target App

    private func targetApplication(for targetApp: NSRunningApplication?) throws -> NSRunningApplication {
        if let targetApp {
            return targetApp
        }
        if let userTargetAppOverride = AccessibilityTreeResolver.userTargetAppOverride {
            return userTargetAppOverride
        }
        if let frontmostApplication = NSWorkspace.shared.frontmostApplication {
            return frontmostApplication
        }
        throw ActionExecutorError.targetAppUnavailable
    }

    private func activateTargetApplicationIfNeeded(_ targetApplication: NSRunningApplication) async throws {
        if !targetApplication.isActive {
            targetApplication.activate()
            try await Task.sleep(nanoseconds: UInt64(postActivationSettleSeconds * 1_000_000_000))
        }
    }

    private func bringApplicationToForeground(_ targetApplication: NSRunningApplication) async throws {
        targetApplication.unhide()
        targetApplication.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        try await Task.sleep(nanoseconds: UInt64(postForegroundActivationSettleSeconds * 1_000_000_000))
        raiseMainWindowIfPossible(for: targetApplication)
        try await Task.sleep(nanoseconds: UInt64(postActivationSettleSeconds * 1_000_000_000))
    }

    private func raiseMainWindowIfPossible(for targetApplication: NSRunningApplication) {
        let processIdentifier = targetApplication.processIdentifier
        guard processIdentifier > 0 else { return }

        let appElement = AXUIElementCreateApplication(processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, 0.2)

        if let focusedWindow = accessibilityWindowAttribute(
            "AXFocusedWindow",
            of: appElement
        ) {
            AXUIElementPerformAction(focusedWindow, kAXRaiseAction as CFString)
            return
        }

        var windowsRef: AnyObject?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let windows = windowsRef as? [AXUIElement],
              let firstWindow = windows.first else {
            return
        }

        AXUIElementPerformAction(firstWindow, kAXRaiseAction as CFString)
    }

    private func accessibilityWindowAttribute(
        _ attributeName: String,
        of element: AXUIElement
    ) -> AXUIElement? {
        var valueRef: AnyObject?
        guard AXUIElementCopyAttributeValue(element, attributeName as CFString, &valueRef) == .success,
              let valueRef else {
            return nil
        }
        return valueRef as! AXUIElement
    }

    private func hasPendingTextReplacementRange(for processIdentifier: pid_t) -> Bool {
        pendingTextReplacementRangeByProcessIdentifier[processIdentifier] != nil
    }

    private func applyPendingTextReplacementRange(
        processIdentifier: pid_t,
        focusedElement: AXUIElement
    ) throws {
        guard var pendingRange = pendingTextReplacementRangeByProcessIdentifier[processIdentifier] else {
            return
        }

        guard let selectedRangeValue = AXValueCreate(.cfRange, &pendingRange) else {
            throw ActionExecutorError.highlightedTextRangeUnavailable
        }

        try RustCuaDriver.setAttribute(
            "AXSelectedTextRange",
            on: focusedElement,
            value: selectedRangeValue
        )
        pendingTextReplacementRangeByProcessIdentifier.removeValue(forKey: processIdentifier)
        print("[ActionExecutor] applied pending text replacement range pid=\(processIdentifier) location=\(pendingRange.location) length=\(pendingRange.length)")
    }

    private func pasteTextUsingClipboard(
        _ text: String,
        toPid targetProcessIdentifier: pid_t
    ) async throws {
        let pasteboard = NSPasteboard.general
        let previousPasteboardItems = copyPasteboardItems(from: pasteboard)

        let stagedTextItem = NSPasteboardItem()
        stagedTextItem.setString(text, forType: .string)

        pasteboard.clearContents()
        pasteboard.writeObjects([stagedTextItem])

        do {
            try RustCuaDriver.hotkey(["cmd", "v"], toPid: targetProcessIdentifier)
            try await Task.sleep(nanoseconds: 150_000_000)
            restorePasteboard(pasteboard, items: previousPasteboardItems)
        } catch {
            restorePasteboard(pasteboard, items: previousPasteboardItems)
            throw error
        }
    }

    private func shouldTypeTextUsingPhysicalKeys(
        _ text: String,
        targetApplication: NSRunningApplication
    ) -> Bool {
        MarkdownAppSkillRegistry.shared
            .skill(for: targetApplication)?
            .shouldTypeUsingPhysicalKeys(text) == true
    }

    private func typeTextUsingPhysicalKeys(_ text: String, pid: pid_t) async throws {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for character in trimmedText {
            let keyName = String(character)
            try RustCuaDriver.press(keyName, toPid: pid)
            try await Task.sleep(nanoseconds: 35_000_000)
        }
    }

    private func copyPasteboardItems(from pasteboard: NSPasteboard) -> [NSPasteboardItem] {
        pasteboard.pasteboardItems?.map { pasteboardItem in
            let copiedPasteboardItem = NSPasteboardItem()
            for type in pasteboardItem.types {
                if let data = pasteboardItem.data(forType: type) {
                    copiedPasteboardItem.setData(data, forType: type)
                } else if let string = pasteboardItem.string(forType: type) {
                    copiedPasteboardItem.setString(string, forType: type)
                }
            }
            return copiedPasteboardItem
        } ?? []
    }

    private func restorePasteboard(
        _ pasteboard: NSPasteboard,
        items: [NSPasteboardItem]
    ) {
        pasteboard.clearContents()
        guard !items.isEmpty else { return }
        pasteboard.writeObjects(items)
    }

    private func normalizedURL(from rawURLString: String) -> URL {
        let trimmedURLString = rawURLString.trimmingCharacters(in: .whitespacesAndNewlines)

        if let url = URL(string: trimmedURLString), url.scheme != nil {
            return url
        }

        if trimmedURLString.hasPrefix("/") || trimmedURLString.hasPrefix("~") {
            let expandedPath = (trimmedURLString as NSString).expandingTildeInPath
            return URL(fileURLWithPath: expandedPath)
        }

        return URL(string: "https://\(trimmedURLString)") ?? URL(fileURLWithPath: trimmedURLString)
    }

    private func launchDefaultApplication(for url: URL) async throws -> NSRunningApplication {
        if let defaultApplicationURL = NSWorkspace.shared.urlForApplication(toOpen: url),
           let bundleIdentifier = Bundle(url: defaultApplicationURL)?.bundleIdentifier {
            return try await RustCuaDriver.launch(
                bundleId: bundleIdentifier,
                urls: [url],
                additionalArguments: remoteDebuggingArgumentsIfChromiumBrowser(bundleIdentifier)
            )
        }

        return try await RustCuaDriver.launch(
            name: "Safari",
            urls: [url]
        )
    }

    private func remoteDebuggingArgumentsIfChromiumBrowser(_ applicationNameOrBundleIdentifier: String) -> [String] {
        let normalized = applicationNameOrBundleIdentifier.lowercased()
        let isChromiumBrowser = normalized.contains("chrome")
            || normalized.contains("chromium")
            || normalized.contains("brave")
            || normalized.contains("edge")
            || normalized.contains("thebrowser")
            || normalized.contains("arc")

        guard isChromiumBrowser else { return [] }
        return ["--remote-debugging-port=9222"]
    }

    // MARK: - Coordinate Conversion

    /// TipTour stores global points in AppKit coordinates (bottom-left
    /// origin). CUA's pixel-addressed input primitives use screen points
    /// with a top-left origin.
    private func convertGlobalAppKitPointToCuaScreenPoint(_ globalAppKitPoint: CGPoint) -> CGPoint {
        guard let primaryScreen = NSScreen.screens.first(where: { $0.frame.origin == .zero })
            ?? NSScreen.main else {
            return globalAppKitPoint
        }
        return CGPoint(
            x: globalAppKitPoint.x,
            y: primaryScreen.frame.height - globalAppKitPoint.y
        )
    }

    // MARK: - Shortcut Parsing

    private func normalizedHotkeyTokens(from shortcutString: String) throws -> [String] {
        let rawTokens = shortcutString
            .split(whereSeparator: { $0 == "+" || $0 == "-" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard !rawTokens.isEmpty else {
            throw ActionExecutorError.unparseableKeyboardShortcut(shortcutString)
        }

        var modifierTokens: [String] = []
        var finalKeyToken: String?

        for rawToken in rawTokens {
            let normalizedToken = normalizeShortcutToken(rawToken)
            if Self.modifierTokens.contains(normalizedToken) {
                modifierTokens.append(normalizedToken)
            } else {
                guard finalKeyToken == nil else {
                    throw ActionExecutorError.unparseableKeyboardShortcut(shortcutString)
                }
                finalKeyToken = normalizedToken
            }
        }

        guard let finalKeyToken else {
            throw ActionExecutorError.unparseableKeyboardShortcut(shortcutString)
        }

        return modifierTokens + [finalKeyToken]
    }

    private func normalizeShortcutToken(_ token: String) -> String {
        let normalizedRawToken = token
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ".,;:"))
            .lowercased()

        switch normalizedRawToken {
        case "cmd", "command", "⌘":
            return "cmd"
        case "opt", "option", "alt", "⌥":
            return "option"
        case "ctrl", "control", "⌃":
            return "ctrl"
        case "shift", "⇧":
            return "shift"
        case "esc":
            return "escape"
        case "del", "backspace":
            return "delete"
        case "return":
            return "return"
        default:
            return normalizedRawToken
        }
    }

    private func scrollKeyName(direction: String, granularity: String) -> String? {
        let normalizedDirection = direction.lowercased()
        let normalizedGranularity = granularity.lowercased()
        switch (normalizedDirection, normalizedGranularity) {
        case ("up", "line"): return "up"
        case ("down", "line"): return "down"
        case ("left", "line"): return "left"
        case ("right", "line"): return "right"
        case ("up", "page"): return "pageup"
        case ("down", "page"): return "pagedown"
        case ("left", "page"): return "left"
        case ("right", "page"): return "right"
        default: return nil
        }
    }

    private static let modifierTokens: Set<String> = [
        "cmd",
        "command",
        "shift",
        "option",
        "alt",
        "ctrl",
        "control",
        "fn"
    ]
}
