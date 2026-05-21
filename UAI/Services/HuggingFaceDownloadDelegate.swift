import Foundation

final class HuggingFaceDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let progressHandler: @Sendable (Double) -> Void
    private var continuation: CheckedContinuation<(URL, URLResponse), Error>?

    init(progressHandler: @escaping @Sendable (Double) -> Void) {
        self.progressHandler = progressHandler
    }

    func download(session: URLSession, request: URLRequest) async throws -> (URL, URLResponse) {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            session.downloadTask(with: request).resume()
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let expected = totalBytesExpectedToWrite > 0
            ? totalBytesExpectedToWrite
            : downloadTask.countOfBytesExpectedToReceive
        guard expected > 0 else { return }
        let fraction = min(1, max(0, Double(totalBytesWritten) / Double(expected)))
        progressHandler(fraction)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard let response = downloadTask.response else {
            continuation?.resume(throwing: HuggingFaceError.downloadFailed("Missing response"))
            continuation = nil
            return
        }

        // URLSession deletes the temp file when this delegate method returns.
        // Stage into our sandbox before resuming async work.
        do {
            let stagedURL = try Self.stageDownloadedFile(from: location)
            continuation?.resume(returning: (stagedURL, response))
        } catch {
            continuation?.resume(throwing: error)
        }
        continuation = nil
    }

    /// Copies the download out of URLSession's ephemeral temp location before the delegate returns.
    private static func stageDownloadedFile(from location: URL) throws -> URL {
        let fileManager = FileManager.default
        let ext = location.pathExtension.isEmpty ? "gguf" : location.pathExtension
        let stagedURL = fileManager.temporaryDirectory
            .appendingPathComponent("youai-download-\(UUID().uuidString)")
            .appendingPathExtension(ext)

        if fileManager.fileExists(atPath: stagedURL.path) {
            try fileManager.removeItem(at: stagedURL)
        }

        do {
            try fileManager.moveItem(at: location, to: stagedURL)
        } catch {
            try fileManager.copyItem(at: location, to: stagedURL)
        }

        return stagedURL
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let error else { return }
        if continuation != nil {
            continuation?.resume(throwing: error)
            continuation = nil
        }
    }
}
