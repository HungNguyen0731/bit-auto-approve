import Foundation

/// Downloads one file to disk, reporting the bytes that really arrived. Pausing keeps what is on
/// disk and asks the server for the rest, so it is only offered when the server accepts ranges.
/// The caller still checks size and SHA-256 of the finished file.
final class UpdateDownloader: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    enum Failure: Error, Equatable { case status(Int), tooLarge, incomplete, paused }

    struct Progress: Sendable, Equatable { let received: Int64; let resumable: Bool }

    private let file: URL
    private let limit: Int64
    private let onProgress: @Sendable (Progress) -> Void
    private let lock = NSLock()
    private var session: URLSession!
    private var task: URLSessionDataTask?
    private var handle: FileHandle?
    private var continuation: CheckedContinuation<Void, Error>?
    private var received: Int64 = 0
    private var offset: Int64 = 0
    private var resumable = false
    private var refusal: Failure?

    init(to file: URL, expected: Int64, configuration: URLSessionConfiguration, onProgress: @escaping @Sendable (Progress) -> Void) {
        self.file = file
        limit = expected
        self.onProgress = onProgress
        super.init()
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
    }

    /// Ends the session; without this it keeps the delegate alive.
    func close() { session.invalidateAndCancel() }

    /// The GitHub release first: it is several times faster than going through the server. The server is the fallback
    /// for networks that block GitHub, and continues the same file.
    static func sources(version: String, server: URL) -> [URL] {
        [URL(string: "https://github.com/HungNguyen0731/bit-auto-approve/releases/download/v\(version)/Bitbucket-PR-Approver-\(version)-macOS.zip")!, server]
    }

    /// Tries each address in turn; only the last failure is reported.
    func run(from sources: [URL]) async throws {
        for (index, url) in sources.enumerated() {
            do { return try await run(from: url) }
            catch {
                if error as? Failure == .paused || Task.isCancelled || index == sources.count - 1 { throw error }
                // A dropped line leaves good bytes; anything else may not be this file.
                if !(error is URLError) { try? FileManager.default.removeItem(at: file) }
            }
        }
    }

    /// Starts, or continues from what is already on disk. Throws `.paused` after `pause()`.
    func run(from url: URL) async throws {
        if !FileManager.default.fileExists(atPath: file.path) {
            guard FileManager.default.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
                throw CocoaError(.fileWriteUnknown)
            }
        }
        let handle = try FileHandle(forWritingTo: file)
        let start = Int64(try handle.seekToEnd())
        if start == limit { try handle.close(); return }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if start > 0 { request.setValue("bytes=\(start)-", forHTTPHeaderField: "Range") }

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                lock.lock()
                self.handle = handle
                self.continuation = continuation
                offset = start
                received = start
                refusal = nil
                let task = session.dataTask(with: request)
                self.task = task
                lock.unlock()
                task.resume()
                if Task.isCancelled { task.cancel() }
            }
        } onCancel: { self.stop(nil) }
    }

    func pause() { stop(.paused) }

    private func stop(_ reason: Failure?) {
        lock.lock()
        if let reason { refusal = reason }
        let task = task
        lock.unlock()
        task?.cancel()
    }

    // MARK: URLSessionDataDelegate

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        let from = task.originalRequest?.url, to = request.url
        let same = from?.scheme == to?.scheme && from?.host == to?.host && from?.port == to?.port
        completionHandler(same || Self.isReleaseStorage(from: from, to: to) ? request : nil)
    }

    /// GitHub keeps release files on its own storage host and always redirects there.
    static func isReleaseStorage(from: URL?, to: URL?) -> Bool {
        from?.scheme == "https" && from?.host == "github.com" && to?.scheme == "https" && to?.port == nil
            && ["release-assets.githubusercontent.com", "objects.githubusercontent.com"].contains(to?.host)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        let http = response as? HTTPURLResponse
        let status = http?.statusCode ?? 0
        if status == 206, offset > 0, http?.value(forHTTPHeaderField: "Content-Range")?.hasPrefix("bytes \(offset)-") == true {
            resumable = true
        } else if status == 200 {
            // The whole file again: start over instead of gluing it to the partial one.
            do { try handle?.truncate(atOffset: 0) } catch { refusal = .incomplete; completionHandler(.cancel); return }
            offset = 0
            received = 0
            resumable = http?.value(forHTTPHeaderField: "Accept-Ranges")?.lowercased() == "bytes"
        } else {
            refusal = .status(status)
            completionHandler(.cancel)
            return
        }
        onProgress(Progress(received: received, resumable: resumable))
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        defer { lock.unlock() }
        guard refusal == nil else { return }
        guard received + Int64(data.count) <= limit else {
            refusal = .tooLarge
            dataTask.cancel()
            return
        }
        do { try handle?.write(contentsOf: data) } catch { refusal = .incomplete; dataTask.cancel(); return }
        received += Int64(data.count)
        onProgress(Progress(received: received, resumable: resumable))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let continuation = continuation, refusal = refusal, complete = received == limit
        try? handle?.close()
        handle = nil
        self.continuation = nil
        self.task = nil
        lock.unlock()
        if let refusal { continuation?.resume(throwing: refusal) }
        else if let error { continuation?.resume(throwing: error) }
        else if !complete { continuation?.resume(throwing: Failure.incomplete) }
        else { continuation?.resume() }
    }
}
