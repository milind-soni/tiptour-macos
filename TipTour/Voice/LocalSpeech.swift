import AVFoundation
import Foundation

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

    func prepare(modelURL: URL) throws {
        guard tiptour_speech_prepare(modelURL.path) else {
            throw VoiceFailure("Couldn’t load Whisper Tiny. Reinstall TipTour.")
        }
    }

    func transcribe(samples: [Float], modelURL: URL) async throws -> String {
        let job = try SpeechJob()
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            let result = tiptour_transcribe(modelURL.path, "en", samples, samples.count, job.handle)
            defer { if let result { tiptour_free(result) } }
            try Task.checkCancellation()
            guard let result else { throw VoiceFailure("Whisper couldn’t transcribe that.") }
            let transcript = String(cString: result).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !transcript.isEmpty else { throw VoiceFailure("I didn’t catch that. Try again.") }
            return transcript
        } onCancel: {
            tiptour_speech_cancel(job.handle)
        }
    }
}

@MainActor
final class LocalMicrophone {
    private let engine = AVAudioEngine()
    private var continuation: AsyncThrowingStream<[Float], Error>.Continuation?

    func start() throws -> AsyncThrowingStream<[Float], Error> {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else {
            throw VoiceFailure("Connect a microphone and try again.")
        }
        let (stream, continuation) = AsyncThrowingStream<[Float], Error>.makeStream(bufferingPolicy: .bufferingOldest(24))
        self.continuation = continuation
        input.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.microphoneTap(continuation))
        do {
            try engine.start()
            return stream
        } catch {
            stop()
            throw error
        }
    }

    // AVAudioEngine invokes the tap off the main actor. Never retain the borrowed input buffer.
    nonisolated private static func microphoneTap(
        _ continuation: AsyncThrowingStream<[Float], Error>.Continuation
    ) -> AVAudioNodeTapBlock {
        let converter = PCM16AudioConverter(targetSampleRate: 16_000)
        return { buffer, _ in
            guard let data = converter.convertToPCM16Data(from: buffer) else {
                continuation.finish(throwing: VoiceFailure("Couldn’t read the microphone."))
                return
            }
            let samples = data.withUnsafeBytes { bytes in
                bytes.bindMemory(to: Int16.self).map { Float($0) / 32768 }
            }
            if case .dropped = continuation.yield(samples) {
                continuation.finish(throwing: VoiceFailure("Microphone interrupted. Try again."))
            }
        }
    }

    func stop() {
        guard let continuation else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        continuation.finish()
        self.continuation = nil
    }
}
