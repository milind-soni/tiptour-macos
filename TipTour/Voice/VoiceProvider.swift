import Foundation

nonisolated enum VoiceProvider: String, CaseIterable, Identifiable {
    case gemini
    case openAI

    var id: String { rawValue }
    var title: String { self == .gemini ? "Gemini" : "OpenAI" }
    var modelID: String { self == .gemini ? "gemini-4-live" : "gpt-realtime-2.1" }
    var modelTitle: String { self == .gemini ? "Gemini 4 Live" : "GPT-Realtime 2.1" }
    var keyName: String { self == .gemini ? "geminiAPIKey" : "openAIAPIKey" }
    var inputSampleRate: Double { self == .gemini ? 16_000 : 24_000 }
    var keyPageURL: URL? {
        URL(string: self == .gemini ? "https://aistudio.google.com/apikey" : "https://platform.openai.com/api-keys")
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
