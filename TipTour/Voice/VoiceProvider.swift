import Foundation

nonisolated enum JevRoute: String, CaseIterable {
    case typeSafe
    case openRouter

    var title: String { self == .typeSafe ? "TypeSafe" : "OpenRouter" }
    var modelID: String { self == .typeSafe ? "jev-latest" : "typesafe/jev-1.14" }
    var keyName: String { self == .typeSafe ? "jevAPIKey" : "openRouterAPIKey" }
    var keyPageURL: URL? {
        URL(string: self == .typeSafe ? "https://console.typesafe.ai" : "https://openrouter.ai/settings/keys")
    }
    var endpoint: URL {
        URL(string: self == .typeSafe ? "https://api.typesafe.ai/v1/systemone" : "https://openrouter.ai/api/v1/decisions")!
    }
}

nonisolated struct VoiceFailure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
