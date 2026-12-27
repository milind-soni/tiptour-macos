#!/bin/bash
set -euo pipefail
if [[ $# -ne 1 ]]; then
    echo "Usage: $0 <Xcode products directory>" >&2
    exit 1
fi
products="$(cd "$1" && pwd)"
cd "$(dirname "$0")/.."
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/tiptour-transcription.XXXXXX")"
trap 'rm -rf "$test_dir"' EXIT
say -v Samantha -o "$test_dir/request.aiff" "Open the calendar and show me my meetings for tomorrow."
afconvert -f WAVE -d LEI16@16000 -c 1 "$test_dir/request.aiff" "$test_dir/request.wav"
cat > "$test_dir/Transcription.swift" <<'SWIFT'
import AVFoundation
import Foundation

@main struct Transcription {
    static func main() async throws {
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: CommandLine.arguments[1]))
        let weights = URL(fileURLWithPath: CommandLine.arguments[2])
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else {
            throw VoiceFailure("Invalid audio")
        }
        try file.read(into: buffer)
        let samples = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
        try await LocalSpeechEngine.shared.prepare(modelURL: weights)
        for _ in 1...2 {
            let duration = try await ContinuousClock().measure {
                let transcript = try await LocalSpeechEngine.shared.transcribe(samples: samples, modelURL: weights)
                print(transcript)
                guard transcript.lowercased().contains("calendar") else { throw VoiceFailure("Unexpected transcript") }
            }
            print("Decoding took", duration)
        }
    }
}
SWIFT
swiftc -parse-as-library -default-isolation MainActor -import-objc-header RustDriver/TipTourDriver.h \
    TipTour/Voice/{VoiceProvider,PCM16AudioConverter,LocalSpeech}.swift "$test_dir/Transcription.swift" \
    -L "$products" -ltiptour_driver -framework Accelerate -framework Metal -framework MetalKit \
    -framework Carbon -lc++ -lz -o "$test_dir/test"
"$test_dir/test" "$test_dir/request.wav" \
    "$products/TipTour.app/Contents/Resources/whisper-tiny-Q8_0.gguf"
