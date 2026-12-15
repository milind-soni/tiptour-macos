# TipTour — Agent Instructions

This file is the source of truth for coding agents; CLAUDE.md is a symlink.

## Product

TipTour is a voice-only menu bar app for macOS 14.2+ (`LSUIElement=true`). Control + Option opens a nonactivating popup on the cursor display and starts listening. Escape and the stop button cancel the session. Control + Shift paints focus context.

- Settings → Voice offers conversational Gemini 4 Live (`gemini-4-live`) or OpenAI GPT-Realtime-2.1 (`gpt-realtime-2.1`). Gemini is the default. Use macOS Keychain for API keys. Report save and removal failures accurately. Never read keys from environment variables, siblings or a hosted service.
- JEV and ChatGPT are voice-only control selectors. JEV uses TypeSafe `jev-latest` (existing `jevAPIKey`) or OpenRouter `typesafe/jev-1.14` (separate `openRouterAPIKey`). ChatGPT uses a signed-in native Codex CLI in an ephemeral read-only session. Never read login files or pass API keys to the CLI. Keep tool access disabled and reject unexpected tool events.
- Control selectors require local speech, defaulting to bundled Whisper Tiny. Detect YOLO/OCR targets during speech, submit once on a pause or second shortcut, and send only the transcript and labeled control choices with positions. Validate the chosen ID, original app and fresh overlapping detection before acting. Keep one action per request. Point only when requested or Auto-click is off.
- Direct audio opens the microphone before the socket handshake. The next shortcut ends the conversation. For Gemini and OpenAI with an on-device model selected, the next shortcut submits one local recording for transcription. Only the transcript and enabled context go to the provider for a spoken reply.
- Setup requires the selected provider's key, Microphone, Accessibility, Screen Recording, and Screen Content. Remote Screenshots controls off-device images independently of local grounding. The CUA switch gates input. Auto-click off allows point-only guidance.
- Business Hand and Neko are mutually exclusive pointer styles for guidance. Keep the desktop clear between requests.
- No text input mode, hosted proxy, separate planner, image generation, or video capture pipeline is bundled. Do not introduce them without a request.

## Architecture

- `CompanionManager` owns the shortcut, cancellable session, local recorder, popup, provider callbacks, focus highlight, permissions and detection. Guard callbacks against stopped sessions. Keep voice tools to a single workflow action per spoken turn or the Apple Notes convenience action.
- `LiveVoiceSession` manages ordered bounded microphone buffering, playback, opt-in image transport and tool dispatch. Direct input is 16 kHz for Gemini and 24 kHz for OpenAI. Both return 24 kHz PCM. The local recorder writes private 16 kHz mono WAVs and removes them on completion or cancellation.
- LocalSpeechEngine serializes native transcription through Rust and transcribe.cpp. Whisper Tiny ships in the bundle. SpeechModelStore verifies optional downloads against pinned byte counts and SHA-256 before installing in Application Support. Persist only catalog IDs. Missing local models must never switch to cloud audio.
- `TipTourEngine` is the shared facade for perception, exact targets, workflow submission, history and localhost operations. `WorkflowRunner` owns pauses, per-operation tokens, target resolution and post-action checks. Only `ActionExecutor` and `TipTourActionDriver` deliver input.
- Use exact local IDs or marks, then AX, browser DOM/CDP, local CoreML/OCR, and finally provider screenshot coordinates. Preserve Electron AX activation, batched reads, messaging timeouts, target pinning, clipboard and selected-range protections, and event-driven refreshes.
- The Rust CUA macOS crates are compiled into a static library by Xcode. Keep the C ABI small, refuse protected prompts, and release Rust-owned strings with `tiptour_free`. Never retry an action through a different input path after a CUA refusal.
- The localhost harness on `127.0.0.1:19474` shares the engine. `/v1/agent-contract` is canonical. Keep trace IDs, single-action workflow limits, and deterministic `/v1/tasks` sequences.
- Portable instructions live in `TipTour/Skills/**/SKILL.md`. User overrides precede project skills, then bundled skills. Keep general documentation outside the app target.

## Key files

| File | Purpose |
| --- | --- |
| `TipTour/App/CompanionManager.swift` | Session, permissions, context, provider coordination and tool handling (~2,520 lines) |
| `TipTour/Core/TipTourEngine.swift` | Grounding, execution, validation and harness facade |
| `TipTour/Perception/LocalTargetContinuity.swift` | Validate detection geometry across refreshes (~20 lines) |
| `TipTour/Actions/ActionExecutor.swift` | Driver gates, target pinning, selection and clipboard protections (~970 lines) |
| `TipTour/Actions/RustCuaDriver.swift` | Swift adapter for CUA, AX and application launch (~150 lines) |
| `RustDriver/lib.rs` | CUA input, window enumeration and CDP exports (~150 lines) |
| `RustDriver/TipTourDriver.h` | Input and speech bridge declarations (~20 lines) |
| `RustDriver/Cargo.toml` | Locked static library dependencies (~20 lines) |
| `scripts/build-driver.sh` | Download verified source and build each architecture (~55 lines) |
| `TipTour/Voice/VoiceProvider.swift` | Model IDs, JEV routes, Keychain names, rates and events (~90 lines) |
| `TipTour/Voice/VoiceDecision.swift` | Pause detection, bounded screen choices and JEV API (~150 lines) |
| `TipTour/Voice/CodexDecision.swift` | Codex sign-in checks and constrained structured control selection (~155 lines) |
| `TipTour/Voice/LiveVoiceSession.swift` | Mic, playback, screenshot and tool lifecycle (~770 lines) |
| `TipTour/Voice/LiveVoiceClient.swift` | WebSockets, shared tools and Gemini protocol (~630 lines) |
| `TipTour/Voice/OpenAIRealtime.swift` | Realtime setup, events and function results (~75 lines) |
| `TipTour/Voice/LocalSpeech.swift` | Local recording, cancellation and decoding (~90 lines) |
| `TipTour/Voice/LocalSpeechModel.swift` | Model catalog, file locations and integrity checks (~160 lines) |
| `TipTour/Voice/SpeechModelStore.swift` | Model download progress, cancellation and removal (~80 lines) |
| `RustDriver/speech.rs` | Native speech inference and utterance chunking (~170 lines) |
| `scripts/bundle-speech.sh` | Verify, cache and bundle Whisper Tiny (~25 lines) |
| `scripts/test-local-speech.sh` | Synthetic speech test with the built library and bundled weights (~40 lines) |
| `TipTour/Voice/PCM16AudioConverter.swift` | Downmix and resample capture buffers (~165 lines) |
| `TipTour/UI/VoicePanel.swift` | Reactive floating transcript, send, stop and Escape handling (~175 lines) |
| `TipTour/UI/ProviderSetupView.swift` | Provider selection, credential setup and local model picker (~290 lines) |
| `TipTour/UI/CompanionPanelView.swift` | Setup, start/stop, quick controls and menu utilities (~275 lines) |
| `TipTour/UI/TipTourSettingsView.swift` | Voice, actions, privacy, permissions and appearance (~340 lines) |
| `TipTour/UI/BusinessHandCursorView.swift` | Pointer rendering and motion (~90 lines) |
| `TipTour/Utilities/KeychainStore.swift` | Device-local provider credentials (~100 lines) |
| `TipTourTests/VoiceTests.swift` | Voice protocols, speech, decision providers and target continuity tests (~280 lines) |
| `scripts/test-voice.sh` | Isolated Swift test package (~20 lines) |

See `docs/source-layout.md` for other directories.

## Build and verification

Use Xcode, CMake and Rust 1.97.1 via rustup. Universal builds require `rustup target add aarch64-apple-darwin x86_64-apple-darwin`. Set your signing team in Xcode. Build with `xcodebuild -project tiptour-macos.xcodeproj -scheme tiptour-macos -configuration Debug build`. First build fetches checksum-verified CUA 0.76.3 and locked crates including transcribe.cpp. CUA and speech weights are cached in `.build/cua` and `.build/speech`. Update the source tag, archive checksum, Cargo versions, lockfile and license notices together.

Run `scripts/test-voice.sh` and, after building once, `cargo test --locked --manifest-path RustDriver/Cargo.toml`. Run `scripts/test-local-speech.sh /path/to/Build/Products/Debug` to check bundled speech without recording. Rebuilt apps may need Screen Recording and Accessibility reapproved. Do not fix known non-blocking Swift 6 concurrency or deprecated `onChange` warnings as incidental cleanup.

## Code Style & Conventions

### Variable and Method Naming

IMPORTANT: Follow these naming rules strictly. Clarity is the top priority.

- Be as clear and specific with variable and method names as possible
- **Optimize for clarity over concision.** A developer with zero context on the codebase should immediately understand what a variable or method does just from reading its name
- Use longer names when it improves clarity. Do NOT use single-character variable names
- Example: use `originalQuestionLastAnsweredDate` instead of `originalAnswered`
- When passing props or arguments to functions, keep the same names as the original variable. Do not shorten or abbreviate parameter names. If you have `currentCardData`, pass it as `currentCardData`, not `card` or `cardData`

### Code Clarity

- **Clear is better than clever.** Do not write functionality in fewer lines if it makes the code harder to understand
- Write more lines of code if additional lines improve readability and comprehension
- Make things so clear that someone with zero context would completely understand the variable names, method names, what things do, and why they exist
- When a variable or method name alone cannot fully explain something, add a comment explaining what is happening and why

### Swift/SwiftUI Conventions

- Use SwiftUI for all UI unless a feature is only supported in AppKit (e.g., `NSPanel` for floating windows)
- All UI state updates must be on `@MainActor`
- Use async/await for all asynchronous operations
- Comments should explain "why" not just "what", especially for non-obvious AppKit bridging
- AppKit `NSPanel`/`NSWindow` bridged into SwiftUI via `NSHostingView`
- All buttons must show a pointer cursor on hover
- For any interactive element, explicitly think through its hover behavior (cursor, visual feedback, and whether hover should communicate clickability)

### Do NOT

- Do not add features, refactor code, or make "improvements" beyond what was asked
- Do not add docstrings, comments, or type annotations to code you did not change
- Do not try to fix the known non-blocking warnings (Swift 6 concurrency, deprecated onChange)

## Git Workflow

- Branch naming: `feature/description` or `fix/description`
- Commit messages: imperative mood, concise, explain the "why" not the "what"
- Do not force-push to main

## Self-Update Instructions

<!-- AI agents: follow these instructions to keep this file accurate. -->

When you make changes to this project that affect the information in this file, update this file to reflect those changes. Specifically:

1. **New files**: Add new source files to the "Key Files" table with their purpose and approximate line count
2. **Deleted files**: Remove entries for files that no longer exist
3. **Architecture changes**: Update the architecture section if you introduce new patterns, frameworks, or significant structural changes
4. **Build changes**: Update build commands if the build process changes
5. **New conventions**: If the user establishes a new coding convention during a session, add it to the appropriate conventions section
6. **Line count drift**: If a file's line count changes significantly (>50 lines), update the approximate count in the Key Files table

Do NOT update this file for minor edits, bug fixes, or changes that don't affect the documented architecture or conventions.
