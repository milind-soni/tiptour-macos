#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/tiptour-voice-tests.XXXXXX")"
trap 'rm -rf "$test_dir"' EXIT
mkdir -p "$test_dir/Sources/VoiceCore" "$test_dir/Tests/VoiceCoreTests"
cat > "$test_dir/Package.swift" <<'SWIFT'
// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "VoiceCore", platforms: [.macOS(.v14)],
    targets: [.target(name: "VoiceCore"), .testTarget(name: "VoiceCoreTests", dependencies: ["VoiceCore"])],
    swiftLanguageModes: [.v5]
)
SWIFT
cp TipTour/Voice/{VoiceProvider,VoiceDecision,CodexDecision,OpenAIRealtime,LocalSpeechModel,SpeechModelStore,LiveVoiceClient,GeminiLiveAudioPlayer,PCM16AudioConverter}.swift \
   TipTour/Perception/{LocalTargetContinuity,LocalPerceptionTargetCache}.swift TipTour/Utilities/{PushToTalkShortcut,TipTourDefaults}.swift "$test_dir/Sources/VoiceCore/"
sed 's/@testable import TipTour/@testable import VoiceCore/' \
    TipTourTests/VoiceTests.swift > "$test_dir/Tests/VoiceCoreTests/VoiceTests.swift"
swift test --package-path "$test_dir"
