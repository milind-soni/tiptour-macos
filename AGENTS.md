# TipTour — Agent Instructions

This file is the source of truth for coding agents; CLAUDE.md is a symlink.

## Product

TipTour is a voice-only menu bar app for macOS 14.2+ (`LSUIElement=true`). Control + Option opens a nonactivating listening panel on the cursor display. The shortcut submits an active utterance or stops between commands. Escape, Stop and “Stop listening” end the session. A new utterance cancels pending work.

- Keep the stack to bundled Whisper Tiny, local OmniParser icon detection, Apple Vision OCR and JEV. Never upload audio or screen images. Keep captured audio and stills in memory.
- JEV uses TypeSafe `jev-latest` (`jevAPIKey`) or OpenRouter `typesafe/jev-1.14` (`openRouterAPIKey`). Use macOS Keychain, report save and removal failures accurately, and never read credentials from the environment, sibling apps or hosted services.
- Setup requires the selected route’s key, Microphone, Accessibility, Screen Recording and Screen Content. Allow desktop actions and Auto-click gate input. Preserve the existing user preference keys.
- Support click-through screen notes, spoken style changes, pointing, circling, underlining, clicks, scrolling and explicit dictation. Keep one action per command. No separate planner, typed prompt mode, additional model, hosted proxy, video streaming or localhost service.

## Architecture

- `CompanionManager` coordinates the session, permission checks, microphone, OCR and detection, and command tasks. Guard every asynchronous completion against cancellation. Use the 16 kHz sample clock to recognize pauses. Speculative transcription and live captions cannot trigger input. Submit only after a pause or the shortcut.
- `LocalSpeechEngine` serializes cancellable Rust transcribe.cpp inference. Warm the bundled model and release it before Metal shutdown. No cloud fallback.
- `CommandDisplay` pins the screen, excludes TipTour windows and takes stills only on demand. `NativeElementDetector` runs the bundled Core ML detector and Apple OCR concurrently. Only the command transcript, bounded labels and positions go to JEV. Validate the returned choice, original app and a fresh overlapping detection before acting.
- `ActionExecutor` is the only Swift input path. Preserve process, window, selection and protected-field checks, including for follow-ups. Keep the Rust C ABI small, refuse protected prompts and free owned strings with `tiptour_free`. Never retry through a different input path after a CUA refusal.
- Keep the annotation canvas click-through and the interactive voice panel nonactivating. Clear both on stop.

## Key files

| File | Purpose |
| --- | --- |
| `TipTour/App/TipTourApp.swift` | Status item, setup popover and lifecycle (~40 lines) |
| `TipTour/App/CompanionManager.swift` | Permissions, session, voice commands and cancellation (~325 lines) |
| `TipTour/Actions/ActionExecutor.swift` | Target pinning, input gates and CUA delivery (~110 lines) |
| `TipTour/Perception/NativeElementDetector.swift` | Display stills, OmniParser and Apple OCR (~145 lines) |
| `TipTour/Perception/LocalTargetContinuity.swift` | Label, source and overlap checks (~15 lines) |
| `TipTour/Voice/VoiceProvider.swift` | JEV routes and errors (~20 lines) |
| `TipTour/Voice/VoiceCommand.swift` | Speech segmentation, local commands and screen notes (~105 lines) |
| `TipTour/Voice/VoiceDecision.swift` | Bounded control choices and JEV validation (~150 lines) |
| `TipTour/Voice/LocalSpeech.swift` | In-memory mic capture and native speech jobs (~90 lines) |
| `TipTour/Voice/PCM16AudioConverter.swift` | Downmix and resample audio for Whisper (~150 lines) |
| `TipTour/UI/VoicePanel.swift` | Listening panel, animated pointer, Stop and Escape (~155 lines) |
| `TipTour/UI/ScreenCanvas.swift` | Click-through screen writing, pointer and marks (~115 lines) |
| `TipTour/UI/CompanionPanelView.swift` | Menu, JEV Keychain setup, permissions and input gates (~150 lines) |
| `TipTour/Utilities/KeychainStore.swift` | Device-local JEV keys (~95 lines) |
| `RustDriver/lib.rs` | Protected click, scroll and typing bridge (~125 lines) |
| `RustDriver/speech.rs` | Warm model, cancellation and native decoding (~205 lines) |
| `RustDriver/TipTourDriver.h` | C bridge declarations (~20 lines) |
| `RustDriver/Cargo.toml` | Static library dependencies (~20 lines) |
| `scripts/build-driver.sh` | Download verified source and build each architecture (~55 lines) |
| `scripts/bundle-speech.sh` | Verify, cache and bundle Whisper Tiny (~25 lines) |
| `scripts/test-local-speech.sh` | Synthetic speech and repeated warm inference (~45 lines) |
| `TipTourTests/VoiceTests.swift` | Voice, JEV and target checks (~160 lines) |
| `scripts/test-voice.sh` | Isolated Swift test package (~20 lines) |

See `docs/source-layout.md` for other directories.

## Build and verification

Use Xcode, CMake and Rust 1.97.1 via rustup. Universal builds require `rustup target add aarch64-apple-darwin x86_64-apple-darwin`. Set your signing team in Xcode. Build with `xcodebuild -project tiptour-macos.xcodeproj -scheme tiptour-macos -configuration Debug build`. First build fetches checksum-verified CUA 0.76.3 and locked crates including transcribe.cpp. CUA and speech weights are cached in `.build/cua` and `.build/speech`. Update the source tag, archive checksum, Cargo versions, lockfile and license notices together.

Run `scripts/test-voice.sh` and, after building once, `DYLD_FALLBACK_LIBRARY_PATH=/usr/lib/swift cargo test --locked --manifest-path RustDriver/Cargo.toml`. Run `scripts/test-local-speech.sh /path/to/Build/Products/Debug` to check bundled speech without recording. Rebuilt apps may need Screen Recording and Accessibility reapproved. Do not fix known non-blocking Swift 6 concurrency or deprecated `onChange` warnings as incidental cleanup.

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
