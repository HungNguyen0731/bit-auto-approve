import Foundation

/// A server in this process: serves `body`, honours Range, and can drop the line or refuse.
final class FakeServer: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var body = Data()
    nonisolated(unsafe) static var ranges = true
    nonisolated(unsafe) static var status = 200
    nonisolated(unsafe) static var dropAfter: Int?
    nonisolated(unsafe) static var stallAfter: Int?
    nonisolated(unsafe) static var requested: [String?] = []
    nonisolated(unsafe) static var hosts: [String] = []
    /// The host that `status` and `dropAfter` apply to; nil means every host.
    nonisolated(unsafe) static var bad: String?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let range = request.value(forHTTPHeaderField: "Range")
        Self.requested.append(range)
        let host = request.url?.host ?? "", hit = Self.bad == nil || Self.bad == host
        Self.hosts.append(host)
        var start = 0, status = hit ? Self.status : 200
        var headers = Self.ranges ? ["Accept-Ranges": "bytes"] : [:]
        if Self.ranges, status == 200, let range, let from = Int(range.dropFirst(6).dropLast()) {
            start = from
            status = 206
            headers["Content-Range"] = "bytes \(from)-\(Self.body.count - 1)/\(Self.body.count)"
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!,
                            cacheStoragePolicy: .notAllowed)
        let end = min(Self.body.count, ((hit ? Self.dropAfter : nil) ?? Self.stallAfter).map { start + $0 } ?? Self.body.count)
        client?.urlProtocol(self, didLoad: Self.body[start..<end])
        if hit, Self.dropAfter != nil {
            // Like a real line: the bytes are handed over before it drops.
            Thread.sleep(forTimeInterval: 0.1)
            client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
        }
        else if Self.stallAfter == nil { client?.urlProtocolDidFinishLoading(self) }
    }
}

final class Box: @unchecked Sendable { var seen: [UpdateDownloader.Progress] = []; let lock = NSLock()
    func add(_ value: UpdateDownloader.Progress) { lock.lock(); seen.append(value); lock.unlock() }
    var last: UpdateDownloader.Progress? { lock.lock(); defer { lock.unlock() }; return seen.last }
}

@main enum UpdateDownloaderTests {
    static func main() async throws {
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print(ok ? "ok   \(name)" : "FAIL \(name)")
            if !ok { failures += 1 }
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("gp-dl-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = URL(string: "https://updates.test/app.zip")!
        let body = Data((0..<200_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        var count = 0
        func make(expected: Int = 200_000) -> (UpdateDownloader, URL, Box) {
            count += 1
            let file = folder.appendingPathComponent("\(count)"), box = Box()
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [FakeServer.self]
            FakeServer.body = body; FakeServer.ranges = true; FakeServer.status = 200
            FakeServer.dropAfter = nil; FakeServer.stallAfter = nil; FakeServer.requested = []; FakeServer.hosts = []; FakeServer.bad = nil
            return (UpdateDownloader(to: file, expected: Int64(expected), configuration: configuration) { box.add($0) }, file, box)
        }
        func failure(_ work: () async throws -> Void) async -> Error? {
            do { try await work(); return nil } catch { return error }
        }

        var (loader, file, box) = make()
        try await loader.run(from: url)
        check("whole file arrives", try Data(contentsOf: file) == body && box.last?.received == 200_000 && box.last?.resumable == true)

        (loader, file, box) = make()
        FakeServer.dropAfter = 70_000
        let lost = await failure { try await loader.run(from: url) }
        check("a dropped line is reported as a network error", (lost as? URLError)?.code == .networkConnectionLost)
        FakeServer.dropAfter = nil
        try await loader.run(from: url)
        check("retry asks only for the rest (\(FakeServer.requested))", FakeServer.requested.last == .some("bytes=70000-"))
        check("retry gives the same file", try Data(contentsOf: file) == body)

        (loader, file, box) = make()
        FakeServer.stallAfter = 50_000
        let running = Task { [loader] in await failure { try await loader.run(from: url) } }
        for _ in 0..<200 where box.last?.received != 50_000 { try await Task.sleep(for: .milliseconds(10)) }
        loader.pause()
        let paused = await running.value
        check("pause stops the transfer", paused as? UpdateDownloader.Failure == .paused)
        FakeServer.stallAfter = nil
        try await loader.run(from: url)
        check("resume completes the file", try Data(contentsOf: file) == body)

        (loader, file, box) = make()
        FakeServer.ranges = false
        FakeServer.dropAfter = 60_000
        _ = await failure { try await loader.run(from: url) }
        check("no ranges means no pause", box.last?.resumable == false)
        FakeServer.dropAfter = nil
        try await loader.run(from: url)
        check("a server without ranges starts over cleanly", try Data(contentsOf: file) == body)

        (loader, file, box) = make()
        FakeServer.status = 503
        check("a refusal is a failure", await failure { try await loader.run(from: url) } as? UpdateDownloader.Failure == .status(503))
        check("a refusal writes nothing", try Data(contentsOf: file).isEmpty)

        (loader, file, box) = make(expected: 1000)
        check("more bytes than announced is refused", await failure { try await loader.run(from: url) } as? UpdateDownloader.Failure == .tooLarge)
        (loader, file, box) = make(expected: 300_000)
        check("a short file is refused", await failure { try await loader.run(from: url) } as? UpdateDownloader.Failure == .incomplete)

        let both = UpdateDownloader.sources(version: "1.2.3", server: url)
        check("GitHub first, then the server", both.map(\.host) == ["github.com", "updates.test"] && both[0].path.hasSuffix("/v1.2.3/Bitbucket-PR-Approver-1.2.3-macOS.zip"))
        (loader, file, box) = make()
        try await loader.run(from: both)
        check("the server is not asked when GitHub works", FakeServer.hosts == ["github.com"])
        (loader, file, box) = make()
        FakeServer.bad = "github.com"; FakeServer.status = 404
        try await loader.run(from: both)
        check("GitHub refuses: the server sends it", try Data(contentsOf: file) == body && FakeServer.hosts == ["github.com", "updates.test"])
        (loader, file, box) = make()
        FakeServer.bad = "github.com"; FakeServer.dropAfter = 70_000
        try await loader.run(from: both)
        check("GitHub drops: the server sends the rest", try Data(contentsOf: file) == body && FakeServer.requested.last == .some("bytes=70000-"))
        (loader, file, box) = make()
        FakeServer.stallAfter = 50_000
        let held = Task { [loader] in await failure { try await loader.run(from: both) } }
        for _ in 0..<200 where box.last?.received != 50_000 { try await Task.sleep(for: .milliseconds(10)) }
        loader.pause()
        check("pause does not jump to the server", await held.value as? UpdateDownloader.Failure == .paused && FakeServer.hosts == ["github.com"])
        func storage(_ to: String, from: String = "https://github.com/a") -> Bool { UpdateDownloader.isReleaseStorage(from: URL(string: from), to: URL(string: to)) }
        check("only GitHub's storage may be redirected to", storage("https://release-assets.githubusercontent.com/x") && !storage("https://evil.test/x")
              && !storage("http://release-assets.githubusercontent.com/x") && !storage("https://release-assets.githubusercontent.com/x", from: "https://updates.test/a"))
        exit(failures == 0 ? 0 : 1)
    }
}
