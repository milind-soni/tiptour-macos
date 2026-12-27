import Foundation

// Measure time in samples so UI and network stalls never count as pauses.
nonisolated struct Utterance {
    enum Event { case waiting, began, speaking, preview, submit, tooLong }
    private(set) var samples: [Float] = []
    private(set) var level: Float = 0
    private var voicedSamples = 0
    private var quietSamples = 0
    private var previewStarted = false
    private(set) var speaking = false

    mutating func append(_ frame: [Float]) -> Event {
        guard !frame.isEmpty else { return .waiting }
        level = sqrt(frame.reduce(0) { $0 + $1 * $1 } / Float(frame.count))
        samples.append(contentsOf: frame)
        if level >= 0.012 {
            quietSamples = 0
            voicedSamples += frame.count
            previewStarted = false
        } else {
            quietSamples += frame.count
        }
        if !speaking {
            if voicedSamples >= 1_280 {
                speaking = true
                return .began
            }
            if quietSamples > 3_200 { voicedSamples = 0 }
            // Retain a short lead-in so thresholding doesn't clip initial consonants.
            if samples.count > 6_400 { samples.removeFirst(samples.count - 6_400) }
            return .waiting
        }
        if samples.count >= 16_000 * 30 { return .tooLong }
        if quietSamples >= 6_400 { return .submit }
        if quietSamples >= 2_080, !previewStarted {
            previewStarted = true
            return .preview
        }
        return quietSamples == 0 ? .speaking : .waiting
    }
}

nonisolated struct ScreenNote: Equatable {
    enum Ink: String, CaseIterable { case white, red, blue, green, yellow, orange, purple, pink }
    let text: String
    var ink = Ink.white
    var scale: Double = 1
}

nonisolated enum VoiceCommand: Equatable {
    case stop, clear, note(ScreenNote), type(String), scroll(up: Bool), clickPrevious, select

    static func parse(_ transcript: String, note: ScreenNote?) -> Self {
        var trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        let introductions = ["please ", "can you ", "could you ", "would you "]
        while let prefix = introductions.first(where: { trimmed.lowercased().hasPrefix($0) }) {
            trimmed.removeFirst(prefix.count)
        }
        let words = trimmed.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let phrase = words.joined(separator: " ")
        switch phrase {
        case "stop", "stop listening", "cancel", "never mind", "nevermind": return .stop
        case "clear", "clear it", "clear that", "clear the screen", "clear the text", "clear the note",
             "erase that", "remove that", "get rid of that", "clear that text", "clear the drawing", "erase it": return .clear
        case "hear me", "hear me now", "are you listening":
            return .note(ScreenNote(text: "Yes, I can hear you"))
        case "click it", "click that", "now click it", "now click that", "click on it", "click on that":
            return .clickPrevious
        case "scroll up", "scroll down": return .scroll(up: words.last == "up")
        default: break
        }

        for prefix in ["write on the screen ", "write on screen ", "show the word ", "show the text ",
                       "write ", "display ", "type ", "dictate "] {
            guard trimmed.lowercased().hasPrefix(prefix) else { continue }
            var text = String(trimmed.dropFirst(prefix.count))
            if text.hasSuffix(".") { text.removeLast() }
            if prefix == "type " || prefix == "dictate " { return .type(text) }
            for suffix in [" on the screen", " on screen"] where text.lowercased().hasSuffix(suffix) {
                text.removeLast(suffix.count)
            }
            return .note(ScreenNote(text: text.trimmingCharacters(in: CharacterSet(charactersIn: " \"“”"))))
        }

        if var note, ["make", "change", "turn", "double", "triple"].contains(words.first ?? ""),
           words.contains(where: { ["it", "that", "text", "this", "note"].contains($0) }) {
            var understood = false
            if let ink = ScreenNote.Ink.allCases.first(where: { words.contains($0.rawValue) }) {
                note.ink = ink
                understood = true
            }
            if words.contains("smaller") || words.contains("half") {
                understood = true
                note.scale = max(0.65, note.scale / 2)
            } else if words.contains("triple") || phrase.contains("three times") || words.contains("3") {
                understood = true
                note.scale = min(4, note.scale * 3)
            } else if words.contains(where: { ["larger", "bigger", "double", "twice", "2"].contains($0) }) {
                understood = true
                note.scale = min(4, note.scale * 2)
            }
            if understood { return .note(note) }
        }
        return .select
    }
}
