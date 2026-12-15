import AppKit
import ApplicationServices

nonisolated struct WindowBounds: Decodable, Equatable {
    let x: Double
    let y: Double
    let width: Double
    let height: Double
}

nonisolated struct WindowInfo: Decodable {
    let id: Int
    let pid: Int32
    let owner: String
    let name: String
    let bounds: WindowBounds
    let layer: Int
    let zIndex: Int

    enum CodingKeys: String, CodingKey {
        case id = "window_id"
        case owner = "app_name"
        case name = "title"
        case zIndex = "z_index"
        case pid, bounds, layer
    }
}

enum RustCuaDriver {
    enum Button: String { case left, right }

    static func visibleWindows() -> [WindowInfo] {
        guard let response = tiptour_windows() else { return [] }
        defer { tiptour_free(response) }
        let data = Data(bytes: response, count: strlen(response))
        return (try? JSONDecoder().decode([WindowInfo].self, from: data)) ?? []
    }

    nonisolated static func matchDOM(javascript: String) async throws -> Data {
        let result = try await Task.detached(priority: .userInitiated) {
            guard let response = tiptour_match_dom(javascript) else { throw URLError(.cannotConnectToHost) }
            defer { tiptour_free(response) }
            return Data(bytes: response, count: strlen(response))
        }.value
        try Task.checkCancellation()
        return result
    }

    static func requireAuthorized() throws {
        try Task.checkCancellation()
        guard AXIsProcessTrusted() else { throw ActionExecutorError.accessibilityRequired }
    }

    static func checkTarget(_ pid: pid_t) throws {
        try requireAuthorized()
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              tiptour_check_target(pid) else { throw ActionExecutorError.targetAppUnavailable }
    }

    static func click(at point: CGPoint, toPid pid: pid_t, button: Button, count: Int) throws {
        try checkTarget(pid)
        guard tiptour_click(pid, point.x, point.y, Int32(count), button == .right) else {
            throw ActionExecutorError.inputRejected
        }
    }

    static func press(_ key: String, toPid pid: pid_t) throws {
        try hotkey([key], toPid: pid)
    }

    static func hotkey(_ tokens: [String], toPid pid: pid_t) throws {
        try checkTarget(pid)
        guard let key = tokens.last, !key.isEmpty, !key.utf8.contains(0) else {
            throw ActionExecutorError.inputRejected
        }
        let modifierBits: [String: UInt8] = ["cmd": 1, "shift": 2, "option": 4, "ctrl": 8, "fn": 16]
        var mask: UInt8 = 0
        for token in tokens.dropLast() {
            guard let bit = modifierBits[token] else { throw ActionExecutorError.inputRejected }
            mask |= bit
        }
        guard tiptour_key(pid, key, mask) else { throw ActionExecutorError.inputRejected }
    }

    static func elementAt(_ point: CGPoint) throws -> AXUIElement {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.4)
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &element) == .success,
              let element else { throw ActionExecutorError.targetAppUnavailable }
        return element
    }

    static func stringAttribute(_ attribute: String, of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    static func screenBoundingRect(of element: AXUIElement) -> CGRect? {
        var values: CFArray?
        let attributes = [kAXPositionAttribute, kAXSizeAttribute] as CFArray
        guard AXUIElementCopyMultipleAttributeValues(element, attributes, [], &values) == .success,
              let components = values as? [AnyObject], components.count == 2,
              components.allSatisfy({ CFGetTypeID($0) == AXValueGetTypeID() }) else { return nil }
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(components[0] as! AXValue, .cgPoint, &origin),
              AXValueGetValue(components[1] as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    static func focusedElement(pid: pid_t) throws -> AXUIElement {
        try checkTarget(pid)
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, 0.4)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXFocusedUIElementAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            throw ActionExecutorError.targetAppUnavailable
        }
        return value as! AXUIElement
    }

    static func setAttribute(_ name: String, on element: AXUIElement, value: CFTypeRef) throws {
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success else { throw ActionExecutorError.targetAppUnavailable }
        try checkTarget(pid)
        guard AXUIElementSetAttributeValue(element, name as CFString, value) == .success else {
            throw ActionExecutorError.inputRejected
        }
    }

    static func launch(name: String? = nil, bundleId: String? = nil, urls: [URL] = [],
                       additionalArguments: [String] = []) async throws -> NSRunningApplication {
        try requireAuthorized()
        let workspace = NSWorkspace.shared
        let identifier = bundleId ?? name ?? ""
        let byName = name.flatMap { workspace.fullPath(forApplication: $0) }.map { URL(fileURLWithPath: $0) }
        guard let applicationURL = workspace.urlForApplication(withBundleIdentifier: identifier) ?? byName else {
            throw ActionExecutorError.targetAppUnavailable
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.arguments = additionalArguments
        if urls.isEmpty {
            return try await workspace.openApplication(at: applicationURL, configuration: configuration)
        }
        return try await workspace.open(urls, withApplicationAt: applicationURL, configuration: configuration)
    }
}
