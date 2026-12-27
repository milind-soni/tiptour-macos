import AppKit
import CoreML
import ScreenCaptureKit
import Vision

nonisolated struct ScreenTarget {
    let label: String
    let source: String
    // Screen-local points with the origin at the top left, shared by the overlay and Quartz.
    let bounds: CGRect

    func candidate(index: Int, size: CGSize) -> VoiceChoices.Candidate {
        let position = [bounds.minY / size.height, bounds.minX / size.width,
                        bounds.maxY / size.height, bounds.maxX / size.width]
        return VoiceChoices.Candidate(id: String(index), label: label, source: source,
                                      box: position.map { Int(($0 * 1000).rounded()) })
    }
}

@MainActor
struct CommandDisplay {
    let screen: NSScreen
    let frame: CGRect
    let identifier: CGDirectDisplayID
    let desktopBounds: CGRect

    init() throws {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }),
              let identifier = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else {
            throw VoiceFailure("Move the pointer onto a display.")
        }
        self.screen = screen
        self.frame = screen.frame
        self.identifier = identifier
        self.desktopBounds = CGDisplayBounds(identifier)
    }

    func validate() throws {
        try Task.checkCancellation()
        guard NSScreen.screens.contains(screen), screen.frame == frame, CGDisplayBounds(identifier) == desktopBounds else {
            throw VoiceFailure("The display changed. Try again.")
        }
    }

    func scan() async throws -> [ScreenTarget] {
        try validate()
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == identifier }) else {
            throw VoiceFailure("Can’t capture this screen.")
        }
        let ownApps = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: [])
        let configuration = SCStreamConfiguration()
        configuration.width = display.width
        configuration.height = display.height
        configuration.showsCursor = false
        try Task.checkCancellation()
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        let targets = try await NativeElementDetector.shared.detect(image, size: frame.size)
        try validate()
        return targets
    }
}

actor NativeElementDetector {
    static let shared = NativeElementDetector()
    private var detector: VNCoreMLModel?

    func warmUp() async throws {
        // Trigger first-use Vision compilation without capturing the desktop.
        let context = CGContext(data: nil, width: 640, height: 640, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        guard let image = context?.makeImage() else { return }
        _ = try await detect(image, size: CGSize(width: 640, height: 640))
    }

    func prepare() throws {
        guard detector == nil else { return }
        guard let location = Bundle.main.url(forResource: "UIElementDetector", withExtension: "mlmodelc") else {
            throw VoiceFailure("Missing OmniParser detector. Reinstall TipTour.")
        }
        detector = try VNCoreMLModel(for: MLModel(contentsOf: location))
    }

    func detect(_ image: CGImage, size: CGSize) async throws -> [ScreenTarget] {
        try Task.checkCancellation()
        try prepare()
        guard let detector else { throw VoiceFailure("OmniParser is unavailable.") }
        async let icons = Self.detectIcons(image, detector: detector, size: size)
        async let text = Self.readText(image, size: size)
        return try await Self.combine(icons: icons, text: text)
    }

    nonisolated private static func bounds(_ observation: VNDetectedObjectObservation, size: CGSize) -> CGRect {
        let box = observation.boundingBox
        return CGRect(x: box.minX * size.width, y: (1 - box.maxY) * size.height,
                      width: box.width * size.width, height: box.height * size.height)
            .intersection(CGRect(origin: .zero, size: size))
    }

    @concurrent private static func detectIcons(_ image: CGImage, detector: VNCoreMLModel, size: CGSize) async throws -> [CGRect] {
        let request = VNCoreMLRequest(model: detector)
        request.imageCropAndScaleOption = .scaleFill
        try VNImageRequestHandler(cgImage: image).perform([request])
        guard let observations = request.results as? [VNRecognizedObjectObservation] else {
            throw VoiceFailure("Unexpected OmniParser output.")
        }
        return observations.filter { $0.confidence >= 0.25 }.map { bounds($0, size: size) }.filter { !$0.isEmpty }
    }

    @concurrent private static func readText(_ image: CGImage, size: CGSize) async throws -> [ScreenTarget] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.005
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first, candidate.confidence >= 0.4 else { return nil }
            let region = bounds(observation, size: size)
            guard !region.isEmpty else { return nil }
            return ScreenTarget(label: candidate.string, source: "ocr", bounds: region)
        }
    }

    nonisolated static func combine(icons: [CGRect], text: [ScreenTarget]) -> [ScreenTarget] {
        // Only snap text to a box when it contains one label. A toolbar can enclose several buttons.
        let controls = icons.sorted { $0.width * $0.height < $1.width * $1.height }
        return text.map { target in
            let bounds = target.bounds
            let center = CGPoint(x: bounds.midX, y: bounds.midY)
            let control = controls.first { region in
                region.contains(center) && region.width >= bounds.width * 0.8 &&
                region.width <= bounds.width + 100 && region.height <= bounds.height * 3 &&
                !text.contains { other in
                    other.bounds != bounds && region.contains(CGPoint(x: other.bounds.midX, y: other.bounds.midY))
                }
            }
            guard let control else { return target }
            return ScreenTarget(label: target.label, source: "omniparser", bounds: control)
        }
    }
}
