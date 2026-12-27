# Source layout

| Directory | Responsibility |
| --- | --- |
| `TipTour/App` | Menu bar lifecycle, session cancellation, shortcuts, permissions and one command at a time |
| `TipTour/Voice` | Microphone conversion, pause detection, local Whisper, note commands and JEV decisions |
| `TipTour/Perception` | ScreenCaptureKit stills, OmniParser Core ML detection, Apple Vision OCR and fresh target checks |
| `TipTour/Actions` | Input gates, process, window, selected range and cursor targeting checks |
| `TipTour/UI` | Setup popover, nonactivating voice panel and click-through notes and marks |
| `TipTour/Utilities` | Keychain and Control + Option monitoring |
| `RustDriver` | C ABI for protected CUA input and cancellable transcribe.cpp inference |

The Xcode build phase runs `scripts/build-driver.sh` before compiling Swift. Verified CUA source and Cargo products live in the ignored `.build/cua` directory. The static library uses the app's permissions. The build copies checksum-verified Whisper Tiny weights from `.build/speech` into the app and compiles `TipTour/UIElementDetector.mlpackage` into the local OmniParser detector.
