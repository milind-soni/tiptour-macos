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

nonisolated enum VoiceProvider: String, CaseIterable, Identifiable {
    case gemini
    case openAI
    case jev
    case chatGPT

    var id: String { rawValue }
    var selectsControls: Bool { self == .jev || self == .chatGPT }
    var title: String {
        switch self {
        case .gemini: "Gemini"
        case .openAI: "OpenAI"
        case .jev: "JEV"
        case .chatGPT: "ChatGPT"
        }
    }
    var modelID: String {
        switch self {
        case .gemini: "gemini-4-live"
        case .openAI: "gpt-realtime-2.1"
        case .jev: JevRoute.typeSafe.modelID
        case .chatGPT: "codex"
        }
    }
    var modelTitle: String {
        switch self {
        case .gemini: "Gemini 4 Live"
        case .openAI: "GPT-Realtime 2.1"
        case .jev: "JEV"
        case .chatGPT: "ChatGPT via Codex"
        }
    }
    var keyName: String {
        switch self {
        case .gemini: "geminiAPIKey"
        case .openAI: "openAIAPIKey"
        case .jev: JevRoute.typeSafe.keyName
        case .chatGPT: ""
        }
    }
    var inputSampleRate: Double { self == .openAI ? 24_000 : 16_000 }
    var keyPageURL: URL? {
        switch self {
        case .gemini: URL(string: "https://aistudio.google.com/apikey")
        case .openAI: URL(string: "https://platform.openai.com/api-keys")
        case .jev: JevRoute.typeSafe.keyPageURL
        case .chatGPT: nil
        }
    }

    func speechInput(_ selected: LocalSpeechModel?) -> LocalSpeechModel? {
        selectsControls ? selected ?? .bundled : selected
    }
}

nonisolated struct VoiceFailure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

nonisolated enum LiveVoiceEvent {
    case setupComplete
    case speechStarted
    case speechEnded
    case audioChunk(Data)
    case inputTranscript(String)
    case outputTranscript(String)
    case turnComplete
    case interrupted
    case toolCall(id: String, name: String, args: [String: Any])
    case unexpectedDisconnect(Error)
    case error(Error)
}
