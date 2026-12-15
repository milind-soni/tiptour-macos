import Combine
import Foundation

@MainActor
final class SpeechModelStore: ObservableObject {
    static let shared = SpeechModelStore()
    @Published private(set) var downloadingID: String?
    @Published private(set) var progress = 0.0
    @Published private(set) var errorMessage: String?
    private var downloadTask: Task<Void, Never>?

    func download(_ model: LocalSpeechModel) {
        guard downloadTask == nil, !model.isBundled, !model.isInstalled else { return }
        errorMessage = nil
        downloadingID = model.id
        progress = 0
        downloadTask = Task {
            defer {
                downloadingID = nil
                downloadTask = nil
            }
            do {
                try await Self.install(model) { bytes in
                    guard self.downloadingID == model.id, !Task.isCancelled else { return }
                    self.progress = max(self.progress, min(1, Double(bytes) / Double(model.byteCount)))
                }
            } catch {
                if !Task.isCancelled { errorMessage = error.localizedDescription }
            }
        }
    }

    func cancel() { downloadTask?.cancel() }

    func clearError() { errorMessage = nil }

    func remove(_ model: LocalSpeechModel) {
        guard downloadTask == nil, !model.isBundled else { return }
        do {
            try FileManager.default.removeItem(at: model.fileURL)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @concurrent private static func install(
        _ model: LocalSpeechModel, progress: @escaping @MainActor @Sendable (Int64) -> Void
    ) async throws {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        // Async downloads do not reliably forward didWriteData to the per-task delegate.
        let monitor = Task {
            while !Task.isCancelled {
                try await Task.sleep(for: .milliseconds(200))
                if let download = await session.allTasks.first, !Task.isCancelled {
                    await progress(download.countOfBytesReceived)
                }
            }
        }
        defer { monitor.cancel() }
        let (temporaryURL, response) = try await session.download(from: model.downloadURL)
        monitor.cancel()
        let files = FileManager.default
        defer { try? files.removeItem(at: temporaryURL) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw VoiceFailure("Couldn’t download \(model.name). Try again later.")
        }
        await progress(model.byteCount)
        try Task.checkCancellation()
        try model.verify(at: temporaryURL)
        try Task.checkCancellation()
        let destination = model.fileURL
        try files.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if files.fileExists(atPath: destination.path) {
            _ = try files.replaceItemAt(destination, withItemAt: temporaryURL)
        } else {
            try files.moveItem(at: temporaryURL, to: destination)
        }
    }
}
