import AppKit
import AVFoundation
import Testing
@testable import TipTour

@MainActor
struct VoiceTests {
    @Test func shortcutFiresOncePerPress() {
        let chord: NSEvent.ModifierFlags = [.control, .option]
        func transition(_ flags: NSEvent.ModifierFlags, alreadyPressed: Bool = false) -> PushToTalkShortcut.ShortcutTransition {
            PushToTalkShortcut.shortcutTransition(for: .flagsChanged, keyCode: 58,
                modifierFlagsRawValue: UInt64(flags.rawValue), wasShortcutPreviouslyPressed: alreadyPressed)
        }
        #expect(transition(.control) == .none)
        #expect(transition(chord) == .pressed)
        #expect(transition(chord, alreadyPressed: true) == .none)
        #expect(transition(.option, alreadyPressed: true) == .released)
        #expect(transition(chord.union(.command)) == .none)
        #expect(transition(chord.union(.shift)) == .none)
    }

    @Test func providersUseTheSameBoundedTools() throws {
        for provider in VoiceProvider.allCases {
            let settings = LiveVoiceClient(provider: provider).setupMessage(systemPrompt: "Test instructions")
            #expect(JSONSerialization.isValidJSONObject(settings))
            let tools: [[String: Any]]
            if provider == .gemini {
                let setup = try #require(settings["setup"] as? [String: Any])
                #expect(setup["model"] as? String == "models/gemini-4-live")
                let declarations = try #require(setup["tools"] as? [[String: Any]])
                tools = try #require(declarations.first?["functionDeclarations"] as? [[String: Any]])
            } else {
                #expect(provider.modelID == "gpt-realtime-2.1")
                #expect(settings["type"] as? String == "session.update")
                let session = try #require(settings["session"] as? [String: Any])
                #expect(session["instructions"] as? String == "Test instructions")
                tools = try #require(session["tools"] as? [[String: Any]])
                #expect(tools.allSatisfy { $0["type"] as? String == "function" })
            }
            #expect(tools.compactMap { $0["name"] as? String } == ["submit_workflow_plan", "create_note"])
            let parameters = try #require(tools.first?["parameters"] as? [String: Any])
            let properties = try #require(parameters["properties"] as? [String: Any])
            let steps = try #require(properties["steps"] as? [String: Any])
            #expect(steps["maxItems"] as? Int == 1)
        }
    }

    @Test func captureConvertsStereoToProviderPCM() throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800))
        buffer.frameLength = 4800
        let channels = try #require(buffer.floatChannelData)
        for frame in 0..<4800 {
            channels[0][frame] = 0.4
            channels[1][frame] = 0.2
        }
        for provider in VoiceProvider.allCases {
            let converter = BuddyPCM16AudioConverter(targetSampleRate: provider.inputSampleRate)
            let data = try #require(converter.convertToPCM16Data(from: buffer))
            let expectedBytes = provider == .gemini ? 3200 : 4800
            #expect(abs(data.count - expectedBytes) < 200)
            #expect(data.contains { $0 != 0 })
        }
    }

    @Test func playsProviderAudioThroughOfflineEngine() throws {
        let engine = AVAudioEngine()
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 1024)
        let player = GeminiLiveAudioPlayer()
        player.attach(to: engine)
        try engine.start()
        defer { player.detach(); engine.stop() }
        player.startPlaying()
        let samples = [Int16](repeating: 2_000, count: 2_400)
        player.enqueueAudioChunk(samples.withUnsafeBytes { Data($0) })
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024))
        #expect(try engine.renderOffline(1024, to: buffer) == .success)
        let channel = try #require(buffer.floatChannelData?[0])
        #expect(abs(channel[512]) > 0.01)
    }

    @Test func onlyOneCompletedFunctionCanRun() throws {
        let call = ["type": "function_call", "name": "create_note", "arguments": #"{"body":"Hi"}"#, "call_id": "call-1"]
        func parse(_ calls: [[String: String]], status: String = "completed") -> [LiveVoiceEvent] {
            OpenAIRealtime.events(for: ["type": "response.done", "response": ["status": status, "output": calls]])
        }
        guard case .toolCall(let identifier, let name, let arguments) = parse([call]).first else {
            Issue.record("Expected one completed tool call")
            return
        }
        #expect(identifier == "call-1")
        #expect(name == "create_note")
        #expect(arguments["body"] as? String == "Hi")
        let reply = try OpenAIRealtime.toolResult(callID: identifier, response: ["ok": true])
        let item = try #require(reply["item"] as? [String: String])
        #expect(item["call_id"] == identifier)
        #expect(item["type"] == "function_call_output")
        var malformed = call
        malformed["arguments"] = "{"
        for response in [parse([call, call]), parse([malformed]), parse([call], status: "failed")] {
            guard case .error = response.first else { Issue.record("Invalid call accepted"); continue }
        }
        guard case .interrupted = parse([call], status: "cancelled").first else {
            Issue.record("Cancelled call accepted")
            return
        }
        #expect(OpenAIRealtime.events(for: ["type": "response.function_call_arguments.delta"]).isEmpty)
    }

    @Test func openAIStreamsSpeechAndPlayback() {
        let speech = OpenAIRealtime.events(for: ["type": "input_audio_buffer.speech_started"])
        let payload = Data([1, 2, 3, 4])
        let audio = OpenAIRealtime.events(for: ["type": "response.output_audio.delta", "delta": payload.base64EncodedString()])
        guard case .speechStarted = speech.first, case .audioChunk(let decoded) = audio.first else {
            Issue.record("Unexpected audio event")
            return
        }
        #expect(payload == decoded)
    }

    @Test func localSpeechCatalogUsesUniquePathsAndPinnedWeights() {
        let catalog = LocalSpeechModel.catalog
        #expect(catalog.filter(\.isBundled) == [.bundled])
        #expect(Set(catalog.map(\.id)).count == catalog.count)
        #expect(Set(catalog.map(\.fileURL)).count == catalog.count)
        #expect(catalog.contains { $0.id == "parakeet_v3" })
        #expect(catalog.contains { $0.id == "whisper_large_v3_turbo" })
        for model in catalog {
            #expect(model.downloadURL.host == "huggingface.co")
            #expect(model.downloadURL.path.hasSuffix("/resolve/\(model.revision)/\(model.filename)"))
            #expect(model.revision.count == 40 && model.revision.allSatisfy(\.isHexDigit))
            #expect(model.sha256.count == 64 && model.sha256.allSatisfy(\.isHexDigit))
            #expect(model.byteCount > 0)
        }
    }

    @Test func localSpeechModelRejectsTruncatedAndCorruptDownloads() throws {
        let model = LocalSpeechModel(id: "fixture", name: "Fixture", filename: "test.gguf",
            repository: "fixture", revision: "test", byteCount: 3,
            sha256: "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        let location = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: location) }
        try Data("abc".utf8).write(to: location)
        try model.verify(at: location)
        for invalid in ["ab", "abd"] {
            try Data(invalid.utf8).write(to: location)
            #expect(throws: VoiceFailure.self) { try model.verify(at: location) }
        }
    }

    @Test func migrationKeepsLocalAudioLocal() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(TipTourDefaults.loadSpeechModel(from: defaults) == nil)
        defaults.set(Data(#"{"id":"parakeet_v3","name":"Old title"}"#.utf8), forKey: "hexSpeechModel")
        #expect(TipTourDefaults.loadSpeechModel(from: defaults)?.id == "parakeet_v3")
        #expect(defaults.string(forKey: "localSpeechModelID") == "parakeet_v3")
        #expect(defaults.data(forKey: "hexSpeechModel") == nil)
        defaults.set("unknown-id", forKey: "localSpeechModelID")
        #expect(TipTourDefaults.loadSpeechModel(from: defaults) == .bundled)
    }

    @Test func targetContinuityAllowsJitterButRejectsDifferentControls() {
        func matches(_ box: [Double], label: String = "New Tab", source: String = "ocr",
                     display: [Double] = [0, 0, 1512, 982]) -> Bool {
            LocalTargetContinuity.matches(label: label, source: source, box: box, display: display,
                previousLabel: "New Tab", previousSource: "ocr", previousBox: [100, 50, 160, 65],
                previousDisplay: [0, 0, 1512, 982])
        }
        #expect(matches([101, 49, 161, 66]))
        #expect(!matches([500, 50, 560, 65]))
        #expect(!matches([100, 50, 160, 65], label: "Close Tab"))
        #expect(!matches([100, 50, 160, 65], display: [1512, 0, 1512, 982]))
        #expect(!matches([100, 50, 160, 65], source: "yolo"))
        #expect(!matches([100, 50]))
    }
}
