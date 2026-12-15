#!/bin/bash
set -euo pipefail
if [[ $# -lt 1 ]]; then
    echo "Usage: $0 <Xcode products directory> [model_id=/path/to/weights ...]" >&2
    exit 1
fi
products="$(cd "$1" && pwd)"
shift
cd "$(dirname "$0")/.."
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/tiptour-transcription.XXXXXX")"
trap 'rm -rf "$test_dir"' EXIT
say -v Samantha -o "$test_dir/request.aiff" "Open the calendar and show me my meetings for tomorrow."
afconvert -f WAVE -d LEI16@16000 -c 1 "$test_dir/request.aiff" "$test_dir/request.wav"
cat > "$test_dir/Transcription.swift" <<'SWIFT'
import Foundation

@main struct Transcription {
    static func main() async throws {
        let recording = URL(fileURLWithPath: CommandLine.arguments[1])
        await LocalSpeechEngine.shared.prepare()
        for argument in CommandLine.arguments.dropFirst(2) {
            let pair = argument.split(separator: "=", maxSplits: 1)
            guard pair.count == 2, let model = LocalSpeechModel.catalog.first(where: { $0.id == pair[0] }) else {
                throw VoiceFailure("Expected a catalog ID and file path joined by =")
            }
            let weights = URL(fileURLWithPath: String(pair[1]))
            try model.verify(at: weights)
            let transcript = try await LocalSpeechEngine.shared.transcribe(
                fileURL: recording, modelURL: weights, language: model.languageHint
            )
            print(model.name, transcript)
            guard transcript.lowercased().contains("calendar") else { throw VoiceFailure("Unexpected transcript") }
        }
    }
}
SWIFT
swiftc -parse-as-library -default-isolation MainActor -import-objc-header RustDriver/TipTourDriver.h \
    TipTour/Voice/{VoiceProvider,LocalSpeechModel,LocalSpeech}.swift "$test_dir/Transcription.swift" \
    -L "$products" -ltiptour_driver -framework Accelerate -framework Metal -framework MetalKit \
    -framework Carbon -lc++ -lz -o "$test_dir/test"
"$test_dir/test" "$test_dir/request.wav" \
    "whisper_tiny=$products/TipTour.app/Contents/Resources/whisper-tiny-Q8_0.gguf" "$@"
