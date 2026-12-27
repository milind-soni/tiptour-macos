# TipTour

TipTour is a voice-only macOS menu bar app. Press **Control + Option** to start listening on the display under the pointer. Speak one short command at a time. TipTour stays open for follow-ups until you press **Escape**, click **Stop**, or say “Stop listening.”

<p align="center">
  <img src="docs/voice.png" alt="The listening indicator and a black on-screen note reading Yes, I can hear you" width="420" />
</p>

## Try it

| Say | Result |
| --- | --- |
| “Write Ready on the screen” | A click-through note appears below the listening indicator. |
| “Make that red and twice as big” | The last note changes color and size. |
| “Clear that” | The note and annotation disappear. |
| “Where is Save?” or “Circle Save” | A mark appears over the visible label. |
| “Click it” | TipTour checks the last marked control again before clicking. |
| “Click File” or “Right-click Downloads” | JEV chooses one visible control in the active app. |
| “Scroll down” | The active app scrolls under your pointer. |
| “Type See you tomorrow” | TipTour types the words into a focused, nonsecure text field with no selection. |

Pause for about 400 ms to submit. Pressing **Control + Option** during speech submits immediately. Pressing it between commands ends the session. Speaking again cancels a pending decision. An action already delivered cannot be undone by stopping.

TipTour works with short English commands. It can show dictated text, change a note, and mark labeled controls. It does not generate prose, interpret unlabeled icons, or carry out a multistep plan from a single request.

## Set up

Open TipTour in the menu bar. Save a JEV key for [TypeSafe](https://console.typesafe.ai) or [OpenRouter](https://openrouter.ai/settings/keys). Both routes use JEV and store their keys separately in macOS Keychain. Grant Microphone, Accessibility and Screen Recording, then enable **Allow screen content**. macOS may require restarting TipTour after permission changes.

Disable **Auto-click** for guidance only. Disable **Allow desktop actions** to block all input. The application, display, target geometry and input permissions are checked before clicks. Dictation uses PID-scoped input without changing the clipboard.

Whisper Tiny transcribes in memory. During speech, TipTour takes a still of the selected display, excluding its own windows. The [OmniParser v2 icon detector](https://huggingface.co/microsoft/OmniParser-v2.0) and Apple Vision OCR run locally. JEV receives the request text and a bounded list of screen labels and positions for control selection. These labels can contain sensitive information. Microphone audio and screenshots stay on your Mac. Explicit note, scroll and dictation commands run locally. JEV requires internet access and may incur charges.

## Build and test

Use macOS 14.2+, Xcode, CMake and Rust 1.97.1 via rustup. Select your signing team in Xcode. Universal builds require both `aarch64-apple-darwin` and `x86_64-apple-darwin` Rust targets.

```sh
xcodebuild -project tiptour-macos.xcodeproj -scheme tiptour-macos -configuration Debug build
scripts/test-voice.sh
DYLD_FALLBACK_LIBRARY_PATH=/usr/lib/swift cargo test --locked --manifest-path RustDriver/Cargo.toml
scripts/test-local-speech.sh /path/to/Build/Products/Debug
```

The first build verifies the [CUA 0.76.3 source](https://github.com/trycua/cua/releases/tag/cua-driver-rs-v0.76.3) and [Whisper Tiny weights](https://huggingface.co/handy-computer/whisper-tiny-gguf) and builds [transcribe.cpp](https://github.com/anomalyco/transcribe.cpp). Build once before running the Rust and synthetic speech tests. The tests run without a microphone or API key.

See the [source layout](docs/source-layout.md), [project license](LICENSE), [CUA notices](TipTour/CUA-LICENSE.txt), and [speech notices](TipTour/SPEECH-LICENSE.txt). The bundled Core ML detector uses the original OmniParser `icon_detect` weights, listed under AGPL-3.0 in [Microsoft’s model card](https://huggingface.co/microsoft/OmniParser-v2.0#license).
