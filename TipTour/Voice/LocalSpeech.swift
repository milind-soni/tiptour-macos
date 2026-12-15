import AVFoundation
import Foundation

// Only the native cancellation token is shared between the decoder and the caller.
nonisolated private final class SpeechJob: @unchecked Sendable {
    let handle: OpaquePointer

    init() throws {
        guard let handle = tiptour_speech_job() else { throw VoiceFailure("Couldn’t start transcription.") }
        self.handle = handle
    }

    deinit { tiptour_speech_release(handle) }
}

actor LocalSpeechEngine {
    static let shared = LocalSpeechEngine()

    func prepare() { tiptour_speech_prepare() }

    func transcribe(fileURL: URL, modelURL: URL, language: String) async throws -> String {
        let job = try SpeechJob()
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            let silence = VoiceFailure("No speech detected. Try again.")
            let file = try AVAudioFile(forReading: fileURL)
            let format = file.processingFormat
            guard format.sampleRate == 16_000, format.channelCount == 1, file.length > 0,
                  let capacity = AVAudioFrameCount(exactly: file.length),
                  let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else {
                throw silence
            }
            try file.read(into: buffer)
            guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { throw silence }
            try Task.checkCancellation()
            let result = withExtendedLifetime(buffer) {
                tiptour_transcribe(modelURL.path, language, samples, Int(buffer.frameLength), job.handle)
            }
            defer { if let result { tiptour_free(result) } }
            try Task.checkCancellation()
            guard let result else { throw VoiceFailure("Couldn’t transcribe. Try another speech model in Settings.") }
            let transcript = String(cString: result).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !transcript.isEmpty else { throw silence }
            return transcript
        } onCancel: {
            tiptour_speech_cancel(job.handle)
        }
    }
}

@MainActor
final class LocalVoiceRecording {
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
            Task { await LocalSpeechEngine.shared.prepare() }
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    var duration: TimeInterval { recorder.currentTime }

    var level: CGFloat {
        recorder.updateMeters()
        return CGFloat(pow(10, recorder.averagePower(forChannel: 0) / 20))
    }

    func finish(model: LocalSpeechModel) async throws -> String {
        recorder.stop()
        defer { discard() }
        return try await LocalSpeechEngine.shared.transcribe(fileURL: recorder.url, modelURL: model.fileURL, language: model.languageHint)
    }

    func discard() {
        if recorder.isRecording { recorder.stop() }
        try? FileManager.default.removeItem(at: directory)
    }
}
