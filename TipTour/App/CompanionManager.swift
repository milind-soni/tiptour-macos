import AppKit
import AVFoundation
import Combine

@MainActor
final class CompanionManager: ObservableObject {
    @Published private(set) var active = false
    @Published private(set) var caption = "Listening"
    @Published private(set) var level: Float = 0
    @Published private(set) var note: ScreenNote?
    @Published private(set) var feedback: String?
    @Published private(set) var mark: ScreenMark?
    @Published var setupError: String?
    @Published private(set) var hasKey = false
    @Published private(set) var microphoneAllowed = false
    @Published private(set) var accessibilityAllowed = false
    @Published private(set) var captureAllowed = false
    @Published var contentAllowed = UserDefaults.standard.bool(forKey: "hasScreenContentPermission") {
        didSet {
            UserDefaults.standard.set(contentAllowed, forKey: "hasScreenContentPermission")
            if !contentAllowed { stopVoiceSession() }
        }
    }
    @Published var route = JevRoute(rawValue: UserDefaults.standard.string(forKey: "jevRoute") ?? "") ?? .typeSafe {
        didSet {
            stopVoiceSession()
            UserDefaults.standard.set(route.rawValue, forKey: "jevRoute")
            refreshKey()
        }
    }

    static var inputEnabled: Bool { UserDefaults.standard.bool(forKey: "isCuaActionDriverEnabled") }
    static var autoClick: Bool { UserDefaults.standard.bool(forKey: "isAutopilotEnabled") }
    var ready: Bool { hasKey && microphoneAllowed && accessibilityAllowed && captureAllowed && contentAllowed }
    var showSetup: (() -> Void)?
    var closeSetup: (() -> Void)?

    private let shortcut = GlobalPushToTalkShortcutMonitor()
    private var shortcutSubscription: AnyCancellable?
    private let panel = VoicePanelManager()
    private let microphone = LocalMicrophone()
    private var listening: Task<Void, Never>?
    private var command: Task<Void, Never>?
    private var liveCaption: Task<Void, Never>?
    private var nextCaptionSample = 16_000
    private var pointedControl: (target: ScreenTarget, executor: ActionExecutor)?
    private var decoding: Task<String, Error>?
    private var scan: Task<[ScreenTarget], Error>?
    private var dismissal: Task<Void, Never>?
    private var utterance = Utterance()
    private var executor: ActionExecutor?
    private var display: CommandDisplay?
    private var modelURL: URL?
    private var sessionKey = ""

    func start() {
        UserDefaults.standard.register(defaults: ["isCuaActionDriverEnabled": true, "isAutopilotEnabled": true])
        shortcutSubscription = shortcut.shortcutTransitionPublisher.sink { [weak self] transition in
            if transition == .pressed { self?.toggle() }
        }
        refreshKey()
        refreshPermissions()
        modelURL = Bundle.main.url(forResource: "whisper-tiny-Q8_0", withExtension: "gguf")
        if let modelURL {
            Task {
                try? await LocalSpeechEngine.shared.prepare(modelURL: modelURL)
                try? await NativeElementDetector.shared.warmUp()
            }
        }
        if !ready { showSetup?() }
    }

    func refreshPermissions() {
        microphoneAllowed = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        accessibilityAllowed = AXIsProcessTrusted()
        captureAllowed = CGPreflightScreenCaptureAccess()
        if accessibilityAllowed { shortcut.start() } else { shortcut.stop() }
        if !ready && active { stopVoiceSession() }
    }

    private func refreshKey() {
        setupError = nil
        hasKey = KeychainStore.get(forKey: route.keyName)?.isEmpty == false
    }

    func saveKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, KeychainStore.set(trimmed, forKey: route.keyName) else {
            setupError = "Couldn’t save the key in Keychain."
            return
        }
        refreshKey()
        if !hasKey { setupError = "Couldn’t read the saved key." }
    }

    func removeKey() {
        stopVoiceSession()
        guard KeychainStore.delete(forKey: route.keyName) else {
            setupError = "Couldn’t remove the key from Keychain."
            return
        }
        refreshKey()
    }

    func toggle() {
        if active {
            if utterance.speaking { submit() } else { stopVoiceSession() }
            return
        }
        refreshPermissions()
        guard ready, let key = KeychainStore.get(forKey: route.keyName), !key.isEmpty else {
            refreshKey()
            showSetup?()
            return
        }
        closeSetup?()
        do {
            guard modelURL != nil else { throw VoiceFailure("Whisper Tiny is missing. Reinstall TipTour.") }
            let display = try CommandDisplay()
            self.display = display
            sessionKey = key
            let frames = try microphone.start()
            active = true
            setupError = nil
            panel.show(companionManager: self, screen: display.screen)
            listening = Task { [weak self] in
                do {
                    for try await frame in frames {
                        try Task.checkCancellation()
                        // macOS can deliver much longer buffers than the requested tap size.
                        for offset in stride(from: 0, to: frame.count, by: 320) {
                            self?.receive(Array(frame[offset..<min(offset + 320, frame.count)]))
                        }
                    }
                } catch {
                    if !Task.isCancelled { self?.failSession(error) }
                }
            }
        } catch {
            failSession(error)
        }
    }

    private func failSession(_ error: Error) {
        stopVoiceSession()
        setupError = error.localizedDescription
        showSetup?()
    }

    func stopVoiceSession() {
        listening?.cancel()
        listening = nil
        microphone.stop()
        cancelCommand()
        pointedControl = nil
        sessionKey = ""
        utterance = Utterance()
        display = nil
        active = false
        level = 0
        note = nil
        caption = "Listening"
        panel.hide()
    }

    private func cancelCommand() {
        liveCaption?.cancel()
        liveCaption = nil
        nextCaptionSample = 16_000
        command?.cancel()
        command = nil
        decoding?.cancel()
        decoding = nil
        scan?.cancel()
        scan = nil
        executor = nil
        dismissal?.cancel()
        dismissal = nil
        feedback = nil
        mark = nil
    }

    private func receive(_ frame: [Float]) {
        guard active, let display else { return }
        let event = utterance.append(frame)
        if abs(level - utterance.level) > 0.003 { level = utterance.level }
        switch event {
        case .began:
            cancelCommand()
            caption = "Listening"
            scan = Task { try await display.scan() }
            executor = ActionExecutor(display: display)
        case .speaking:
            decoding?.cancel()
            decoding = nil
            if utterance.samples.count >= nextCaptionSample, let modelURL {
                nextCaptionSample = utterance.samples.count + 12_000
                liveCaption?.cancel()
                liveCaption = Task { [samples = utterance.samples] in
                    if let words = try? await LocalSpeechEngine.shared.transcribe(samples: samples, modelURL: modelURL),
                       !Task.isCancelled { caption = words }
                }
            }
        case .preview:
            liveCaption?.cancel()
            // Overlap local inference with the remaining pause. Resumed speech invalidates it.
            decoding = decode()
        case .submit:
            submit()
        case .tooLong:
            cancelCommand()
            pointedControl = nil
            caption = "Listening"
            utterance = Utterance()
            showFeedback("Try a shorter command.")
        case .waiting: break
        }
    }

    private func decode() -> Task<String, Error> {
        let samples = utterance.samples
        return Task { [modelURL] in
            guard let modelURL else { throw VoiceFailure("Missing Whisper Tiny.") }
            return try await LocalSpeechEngine.shared.transcribe(samples: samples, modelURL: modelURL)
        }
    }

    private func submit() {
        guard utterance.speaking, let executor, let display, let scan else { return }
        liveCaption?.cancel()
        let previousControl = pointedControl
        pointedControl = nil
        let transcription = decoding ?? decode()
        decoding = transcription
        utterance = Utterance()
        caption = "Working"
        command = Task {
            defer {
                scan.cancel()
                if !Task.isCancelled {
                    self.scan = nil
                    self.executor = nil
                    self.decoding = nil
                    caption = "Listening"
                }
            }
            do {
                let transcript = try await transcription.value
                try Task.checkCancellation()
                caption = transcript
                let intent = VoiceCommand.parse(transcript, note: note)
                if intent != .select { scan.cancel() }
                switch intent {
                case .stop: stopVoiceSession()
                case .clear: note = nil
                case .note(let message):
                    guard !message.text.isEmpty else { throw VoiceFailure("What should I write?") }
                    note = message
                case .type(let text):
                    try executor.type(text)
                    showFeedback("Typed “\(text)”")
                case .scroll(let up):
                    try executor.scroll(up: up)
                case .clickPrevious:
                    guard let previousControl else { throw VoiceFailure("Name the control to click.") }
                    try previousControl.executor.validate()
                    try executor.validate()
                    let action: VoiceDecision.Action = Self.inputEnabled && Self.autoClick ? .click : .point
                    try await perform(action, original: previousControl.target, executor: previousControl.executor, display: display)
                case .select:
                    try await select(transcript: transcript, executor: executor, display: display, scan: scan)
                }
            } catch {
                if !Task.isCancelled { showFeedback(error.localizedDescription) }
            }
        }
    }

    private func select(transcript: String, executor: ActionExecutor, display: CommandDisplay,
                        scan: Task<[ScreenTarget], Error>) async throws {
        let targets = try await scan.value
        try executor.validate()
        let choices = try VoiceChoices(transcript: transcript, candidates: targets.enumerated().map { index, target in
            target.candidate(index: index, size: display.frame.size)
        })
        let decision = try await JevDecision.choose(choices, route: route, key: sessionKey)
        try executor.validate()
        let identifier = try choices.targetID(for: decision)
        guard let index = Int(identifier), targets.indices.contains(index) else { throw VoiceFailure("Invalid control.") }
        let action = decision.effectiveAction(transcript: transcript, allowClicks: Self.inputEnabled && Self.autoClick)
        try await perform(action, original: targets[index], executor: executor, display: display)
    }

    private func perform(_ action: VoiceDecision.Action, original: ScreenTarget, executor: ActionExecutor,
                         display: CommandDisplay) async throws {
        let matches = try await display.scan().filter { $0.matches(original) }
        try executor.validate()
        guard matches.count == 1, let target = matches.first else { throw VoiceFailure("That control changed. Try again.") }
        switch action {
        case .circle, .underline, .point:
            pointedControl = (target, executor)
            mark = ScreenMark(target: target, action: action)
        case .click, .doubleClick, .rightClick:
            try executor.click(action, bounds: target.bounds)
            mark = ScreenMark(target: target, action: action)
            dismissAfter(.milliseconds(520))
        }
    }

    private func showFeedback(_ message: String) {
        feedback = message
        dismissAfter(.seconds(3))
    }

    private func dismissAfter(_ duration: Duration) {
        dismissal?.cancel()
        dismissal = Task {
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            feedback = nil
            mark = nil
        }
    }
}
