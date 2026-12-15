import AVFoundation
import Foundation

nonisolated struct HexSpeechModel: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let installed: Bool?

    // Hex's model list requires a running app. File transcription also works offline.
    static let commonModels = [
        HexSpeechModel(id: "parakeet_unified_en", name: "Parakeet Unified English", installed: nil),
        HexSpeechModel(id: "parakeet_v3", name: "Parakeet v3", installed: nil),
        HexSpeechModel(id: "whisper_large_v3_turbo", name: "Whisper Large v3 Turbo", installed: nil)
    ]
}

nonisolated struct HexReply: Decodable {
    let status: String
    let models: [HexSpeechModel]?
    let text: String?
    let code: String?

    func transcript() throws -> String {
        if code == "no-speech" { throw VoiceFailure("No speech detected. Try again.") }
        guard status == "transcript", let transcript = text?.trimmingCharacters(in: .whitespacesAndNewlines),
              !transcript.isEmpty else {
            throw VoiceFailure("Hex couldn’t transcribe. Check the model download in Hex.")
        }
        return transcript
    }
}

nonisolated enum HexSpeech {
    static var executable: URL? {
        let paths = [
            "/Applications/Hex.app/Contents/MacOS/hex",
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/Hex.app/Contents/MacOS/hex").path,
            "/opt/homebrew/bin/hex", "/usr/local/bin/hex"
        ]
        return paths.first(where: FileManager.default.isExecutableFile(atPath:)).map { URL(fileURLWithPath: $0) }
    }

    static func listModels() async throws -> [HexSpeechModel] {
        let reply = try await run(arguments: ["model", "list", "--json"])
        guard let models = reply.models, !models.isEmpty else {
            throw VoiceFailure("Open Hex and refresh to see all speech models.")
        }
        return models
    }

    static func transcribe(fileURL: URL, modelID: String) async throws -> String {
        let reply = try await run(arguments: ["transcribe", fileURL.path, "--model", modelID, "--json"])
        return try reply.transcript()
    }

    private static func run(arguments: [String]) async throws -> HexReply {
        guard let executable else { throw VoiceFailure("Install Hex or choose Direct audio in Settings.") }
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let output = Pipe()
        process.standardOutput = output
        try Task.checkCancellation()
        try process.run()
        let timeout = Task {
            try await Task.sleep(for: .seconds(90))
            if process.isRunning { process.terminate() }
        }
        defer { timeout.cancel() }
        return try await withTaskCancellationHandler {
            let data = try await Task.detached {
                let data = try output.fileHandleForReading.readToEnd() ?? Data()
                process.waitUntilExit()
                return data
            }.value
            try Task.checkCancellation()
            guard let reply = try? JSONDecoder().decode(HexReply.self, from: data) else {
                throw VoiceFailure("Hex didn’t respond. Check that Hex supports file transcription.")
            }
            return reply
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }
}

@MainActor
final class HexVoiceRecording {
    private let directory: URL
    private let recorder: AVAudioRecorder

    init() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        directory = folder
        do {
            recorder = try AVAudioRecorder(url: folder.appendingPathComponent("speech.wav"), settings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000,
                AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false
            ])
            recorder.isMeteringEnabled = true
            guard recorder.record() else { throw VoiceFailure("Couldn’t start the microphone.") }
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    var level: CGFloat {
        recorder.updateMeters()
        return CGFloat(pow(10, recorder.averagePower(forChannel: 0) / 20))
    }

    func finish(modelID: String) async throws -> String {
        recorder.stop()
        defer { discard() }
        return try await HexSpeech.transcribe(fileURL: recorder.url, modelID: modelID)
    }

    func discard() {
        if recorder.isRecording { recorder.stop() }
        try? FileManager.default.removeItem(at: directory)
    }
}
