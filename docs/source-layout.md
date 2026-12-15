# Source layout

| Directory | Responsibility |
| --- | --- |
| `TipTour/App` | Lifecycle, hotkeys, shared state, and session coordination |
| `TipTour/Voice` | OpenAI Realtime and Gemini Live WebSockets, PCM conversion, playback, local transcription, verified model downloads, JEV and Codex control selection |
| `TipTour/Core` | Shared engine, action requests, highlight source resolution, harness contract |
| `TipTour/Actions` | Desktop input facade and CUA driver |
| `TipTour/Workflow` | Action schema, local grounding, execution, pause and validation rules |
| `TipTour/Perception` | AX, browser geometry, CoreML/OCR, screenshots, target cache |
| `TipTour/Harnesses` | Localhost HTTP access to the engine |
| `TipTour/Skills` | Portable markdown app guidance and small runtime hints |
| `TipTour/UI` | Menu bar, Settings, floating voice panel, pointer and detection overlays |
| `TipTour/Utilities` | Permissions, Keychain, preferences, shortcuts, logging and analytics |
| `RustDriver` | C ABI for CUA macOS input and transcribe.cpp speech recognition |

All providers use the same action engine. Keep provider networking in Voice, execution in the action and workflow layers, and app-specific guidance in markdown skills. Route every action through the engine's permissions and pause checks.

The Xcode build phase runs `scripts/build-driver.sh` before compiling Swift. A verified CUA source archive and Cargo build products live in the ignored `.build/cua` directory. The static library uses the app's permissions. The speech engine shares this library. The build copies checksum-verified Whisper Tiny weights from `.build/speech` into the app. Optional models live in Application Support under `TipTour/SpeechModels`.
