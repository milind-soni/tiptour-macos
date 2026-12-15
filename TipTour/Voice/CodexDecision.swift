import Foundation

nonisolated enum CodexDecision {
    static let signInHint = "Run codex login in Terminal and choose Sign in with ChatGPT."

    static func executable() throws -> URL {
        // Use the native executable directly so cancellation also stops an npm installation.
        #if arch(arm64)
        let package = "codex-darwin-arm64/vendor/aarch64-apple-darwin"
        #else
        let package = "codex-darwin-x64/vendor/x86_64-apple-darwin"
        #endif
        var paths = ["/Applications/Codex.app/Contents/Resources/codex"]
        for prefix in ["/opt/homebrew", "/usr/local"] {
            let vendor = "\(prefix)/lib/node_modules/@openai/codex/node_modules/@openai/\(package)"
            paths += ["\(vendor)/bin/codex", "\(vendor)/codex/codex", "\(prefix)/bin/codex"]
        }
        for path in paths {
            let candidate = URL(fileURLWithPath: path).resolvingSymlinksInPath()
            guard candidate.lastPathComponent == "codex",
                  FileManager.default.isExecutableFile(atPath: candidate.path),
                  trustedPath(candidate) else { continue }
            return candidate
        }
        throw VoiceFailure("Install the Codex CLI with Homebrew or npm, then sign in with ChatGPT.")
    }

    private static func trustedPath(_ url: URL) -> Bool {
        var current = url
        while current.path != "/" {
            guard let metadata = try? FileManager.default.attributesOfItem(atPath: current.path),
                  let owner = metadata[.ownerAccountID] as? NSNumber,
                  let permissions = metadata[.posixPermissions] as? NSNumber,
                  owner.uint32Value == 0 || owner.uint32Value == getuid(),
                  permissions.intValue & 0o002 == 0 else { return false }
            if permissions.intValue & 0o020 != 0, metadata[.groupOwnerAccountName] as? String != "admin" {
                return false
            }
            current.deleteLastPathComponent()
        }
        return true
    }

    static func checkLogin() async throws {
        let result = try await run(executable: executable(), arguments: ["login", "status"])
        guard signedInWithChatGPT(result) else { throw VoiceFailure(signInHint) }
    }

    static func signedInWithChatGPT(_ data: Data) -> Bool {
        String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline).contains {
            $0.trimmingCharacters(in: .whitespaces).lowercased() == "logged in using chatgpt"
        }
    }

    static let arguments = [
        "exec", "--ephemeral", "--ignore-user-config", "--ignore-rules", "--skip-git-repo-check",
        "--sandbox", "read-only", "--json", "--output-schema", "decision.json",
        "-c", "approval_policy=\"never\"", "-c", "web_search=\"disabled\"",
        "-c", "forced_login_method=\"chatgpt\"", "-c", "mcp_servers={}",
        "-c", "model_reasoning_effort=\"low\""
    ] + ["shell_tool", "unified_exec", "apps", "plugins", "hooks", "multi_agent", "multi_agent_v2",
         "memories", "browser_use", "browser_use_external", "computer_use", "in_app_browser",
         "image_generation", "view_image", "skill_mcp_dependency_install"].flatMap { ["--disable", $0] } + ["-"]

    static func choose(_ choices: VoiceChoices) async throws -> VoiceDecision {
        try await checkLogin()
        let schema = try JSONSerialization.data(withJSONObject: [
            "type": "object", "additionalProperties": false, "required": ["target", "action"],
            "properties": [
                "target": ["type": "string", "enum": Array(choices.options.keys)],
                "action": ["type": "string", "enum": Array(VoiceChoices.actions.keys)]
            ]
        ])
        let prompt = try JSONSerialization.data(withJSONObject: [
            "instructions": VoiceChoices.instruction + " Return only the target ID and action. Do not use tools.",
            "request": choices.transcript, "controls": choices.options, "actions": VoiceChoices.actions
        ])
        let output = try await run(executable: executable(), arguments: arguments, prompt: prompt, schema: schema)
        return try parse(output)
    }

    static func parse(_ output: Data) throws -> VoiceDecision {
        let invalid = VoiceFailure("ChatGPT didn’t return a single control. Try again.")
        var selection: VoiceDecision?
        var completed = false
        for line in output.split(separator: 10) {
            guard !completed, let event = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let type = event["type"] as? String else { throw invalid }
            switch type {
            case "thread.started", "turn.started": continue
            case "turn.completed": completed = true
            case "item.started", "item.updated", "item.completed":
                guard let item = event["item"] as? [String: Any] else { throw invalid }
                if item["type"] as? String == "reasoning" { continue }
                guard item["type"] as? String == "agent_message" else { throw invalid }
                if type == "item.completed" {
                    guard selection == nil, let text = item["text"] as? String,
                          let decision = try? JSONDecoder().decode(VoiceDecision.self, from: Data(text.utf8)) else {
                        throw invalid
                    }
                    selection = decision
                }
            default: throw invalid
            }
        }
        guard completed, let selection else { throw invalid }
        return selection
    }

    @concurrent private static func run(executable: URL, arguments: [String], prompt: Data? = nil,
                                        schema: Data? = nil) async throws -> Data {
        try Task.checkCancellation()
        let files = FileManager.default
        let directory = files.temporaryDirectory.appending(path: UUID().uuidString)
        try files.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: directory) }
        try schema?.write(to: directory.appending(path: "decision.json"))
        // Unlink open files immediately. No transcript in process arguments, logs or session history.
        func scratchFile(_ name: String) throws -> FileHandle {
            let location = directory.appending(path: name)
            guard files.createFile(atPath: location.path, contents: nil) else { throw VoiceFailure("Couldn’t start Codex.") }
            let handle = try FileHandle(forUpdating: location)
            try files.removeItem(at: location)
            return handle
        }
        let input = try scratchFile("input")
        let output = try scratchFile("output")
        defer { try? input.close(); try? output.close() }
        try input.write(contentsOf: prompt ?? Data())
        try input.seek(toOffset: 0)
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.environment = ["HOME": files.homeDirectoryForCurrentUser.path, "PATH": "/usr/bin:/bin",
                               "TMPDIR": directory.path, "TERM": "dumb"]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = prompt == nil ? output : FileHandle.nullDevice
        try process.run()
        defer { if process.isRunning { process.terminate() } }
        let deadline = ContinuousClock.now + .seconds(prompt == nil ? 5 : 35)
        while process.isRunning {
            try await Task.sleep(for: .milliseconds(50))
            guard ContinuousClock.now < deadline else { throw VoiceFailure("Codex timed out. Try again.") }
        }
        try Task.checkCancellation()
        guard process.terminationStatus == 0 else {
            throw VoiceFailure(prompt == nil ? signInHint : "Check your Codex version, ChatGPT sign-in and plan limits.")
        }
        try output.seek(toOffset: 0)
        return try output.read(upToCount: 1_048_576) ?? Data()
    }
}
