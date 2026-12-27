import AppKit
import ApplicationServices

@MainActor
struct ActionExecutor {
    private let processIdentifier: pid_t
    private let display: CommandDisplay
    private let pointer: CGPoint
    private let originalWindow: AXUIElement?
    private let originalField: AXUIElement?
    private let originalRange: CFRange?

    init(display: CommandDisplay) {
        self.display = display
        processIdentifier = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        pointer = CGEvent(source: nil)?.location ?? .zero
        originalWindow = Self.focusedElement(processIdentifier, attribute: kAXFocusedWindowAttribute)
        originalField = Self.focusedField(processIdentifier)
        originalRange = originalField.flatMap(Self.selection)
    }

    func validate() throws {
        try display.validate()
        guard processIdentifier > 0, processIdentifier != ProcessInfo.processInfo.processIdentifier,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == processIdentifier,
              AXIsProcessTrusted(), tiptour_check_target(processIdentifier) else {
            throw VoiceFailure("The app changed or is protected. Try again.")
        }
    }

    private func requireInput(at point: CGPoint? = nil) throws {
        try validate()
        guard CompanionManager.inputEnabled, CompanionManager.autoClick else {
            throw VoiceFailure("Desktop actions are off. Enable actions and Auto-click in TipTour.")
        }
        if let originalWindow {
            guard let current = Self.focusedElement(processIdentifier, attribute: kAXFocusedWindowAttribute),
                  CFEqual(originalWindow, current) else { throw VoiceFailure("The active window changed.") }
        }
        guard let point else { return }
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.15)
        var element: AXUIElement?
        var owner: pid_t = 0
        guard display.desktopBounds.contains(point),
              AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &element) == .success,
              let element, AXUIElementGetPid(element, &owner) == .success, owner == processIdentifier else {
            throw VoiceFailure("That spot isn’t in the active app.")
        }
        try validate()
    }

    func click(_ action: VoiceDecision.Action, bounds: CGRect) throws {
        let point = CGPoint(x: display.desktopBounds.minX + bounds.midX, y: display.desktopBounds.minY + bounds.midY)
        try requireInput(at: point)
        guard [.click, .doubleClick, .rightClick].contains(action), CompanionManager.autoClick,
              tiptour_click(processIdentifier, point.x, point.y, action == .doubleClick ? 2 : 1, action == .rightClick) else {
            throw VoiceFailure("Click refused.")
        }
    }

    func scroll(up: Bool) throws {
        try requireInput(at: pointer)
        guard tiptour_scroll(processIdentifier, pointer.x, pointer.y, up) else { throw VoiceFailure("Scroll refused.") }
    }

    func type(_ text: String) throws {
        try requireInput()
        guard let originalField, let originalRange, originalRange.length == 0,
              let field = Self.focusedField(processIdentifier), CFEqual(field, originalField),
              let range = Self.selection(field), range.length == 0, range.location == originalRange.location else {
            throw VoiceFailure("Click in a text field and deselect any text first.")
        }
        try validate()
        guard !text.isEmpty, !text.contains("\0"), text.utf8.count <= 1024, tiptour_type(processIdentifier, text) else {
            throw VoiceFailure("Couldn’t type that text.")
        }
    }

    private static func focusedElement(_ processIdentifier: pid_t, attribute: String) -> AXUIElement? {
        guard processIdentifier > 0 else { return nil }
        let application = AXUIElementCreateApplication(processIdentifier)
        AXUIElementSetMessagingTimeout(application, 0.12)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, attribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private static func focusedField(_ processIdentifier: pid_t) -> AXUIElement? {
        guard let field = focusedElement(processIdentifier, attribute: kAXFocusedUIElementAttribute) else { return nil }
        AXUIElementSetMessagingTimeout(field, 0.12)
        var attributes: CFArray?
        let names = [kAXRoleAttribute, kAXSubroleAttribute, kAXEnabledAttribute] as CFArray
        guard AXUIElementCopyMultipleAttributeValues(field, names, [], &attributes) == .success,
              let values = attributes as? [Any], values.count == 3,
              let role = values[0] as? String, [kAXTextAreaRole, kAXTextFieldRole, kAXComboBoxRole].contains(role),
              values[1] as? String != kAXSecureTextFieldSubrole, values[2] as? Bool == true else { return nil }
        return field
    }

    private static func selection(_ field: AXUIElement) -> CFRange? {
        var value: CFTypeRef?
        var range = CFRange()
        guard AXUIElementCopyAttributeValue(field, kAXSelectedTextRangeAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID(),
              AXValueGetValue(value as! AXValue, .cfRange, &range), range.location >= 0 else { return nil }
        return range
    }
}
