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

    @Test func captureConvertsStereoToWhisperPCM() throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800))
        buffer.frameLength = 4800
        let channels = try #require(buffer.floatChannelData)
        for frame in 0..<4800 {
            channels[0][frame] = 0.4
            channels[1][frame] = 0.2
        }
        let converter = PCM16AudioConverter(targetSampleRate: 16_000)
        let data = try #require(converter.convertToPCM16Data(from: buffer))
        #expect(abs(data.count - 3200) < 200)
        #expect(data.contains { $0 != 0 })
    }

    private func sampleChoices() throws -> VoiceChoices {
        let button = VoiceChoices.Candidate(id: "local-private-id", label: "Save", source: "omniparser", box: [8, 12, 24, 60])
        return try VoiceChoices(transcript: "Click Save", candidates: [button, button])
    }

    @Test func jevUsesNamedChoicesAndSeparateKeysWithoutPixelsOrLocalIDs() throws {
        let choices = try sampleChoices()
        #expect(choices.options.count == 2)
        #expect(JevRoute.typeSafe.keyName == "jevAPIKey")
        #expect(JevRoute.typeSafe.keyName != JevRoute.openRouter.keyName)
        for route in JevRoute.allCases {
            let request = try JevDecision.request(for: choices, route: route, key: "test-key")
            #expect(request.url?.host == (route == .typeSafe ? "api.typesafe.ai" : "openrouter.ai"))
            #expect(request.url?.path == (route == .typeSafe ? "/v1/systemone" : "/api/v1/decisions"))
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-key")
            let body = try #require(request.httpBody)
            let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            #expect(Set(json.keys) == ["model", "state", "questions"])
            #expect(json["state"] as? String == "Click Save")
            #expect(json["model"] as? String == route.modelID)
            #expect(!String(decoding: body, as: UTF8.self).contains("local-private-id"))
            #expect(throws: VoiceFailure.self) { try JevDecision.request(for: choices, route: route, key: "") }
        }
    }

    @Test func jevOnlyAcceptsTheWinningListedControlAndKnownActions() throws {
        let choices = try sampleChoices()
        func resolve(_ choice: String, probabilities: [String: Double], action: String = "click") throws -> String {
            let data = try JSONSerialization.data(withJSONObject: ["answers": [
                "target": ["type": "choice", "choice": choice, "probabilities": probabilities],
                "action": ["type": "choice", "choice": action, "probabilities": [action: 1.0]]
            ]])
            return try choices.targetID(for: JevDecision.parse(data, choices: choices))
        }
        #expect(try resolve("item1", probabilities: ["item1": 0.51, "none": 0.49], action: "right_click") == "local-private-id")
        #expect(throws: VoiceFailure.self) { try resolve("item1", probabilities: ["item1": 0.5, "none": 0.5]) }
        #expect(throws: VoiceFailure.self) { try resolve("none", probabilities: ["none": 1]) }
        #expect(throws: VoiceFailure.self) { try resolve("alien", probabilities: ["alien": 1]) }
        #expect(throws: VoiceFailure.self) { try resolve("item1", probabilities: ["none": 0.8, "item1": 0.2]) }
        #expect(throws: VoiceFailure.self) { try resolve("item1", probabilities: ["item1": 1], action: "type") }
    }

    @Test func targetContinuityAllowsJitterButRejectsDifferentControls() {
        let bounds = CGRect(x: 100, y: 50, width: 60, height: 15)
        let original = ScreenTarget(label: "New Tab", source: "ocr", bounds: bounds)
        #expect(original.matches(ScreenTarget(label: "New Tab", source: "ocr", bounds: bounds.offsetBy(dx: 1, dy: -1))))
        #expect(!original.matches(ScreenTarget(label: "New Tab", source: "ocr", bounds: bounds.offsetBy(dx: 400, dy: 0))))
        #expect(!original.matches(ScreenTarget(label: "Close Tab", source: "ocr", bounds: bounds)))
        #expect(!original.matches(ScreenTarget(label: "New Tab", source: "omniparser", bounds: bounds)))
        #expect(!original.matches(ScreenTarget(label: "New Tab", source: "ocr", bounds: .zero)))
    }

    @Test func pauseStartsSpeculationButContinuedSpeechInvalidatesIt() {
        var utterance = Utterance()
        let quiet = [Float](repeating: 0, count: 1600)
        let speech = [Float](repeating: 0.06, count: 1600)
        for _ in 0..<100 { #expect(utterance.append(quiet) == .waiting) }
        #expect(utterance.samples.count <= 6400)
        #expect(utterance.append(speech) == .began)
        #expect(utterance.append(quiet) == .waiting)
        #expect(utterance.append(quiet) == .preview)
        #expect(utterance.append(speech) == .speaking)
        #expect(utterance.append(quiet) == .waiting)
        #expect(utterance.append(quiet) == .preview)
        #expect(utterance.append(quiet) == .waiting)
        #expect(utterance.append(quiet) == .submit)
    }

    @Test func shortNoisesDoNotTriggerCommands() {
        var utterance = Utterance()
        for _ in 0..<10 {
            #expect(utterance.append([Float](repeating: 0.2, count: 500)) == .waiting)
            #expect(utterance.append([Float](repeating: 0, count: 4800)) == .waiting)
        }
    }

    @Test func screenWritingAndFollowUpsStayLocal() {
        let note = ScreenNote(text: "Ready")
        #expect(VoiceCommand.parse("Write Ready on the screen.", note: nil) == .note(note))
        #expect(VoiceCommand.parse("Make that red and twice as big.", note: note) ==
                .note(ScreenNote(text: "Ready", ink: .red, scale: 2)))
        #expect(VoiceCommand.parse("Can you click that?", note: nil) == .clickPrevious)
        #expect(VoiceCommand.parse("Please stop listening.", note: nil) == .stop)
        #expect(VoiceCommand.parse("Clear that.", note: note) == .clear)
        #expect(VoiceCommand.parse("Can you hear me?", note: nil) == .note(ScreenNote(text: "Yes, I can hear you")))
        #expect(VoiceCommand.parse("Type Click Save.", note: nil) == .type("Click Save"))
        #expect(VoiceCommand.parse("Scroll down.", note: nil) == .scroll(up: false))
        #expect(VoiceCommand.parse("Stop listening.", note: nil) == .stop)
        #expect(VoiceCommand.parse("Click File.", note: note) == .select)
    }

    @Test func aModelCannotTurnGuidanceIntoAClick() {
        let decision = VoiceDecision(target: "item1", action: .click)
        #expect(decision.effectiveAction(transcript: "Show where to click", allowClicks: true) == .point)
        #expect(decision.effectiveAction(transcript: "Click File", allowClicks: false) == .point)
        #expect(decision.effectiveAction(transcript: "Circle File", allowClicks: true) == .circle)
        #expect(decision.effectiveAction(transcript: "Underline File", allowClicks: true) == .underline)
        #expect(decision.effectiveAction(transcript: "Click File", allowClicks: true) == .click)
    }

    @Test func detectorPrefersTightBoxesAndLeavesSharedContainersAlone() {
        let save = ScreenTarget(label: "Save", source: "ocr", bounds: CGRect(x: 10, y: 10, width: 28, height: 12))
        let cancel = ScreenTarget(label: "Cancel", source: "ocr", bounds: CGRect(x: 65, y: 10, width: 40, height: 12))
        let group = CGRect(x: 0, y: 0, width: 120, height: 32)
        let button = CGRect(x: 0, y: 0, width: 48, height: 32)
        let targets = NativeElementDetector.combine(icons: [group, button], text: [save, cancel])
        #expect(targets[0].bounds == button)
        #expect(targets[0].candidate(index: 0, size: CGSize(width: 240, height: 160)).box == [0, 0, 200, 200])
        #expect(targets[1].bounds == cancel.bounds)
        #expect(!targets[0].matches(cancel))
    }

    @Test func matchingLabelsSurviveThePromptLimit() throws {
        let candidates = (0...200).map { index in
            VoiceChoices.Candidate(id: String(index), label: index == 200 ? "Export" : "Item " + String(index),
                                   source: "ocr", box: [1, 2, 3, 4])
        }
        let choices = try VoiceChoices(transcript: "Click Export.", candidates: candidates)
        #expect(choices.targetIDs.count == 160)
        #expect(choices.targetIDs["item1"] == "200")
    }
}
