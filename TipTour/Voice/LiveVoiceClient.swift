import Combine
import Foundation

final class LiveVoiceClient: @unchecked Sendable {

    // MARK: - Configuration

    let provider: VoiceProvider
    static let outputSampleRate: Double = 24_000

    // MARK: - State (protected by stateLock)

    private let stateLock = NSLock()
    private var webSocketTask: URLSessionWebSocketTask?
    private var receiveLoopTask: Task<Void, Never>?
    private var _isConnected: Bool = false
    private var _isSetupComplete: Bool = false

    /// True between an explicit `disconnect()` call and the next `connect()`.
    /// Used to distinguish "user closed" from "server died" inside the
    /// receive loop's error handler — the former should NOT fire the
    /// `.unexpectedDisconnect` event (we don't want to trigger a reconnect
    /// when the user just released push-to-talk).
    private var _wasIntentionallyDisconnected: Bool = false

    /// Periodic no-op ping that prevents Gemini Live's silent idle
    /// disconnect. Per Google's docs the server closes the socket after
    /// roughly 30 minutes of inactivity; we send a benign clientContent
    /// frame every 25 minutes to keep it warm. Cancelled on disconnect().
    private var keepAlivePingTask: Task<Void, Never>?

    /// Interval between keep-alive pings, in seconds. Pulled out of the
    /// Task so it's easy to find and tweak.
    private static let keepAlivePingInterval: TimeInterval = 25 * 60

    var isConnected: Bool {
        stateLock.withLock { _isConnected }
    }
    var isSetupComplete: Bool {
        stateLock.withLock { _isSetupComplete }
    }

    /// Callback invoked on every event received from the server.
    /// Dispatched to the main thread before firing so UI code can update safely.
    var onEvent: (@MainActor (LiveVoiceEvent) -> Void)?

    private let urlSession: URLSession

    init(provider: VoiceProvider) {
        self.provider = provider
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 0  // no overall timeout — conversations can be long
        self.urlSession = URLSession(configuration: configuration)
    }

    // MARK: - Connection Lifecycle

    /// Opens the WebSocket and sends the initial session config.
    /// Waits until the server responds with setupComplete before returning.
    /// Throws if connection or setup fails.
    func connect(apiKey: String, systemPrompt: String) async throws {
        guard !provider.selectsControls else { throw VoiceFailure("Choose a live voice provider.") }
        guard !isConnected else {
            print("[Voice] Already connected — ignoring connect()")
            return
        }

        try Task.checkCancellation()
        let endpoint = provider == .openAI
            ? "wss://api.openai.com/v1/realtime?model=\(provider.modelID)"
            : "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent"
        guard let url = URL(string: endpoint) else { throw VoiceFailure("Invalid voice endpoint.") }
        var request = URLRequest(url: url)
        if provider == .openAI {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        } else {
            request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        }
        let task = urlSession.webSocketTask(with: request)
        stateLock.withLock {
            webSocketTask = task
            _isConnected = true
            _isSetupComplete = false
            _wasIntentionallyDisconnected = false
        }
        var ready = false
        defer { if !ready { disconnect() } }
        task.resume()
        print("[Voice] WebSocket opened")

        // Start the receive loop so we can pick up the setupComplete event
        startReceiveLoop()

        let setupMessage = setupMessage(systemPrompt: systemPrompt)
        try await sendJSON(setupMessage)

        // Wait for setupComplete before allowing audio/image input.
        // The receive loop will flip isSetupComplete and fire the .setupComplete event.
        let setupDeadline = Date().addingTimeInterval(10)
        while !isSetupComplete {
            guard isConnected else { throw VoiceFailure("\(provider.title) disconnected. Check your API key and model access.") }
            if Date() > setupDeadline {
                disconnect()
                throw NSError(domain: "GeminiLive", code: -2,
                              userInfo: [NSLocalizedDescriptionKey: "Setup timeout — no setupComplete after 10s"])
            }
            try await Task.sleep(nanoseconds: 50_000_000) // 50ms
        }
        ready = true
    }

    func setupMessage(systemPrompt: String) -> [String: Any] {
        // Both providers share exactly the same action schema.
        let submitWorkflowPlanTool: [String: Any] = [
            "name": "submit_workflow_plan",
            "description": "Submit exactly one CUA action step for anything the user wants done on the computer: open an app, open a URL, click UI, press a shortcut, type text, edit highlighted/selected text, or scroll. Never submit a chained sequence; wait for the next screen/user turn before the next action.",
            "parameters": [
                "type": "object",
                "properties": [
                    "goal": [
                        "type": "string",
                        "description": "Short natural-language summary of what the user wants to accomplish."
                    ],
                    "app": [
                        "type": "string",
                        "description": "EXACT name of the foreground application visible in the screenshot — e.g. 'Blender', 'Xcode', 'GarageBand'. Used to target the right accessibility tree. Do NOT guess 'macOS' or 'unknown'."
                    ],
                    "steps": [
                        "type": "array",
                        "description": "Exactly one step. The step MUST be visible on the current screen unless it uses currentHighlight/currentSelection/focusedElement context.",
                        "minItems": 1,
                        "maxItems": 1,
                        "items": [
                            "type": "object",
                            "properties": [
                                "label": [
                                    "type": "string",
                                    "description": "For click: literal visible text of the element, or nearest label for an icon. For openApp: app name, e.g. 'Safari'. For openURL: URL/path, e.g. 'https://apple.com' or '/Users/me/Desktop'. For keyboardShortcut: combo. For type: target field label, e.g. 'Note body'."
                                ],
                                "type": [
                                    "type": "string",
                                    "description": "Action type. Omit for normal visible UI clicks.",
                                    "enum": [
                                        "click",
                                        "rightClick",
                                        "doubleClick",
                                        "openApp",
                                        "openURL",
                                        "keyboardShortcut",
                                        "pressKey",
                                        "type",
                                        "setValue",
                                        "scroll",
                                        "waitForState",
                                        "observe"
                                    ]
                                ],
                                "hint": [
                                    "type": "string",
                                    "description": "Short sentence describing this step — e.g. 'Open the File menu'."
                                ],
                                "value": [
                                    "type": "string",
                                    "description": "Value for setValue steps. For type steps, put the literal text to type here; use label only for the target field name."
                                ],
                                "direction": [
                                    "type": "string",
                                    "description": "Direction for scroll steps.",
                                    "enum": ["up", "down", "left", "right"]
                                ],
                                "amount": [
                                    "type": "integer",
                                    "description": "Repeat count for scroll steps. Keep small, usually 3-8.",
                                    "minimum": 1,
                                    "maximum": 50
                                ],
                                "by": [
                                    "type": "string",
                                    "description": "Scroll granularity.",
                                    "enum": ["line", "page"]
                                ],
                                "targetContext": [
                                    "type": "string",
                                    "description": "Optional grounding target for generic action steps. Use 'currentHighlight' when the user referred to the painted highlight/current highlighted area; use 'currentSelection' for a native selected text range; use 'focusedElement' for the active focused field; use 'visibleElement' for ordinary visible UI targets. This lets TipTour bind type/delete/setValue/click actions to the right app/window/element/range without relying on labels alone.",
                                    "enum": [
                                        "visibleElement",
                                        "currentHighlight",
                                        "currentSelection",
                                        "focusedElement"
                                    ]
                                ],
                                "point_2d": [
                                    "type": "array",
                                    "description": "Optional exact click/target point in normalized [y, x] form, each value in [0, 1000] relative to the current screenshot. Origin is top-left, y comes first. Prefer this for dense UI, tiny controls, Blender, games, canvas tools, and toolbar/menu targets.",
                                    "items": ["type": "integer"],
                                    "minItems": 2,
                                    "maxItems": 2
                                ],
                                "box_2d": [
                                    "type": "array",
                                    "description": "Optional bounding box for the element in normalized [y1, x1, y2, x2] form, each value in [0, 1000] relative to the current screenshot. Origin is top-left, y comes first. Useful as supporting context when labels are ambiguous; point_2d is preferred for the actual click target.",
                                    "items": ["type": "integer"],
                                    "minItems": 4,
                                    "maxItems": 4
                                ]
                            ],
                            "required": ["label"]
                        ]
                    ]
                ],
                "required": ["goal", "app", "steps"]
            ]
        ]

        let createNoteTool: [String: Any] = [
            "name": "create_note",
            "description": "Create and fill a new Apple Notes note from one spoken request. Use this when the user asks to make, create, write, or take a note in Notes and provides the note text. Do not split this into open Notes, Cmd+N, and type actions.",
            "parameters": [
                "type": "object",
                "properties": [
                    "title": [
                        "type": "string",
                        "description": "Optional short title for the note. If omitted, TipTour will use the first line of the body."
                    ],
                    "body": [
                        "type": "string",
                        "description": "The full note content to type into Apple Notes."
                    ]
                ],
                "required": ["body"]
            ]
        ]

        let tools = [submitWorkflowPlanTool, createNoteTool]
        let geminiSetup: [String: Any] = [
            "setup": [
                "model": "models/\(provider.modelID)",
                "generationConfig": [
                    "responseModalities": ["AUDIO"],
                    "speechConfig": [
                        "voiceConfig": [
                            "prebuiltVoiceConfig": [
                                "voiceName": "Kore"
                            ]
                        ]
                    ]
                ],
                "systemInstruction": [
                    "parts": [["text": systemPrompt]]
                ],
                // Enable server-side transcription of both sides of the conversation.
                "inputAudioTranscription": [:],
                "outputAudioTranscription": [:],
                "tools": [
                    ["functionDeclarations": tools]
                ]
            ]
        ]

        return provider == .openAI ? OpenAIRealtime.setup(instructions: systemPrompt, tools: tools) : geminiSetup
    }

    /// Closes the WebSocket and cleans up state. Marks the disconnect as
    /// intentional so the receive loop won't fire `.unexpectedDisconnect`
    /// on the way out.
    func disconnect() {
        let (capturedReceiveTask, capturedWebSocketTask, capturedKeepAliveTask) = stateLock.withLock {
            let taken = (receiveLoopTask, webSocketTask, keepAlivePingTask)
            receiveLoopTask = nil
            webSocketTask = nil
            keepAlivePingTask = nil
            _isConnected = false
            _isSetupComplete = false
            _wasIntentionallyDisconnected = true
            return taken
        }
        capturedReceiveTask?.cancel()
        capturedKeepAliveTask?.cancel()
        capturedWebSocketTask?.cancel(with: .normalClosure, reason: nil)
        print("[Voice] WebSocket closed")
    }

    // MARK: - Keep-Alive

    /// Spin up a long-running task that fires a no-op clientContent ping
    /// every `keepAlivePingInterval` seconds to keep Gemini's session
    /// from silently idle-disconnecting. The ping is an empty turn —
    /// the server accepts it without producing any audio response.
    /// Cancels itself the moment the WebSocket goes away.
    private func startKeepAlivePingLoop() {
        // Cancel any prior ping task before starting a new one — happens
        // on reconnects where setupComplete fires a second time.
        let priorTask = stateLock.withLock { keepAlivePingTask }
        priorTask?.cancel()

        let task = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(Self.keepAlivePingInterval * 1_000_000_000))
                if Task.isCancelled { return }
                // Skip the ping if we've drifted out of the connected state.
                guard self.isSetupComplete else { return }
                let pingMessage: [String: Any] = [
                    "clientContent": [
                        "turns": [
                            ["role": "user", "parts": [["text": ""]]]
                        ],
                        "turnComplete": false
                    ]
                ]
                do {
                    try await self.sendJSON(pingMessage)
                    print("[Voice] Sent keep-alive ping")
                } catch {
                    print("[Voice] Keep-alive ping failed: \(error.localizedDescription)")
                }
            }
        }
        stateLock.withLock { keepAlivePingTask = task }
    }

    // MARK: - Sending Data

    func sendAudioChunk(_ pcm16Data: Data) async throws {
        guard isSetupComplete else { return }
        let encoded = pcm16Data.base64EncodedString()
        if provider == .openAI {
            try await sendJSON(["type": "input_audio_buffer.append", "audio": encoded])
        } else {
            try await sendJSON(["realtimeInput": ["audio": ["data": encoded, "mimeType": "audio/pcm;rate=16000"]]])
        }
    }

    func sendUtterance(_ transcript: String) async throws {
        guard isSetupComplete else { throw VoiceFailure("The voice session disconnected.") }
        if provider == .openAI {
            try await sendJSON(OpenAIRealtime.userMessage(content: ["type": "input_text", "text": transcript]))
            try Task.checkCancellation()
            try await sendJSON(["type": "response.create"])
        } else {
            try await sendJSON(["realtimeInput": ["text": transcript]])
        }
    }

    /// Send a screenshot (JPEG data) so Gemini can see the user's screen.
    /// Per docs: max 1 frame per second, will be resized server-side.
    func sendScreenshot(_ jpegData: Data) async {
        guard isSetupComplete else { return }
        let base64Image = jpegData.base64EncodedString()
        if provider == .openAI {
            let item = OpenAIRealtime.userMessage(content: ["type": "input_image", "image_url": "data:image/jpeg;base64,\(base64Image)"])
            try? await sendJSON(item)
            return
        }
        let message: [String: Any] = [
            "realtimeInput": [
                "video": [
                    "data": base64Image,
                    "mimeType": "image/jpeg"
                ]
            ]
        ]
        try? await sendJSON(message)
    }

    /// Send a text message — useful for seeding context or asking without speaking.
    func sendText(_ text: String) {
        guard isSetupComplete else { return }
        if provider == .openAI {
            let context = OpenAIRealtime.userMessage(content: ["type": "input_text", "text": text])
            Task { try? await self.sendJSON(context) }
            return
        }
        let message: [String: Any] = [
            "realtimeInput": [
                "text": text
            ]
        ]
        Task {
            try? await self.sendJSON(message)
        }
    }

    /// How the model should handle the tool response relative to any
    /// audio it's currently speaking. Used only when the tool is
    /// declared `NON_BLOCKING`; sequential tools ignore it.
    enum ToolResponseScheduling: String {
        /// Cut current audio and speak the result immediately. Right for
        /// tools whose result the user is actively waiting on.
        case interrupt = "INTERRUPT"
        /// Wait for current audio (the conversational filler) to finish,
        /// then speak the result. Right for acknowledgment-style UX
        /// where you want the filler to land cleanly.
        case whenIdle = "WHEN_IDLE"
        /// Accept the result silently into context — don't speak. Right
        /// for background updates the model just needs to "know".
        case silent = "SILENT"
    }

    /// Reply to a tool call Gemini made. The model's turn is paused until
    /// this response arrives — it uses the result to continue narrating.
    /// The `response` dictionary is serialized as-is into the toolResponse
    /// envelope; keep it small and JSON-serializable.
    ///
    /// Pass a `scheduling` value for NON_BLOCKING tools so the post-tool
    /// narration queues correctly relative to any filler audio the model
    /// is currently speaking. Omit it for sequential tools.
    func sendToolResponse(
        id: String,
        name: String,
        response: [String: Any],
        scheduling: ToolResponseScheduling? = nil
    ) {
        guard isSetupComplete else { return }
        if provider == .openAI {
            Task {
                do {
                    try await sendJSON(OpenAIRealtime.toolResult(callID: id, response: response))
                    try await sendJSON(["type": "response.create"])
                } catch { dispatchEvent(.error(error)) }
            }
            return
        }
        var functionResponse: [String: Any] = [
            "id": id,
            "name": name,
            "response": response
        ]
        if let scheduling {
            functionResponse["scheduling"] = scheduling.rawValue
        }
        let message: [String: Any] = [
            "toolResponse": [
                "functionResponses": [functionResponse]
            ]
        ]
        Task {
            do { try await self.sendJSON(message) }
            catch { dispatchEvent(.error(error)) }
        }
    }

    // MARK: - WebSocket I/O

    private func sendJSON(_ message: [String: Any]) async throws {
        let task = stateLock.withLock { webSocketTask }
        guard let task else { throw VoiceFailure("Voice disconnected.") }
        let data = try JSONSerialization.data(withJSONObject: message)
        guard let jsonString = String(data: data, encoding: .utf8) else {
            throw NSError(domain: "GeminiLive", code: -3,
                          userInfo: [NSLocalizedDescriptionKey: "Failed to encode JSON as UTF-8"])
        }
        try await task.send(.string(jsonString))
    }

    private func startReceiveLoop() {
        let loopTask = Task { [weak self] in
            guard let self = self else { return }
            while !Task.isCancelled {
                let task = self.stateLock.withLock { self.webSocketTask }
                guard let task else { break }
                do {
                    let message = try await task.receive()
                    guard !Task.isCancelled else { return }
                    await self.handleIncomingMessage(message)
                } catch {
                    if !Task.isCancelled {
                        // Distinguish a user-initiated close from a
                        // server/network-initiated one. The former is
                        // expected (push-to-talk released, app quit) and
                        // shouldn't surface anything; the latter should
                        // give the session a chance to reconnect.
                        let wasIntentional = self.stateLock.withLock { self._wasIntentionallyDisconnected }
                        if wasIntentional {
                            print("[Voice] Receive loop ended after intentional disconnect")
                        } else {
                            print("[Voice] Unexpected disconnect: \(error.localizedDescription)")
                            self.dispatchEvent(.unexpectedDisconnect(error))
                            self.disconnect()
                        }
                    }
                    break
                }
            }
        }
        stateLock.withLock { receiveLoopTask = loopTask }
    }

    private func dispatchEvent(_ event: LiveVoiceEvent) {
        // Callers expect onEvent to fire on main — Gemini events often
        // drive SwiftUI state updates (isModelSpeaking, waveform, etc.).
        DispatchQueue.main.async { [weak self] in
            self?.onEvent?(event)
        }
    }

    private func handleIncomingMessage(_ message: URLSessionWebSocketTask.Message) async {
        // Gemini sends messages either as JSON text frames OR as binary JSON data.
        // Handle both formats.
        let rawData: Data
        switch message {
        case .data(let data):
            rawData = data
        case .string(let text):
            rawData = text.data(using: .utf8) ?? Data()
        @unknown default:
            return
        }

        guard let json = try? JSONSerialization.jsonObject(with: rawData) as? [String: Any] else {
            print("[Voice] Failed to parse message as JSON")
            return
        }

        if provider == .openAI {
            for event in OpenAIRealtime.events(for: json) {
                if case .setupComplete = event { stateLock.withLock { _isSetupComplete = true } }
                if case .error = event, !isSetupComplete { disconnect() }
                dispatchEvent(event)
            }
            return
        }
        if json["error"] != nil {
            if !isSetupComplete { disconnect() }
            dispatchEvent(.error(VoiceFailure("Gemini rejected the request. Check your key and model access.")))
            return
        }

        // 1. Setup complete — we're ready to send input
        if json["setupComplete"] != nil {
            stateLock.withLock { _isSetupComplete = true }
            print("[Voice] Setup complete")
            startKeepAlivePingLoop()
            dispatchEvent(.setupComplete)
            return
        }

        // 2. Server content — contains model turn audio, transcriptions, lifecycle flags
        if let serverContent = json["serverContent"] as? [String: Any] {
            handleServerContent(serverContent)
            return
        }

        // 3. Tool call — Gemini wants us to run the registered CUA plan tool.
        //    Its turn is paused until
        //    we reply via sendToolResponse.
        if let toolCall = json["toolCall"] as? [String: Any],
           let functionCalls = toolCall["functionCalls"] as? [[String: Any]] {
            for call in functionCalls {
                let id = (call["id"] as? String) ?? ""
                let name = (call["name"] as? String) ?? ""
                let args = (call["args"] as? [String: Any]) ?? [:]
                dispatchEvent(.toolCall(id: id, name: name, args: args))
            }
            return
        }

        // 4. goAway — server will disconnect soon, we should reconnect proactively
        if let goAway = json["goAway"] as? [String: Any] {
            print("[Voice] Server signaled goAway: \(goAway)")
            return
        }

        // 5. sessionResumptionUpdate — Gemini 3.1 Flash Live sends periodic
        // resume tokens we could use to reconnect after a drop. We're not
        // implementing resumption yet, so silently accept and ignore
        // instead of spamming "Unhandled message" logs every few seconds.
        if json["sessionResumptionUpdate"] != nil {
            return
        }

        // Unknown message shape — log and move on
        print("[Voice] Unhandled message: \(json.keys)")
    }

    private func handleServerContent(_ serverContent: [String: Any]) {
        // Audio chunks from the model's voice response — and, occasionally,
        // inline function calls that Gemini Live emits inside modelTurn.parts
        // instead of as a top-level toolCall envelope.
        if let modelTurn = serverContent["modelTurn"] as? [String: Any],
           let parts = modelTurn["parts"] as? [[String: Any]] {
            for part in parts {
                if let inlineData = part["inlineData"] as? [String: Any],
                   let mimeType = inlineData["mimeType"] as? String,
                   mimeType.hasPrefix("audio/pcm"),
                   let base64Audio = inlineData["data"] as? String,
                   let audioData = Data(base64Encoded: base64Audio) {
                    dispatchEvent(.audioChunk(audioData))
                }

                // Inline function call form — same payload as a toolCall, just
                // embedded in the model's turn. Gemini Live's docs aren't
                // fully consistent about which envelope it uses, so handle both.
                if let functionCall = part["functionCall"] as? [String: Any] {
                    let id = (functionCall["id"] as? String) ?? ""
                    let name = (functionCall["name"] as? String) ?? ""
                    let args = (functionCall["args"] as? [String: Any]) ?? [:]
                    dispatchEvent(.toolCall(id: id, name: name, args: args))
                }
            }
        }

        if let inputTranscription = serverContent["inputTranscription"] as? [String: Any],
           let text = inputTranscription["text"] as? String {
            dispatchEvent(.inputTranscript(text))
        }

        if let outputTranscription = serverContent["outputTranscription"] as? [String: Any],
           let text = outputTranscription["text"] as? String {
            dispatchEvent(.outputTranscript(text))
        }

        if let interrupted = serverContent["interrupted"] as? Bool, interrupted {
            dispatchEvent(.interrupted)
        }

        if let turnComplete = serverContent["turnComplete"] as? Bool, turnComplete {
            dispatchEvent(.turnComplete)
        }
    }
}

/// Minimal withLock helper — NSLocking gets this in Swift 5.9+ but we
/// define it here explicitly so the build doesn't depend on toolchain.
extension NSLocking {
    func withLock<R>(_ body: () throws -> R) rethrows -> R {
        self.lock()
        defer { self.unlock() }
        return try body()
    }
}
