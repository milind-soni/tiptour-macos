# TipTour

TipTour is an **open-source alternative to Skydive** for macOS. Use your voice to find controls and take actions across your Mac.

Press **Control + Option** and speak. TipTour opens a small floating panel above your work, listens, and shows what it heard. Ask “Where’s Export?” or “Open Notes.” Press **Escape** or click **Stop** to cancel.

<p align="center">
  <img src="docs/voice.png" alt="TipTour voice panel showing a live transcript and stop button" width="239" />
</p>

## Install

**[Download TipTour for Mac](https://github.com/milind-soni/tiptour-releases/releases/latest/download/TipTour.dmg)**

1. Open `TipTour.dmg` and drag **TipTour** into **Applications**.
2. Open TipTour from Applications. It appears in the menu bar.

TipTour is signed and notarized by Apple, so it opens without a security warning. It needs macOS 14.2 or later and a Mac with Apple silicon (M1 or newer). Earlier versions are on the [releases page](https://github.com/milind-soni/tiptour-releases/releases).

## Set up voice

1. Open TipTour from the Mac menu bar. Choose **OpenAI** or **Gemini** and save your own [OpenAI](https://platform.openai.com/api-keys) or [Gemini](https://aistudio.google.com/apikey) API key in macOS Keychain.
2. Allow Microphone, Accessibility, Screen Recording, and Screen Content access. Choose **Finish setup**.
3. In **Settings → Voice**, choose how to speak to [GPT-Realtime-2.1](https://developers.openai.com/api/docs/models/gpt-realtime-2.1) or [Gemini 4 Live](https://aistudio.google.com/docs/models/gemini-4-live). Your key must have access to the selected model.

| Speech input | First press of ⌃⌥ | Second press of ⌃⌥ |
| --- | --- | --- |
| Direct audio (default) | Start a live conversation with your provider | End the conversation |
| On-device speech | Record one request on your Mac | Transcribe locally and send the text for a spoken reply |

Choose **Whisper Tiny** in **Settings → Voice → Speech input** for built-in transcription. For a larger model, select **Parakeet v3**, **Whisper Large v3 Turbo**, or another model and click **Download**. TipTour verifies each download before use. You can remove downloaded models from the same menu. Press **Escape** to discard a recording.

Local transcription works offline. Spoken replies and desktop requests still need a connection and your selected provider’s API key.

<p align="center">
  <img src="docs/menu.png" alt="TipTour voice menu, model shortcut, Auto-click and Remote Screenshots" width="342" />
</p>

## Desktop controls and privacy

- **Control + Shift** lets you paint over a region to focus a request.
- **Auto-click** lets TipTour perform one desktop action per spoken turn. Turn it off to have TipTour point while you click. Turn off **Allow desktop actions** to block desktop input.
- **Remote Screenshots** sends visual context to the selected provider during voice sessions. Turn it off to keep screen images local. App names, accessibility labels, selected text, focus context and tool results can still be shared.
- Direct audio streams microphone audio to the provider. With an on-device model, TipTour transcribes a temporary WAV locally and deletes it after transcription or cancellation. The provider receives the transcript and enabled context. Both options use the selected provider for replies. Provider API charges may apply.

## Build and test

Requires macOS 14.2+, Xcode, CMake and [Rust via rustup](https://rustup.rs/) with Cargo. Tested with Rust 1.97.1. For universal builds, install both Rust targets with `rustup target add aarch64-apple-darwin x86_64-apple-darwin`.

Open `tiptour-macos.xcodeproj`, select your signing team, then build and run. Xcode fetches and verifies the pinned [CUA Rust driver 0.76.3](https://github.com/trycua/cua/releases/tag/cua-driver-rs-v0.76.3) source on the first build. It also builds [transcribe.cpp](https://github.com/anomalyco/transcribe.cpp) and downloads the pinned [Whisper Tiny weights](https://huggingface.co/handy-computer/whisper-tiny-gguf) (46 MB) to the ignored cache in `.build/speech`. The build verifies their SHA-256 checksum before bundling them in TipTour.app. You can also build from the terminal.

```sh
xcodebuild -project tiptour-macos.xcodeproj -scheme tiptour-macos -configuration Debug build
scripts/test-voice.sh
cargo test --locked --manifest-path RustDriver/Cargo.toml
```

For an end-to-end local test, run `scripts/test-local-speech.sh /path/to/Build/Products/Debug` after building. It synthesizes a request and checks the bundled model against the compiled speech engine. The voice tests run without credentials, microphone capture, or an app launch. Build once before running Cargo tests so the pinned CUA source is available. Rebuilding with another signing identity may require granting macOS permissions again.

See the [source layout](docs/source-layout.md), [local harness](docs/tiptour-agent-contract.md), [license](LICENSE), [CUA notices](TipTour/CUA-LICENSE.txt), and [speech licenses](TipTour/SPEECH-LICENSE.txt).
