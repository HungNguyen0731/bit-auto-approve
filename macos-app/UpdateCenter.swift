import AppKit
import CryptoKit
import SwiftUI

/// The one place that knows how the app update is going. The sidebar, Settings, the app menu and the
/// sheet all read this object; it is separate from AppModel so progress only redraws what shows it.
@MainActor
final class UpdateCenter: ObservableObject {
    enum Notes: Equatable { case none, loading, loaded(ReleaseNotes), failed(String) }

    @Published private(set) var phase: UpdatePhase = .idle
    @Published private(set) var manifest: UpdateManifest?
    @Published private(set) var meter = TransferMeter()
    /// True once the server's reply says it can continue a partial file.
    @Published private(set) var canPause = false
    @Published private(set) var notes: Notes = .none
    @Published private(set) var releasedAt: Date?
    @Published private(set) var lastChecked: Date?
    /// Set after a confirmed update, until the person closes "what's new".
    @Published private(set) var welcome: String?
    @Published var presenting = false

    let current: String
    private let session: URLSession
    private let origin: () -> URL?
    private var downloader: UpdateDownloader?
    private var stageFolder: URL?
    private var candidate: URL?
    private var work: Task<Void, Never>?
    private var notesVersion: String?
    private var checking = false
    private var shownAt = Date.distantPast
    private static let bundleId = "com.hungnv.bitbucket-pr-approver.mac"
    private static let welcomeKey = "lastWelcomedVersion"

    init(session: URLSession, current: String, origin: @escaping () -> URL?) {
        self.session = session
        self.current = current
        self.origin = origin
    }

    var actions: [UpdateAction] { phase.actions(canPause: canPause) }

    /// A version waiting to be installed, for the badge in the sidebar.
    var pendingVersion: String? { manifest?.version }

    func perform(_ action: UpdateAction) {
        switch action {
        case .check: Task { await check(manual: true) }
        case .updateNow: start()
        case .downloadInBackground: start(); presenting = false
        case .pause: downloader?.pause()
        case .resume: start()
        case .cancel: cancel()
        case .retry: retry()
        case .restart: Task { await restart() }
        case .later: presenting = false
        }
    }

    func show() {
        presenting = true
        if case .idle = phase { Task { await check(manual: true) } }
        if let version = manifest?.version { loadNotes(version) }
    }

    // MARK: Check

    /// `manual` reports "nothing new" and failures; the background check stays silent.
    func check(manual: Bool = false) async {
        guard !checking, !phase.isWorking else { return }
        if case .failed(let stage, _, _) = phase, stage != .check, !manual { return }
        checking = true
        defer { checking = false }
        let before = phase
        if manual { phase = .checking }
        do {
            let found = try await fetch()
            lastChecked = Date()
            // The person may have started the download while a silent check was on its way.
            guard manual || phase == before else { return }
            if let found {
                manifest = found
                phase = .available
                loadNotes(found.version)
            } else {
                manifest = nil
                if manual || phase == .available { phase = .upToDate }
            }
        } catch {
            guard manual else { return }
            fail(.check, error)
        }
    }

    private func fetch() async throws -> UpdateManifest? {
        guard let base = origin(), let url = URL(string: "/api/mac-app/latest", relativeTo: base)?.absoluteURL else {
            throw problem("Chưa có địa chỉ server để kiểm tra bản mới.")
        }
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 4096,
              let envelope = try? JSONDecoder().decode(Envelope<UpdateManifest>.self, from: data),
              envelope.success, let manifest = envelope.data,
              manifest.version.range(of: #"^\d+\.\d+\.\d+$"#, options: .regularExpression) != nil,
              (manifest.downloadUrl == "/downloads/Bitbucket-PR-Approver-\(manifest.version)-macOS.zip" ||
               manifest.downloadUrl == "/downloads/GitPulse-\(manifest.version)-macOS.zip"),
              manifest.sha256.range(of: #"^[a-fA-F0-9]{64}$"#, options: .regularExpression) != nil,
              (100_000...100_000_000).contains(manifest.sizeBytes) else {
            throw problem("Server trả thông tin bản mới không hợp lệ.")
        }
        return manifest.version.compare(current, options: .numeric) == .orderedDescending ? manifest : nil
    }

    // MARK: Download and verify

    private func start() {
        guard work == nil, let manifest, !phase.isWorking || phase == .paused else { return }
        phase = .downloading
        work = Task {
            await prepare(manifest)
            work = nil
        }
    }

    private func retry() {
        guard case .failed(let stage, _, _) = phase else { return }
        if stage == .check || manifest == nil { phase = .idle; Task { await check(manual: true) } } else { start() }
    }

    private func cancel() {
        let running = work
        running?.cancel()
        Task {
            await running?.value
            guard phase == .downloading || phase == .paused || phase == .available else { return }
            discard()
            meter = TransferMeter()
            phase = manifest == nil ? .idle : .available
        }
    }

    /// Ends with a verified app in a private folder. The installed app has not changed yet.
    private func prepare(_ manifest: UpdateManifest) async {
        var stage = UpdateStage.download
        do {
            guard let base = origin(), let url = URL(string: manifest.downloadUrl, relativeTo: base)?.absoluteURL,
                  url.originString == base.originString else { throw problem("Địa chỉ tải không thuộc server đang dùng.") }
            let folder = try await stagingFolder()
            let archive = folder.appendingPathComponent("update.zip")
            if meter.total != Int64(manifest.sizeBytes) { meter = TransferMeter(total: Int64(manifest.sizeBytes)) }

            let loader = downloader ?? UpdateDownloader(to: archive, expected: Int64(manifest.sizeBytes),
                                                        configuration: session.configuration) { [weak self] progress in
                // The main queue keeps the order in which the bytes came.
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.record(progress) } }
            }
            downloader = loader
            try await loader.run(from: UpdateDownloader.sources(version: manifest.version, server: url))
            meter.record(Int64(manifest.sizeBytes), at: ProcessInfo.processInfo.systemUptime)
            loader.close()
            downloader = nil

            stage = .verify
            phase = .verifying
            candidate = try await verify(archive, in: folder, against: manifest)
            phase = .ready
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
                .announcement: "Bản \(manifest.version) đã sẵn sàng cài đặt", .priority: NSAccessibilityPriorityLevel.medium.rawValue,
            ])
        } catch UpdateDownloader.Failure.paused {
            meter.pause()
            phase = .paused
        } catch {
            meter.pause()
            guard !Task.isCancelled else { return }
            // A dropped line keeps the partial file, so a retry continues instead of starting over.
            if !(error is URLError) { discard() }
            fail(stage, error)
        }
    }

    private func record(_ progress: UpdateDownloader.Progress) {
        guard phase == .downloading else { return }
        if canPause != progress.resumable { canPause = progress.resumable }
        let now = Date()
        guard now.timeIntervalSince(shownAt) >= 0.15 || progress.received == meter.total else { return }
        shownAt = now
        meter.record(progress.received, at: ProcessInfo.processInfo.systemUptime)
    }

    private func stagingFolder() async throws -> URL {
        if let stageFolder, FileManager.default.fileExists(atPath: stageFolder.path) { return stageFolder }
        downloader?.close()
        downloader = nil
        try refuseSecondCopy()
        guard let bundledHelper = Bundle.main.url(forResource: "update-app", withExtension: "sh") else {
            throw problem("Bản app hiện tại thiếu trình cập nhật. Hãy tải bản mới từ website.")
        }
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("bitbucket-pr-update-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        stageFolder = folder
        let helper = folder.appendingPathComponent("update-app.sh")
        try FileManager.default.copyItem(at: bundledHelper, to: helper)
        // Before downloading: a folder we cannot write to must not cost a download.
        do { try await run("/bin/zsh", [helper.path, "--preflight", AppModel.installLocation.path]) }
        catch { throw problem("Không ghi được vào \(AppModel.installLocation.path). App vẫn là bản cũ. \(error.localizedDescription)") }
        return folder
    }

    private func verify(_ archive: URL, in folder: URL, against manifest: UpdateManifest) async throws -> URL {
        let intact = try await Task.detached {
            let bytes = try Data(contentsOf: archive)
            return bytes.count == manifest.sizeBytes &&
                SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined() == manifest.sha256.lowercased()
        }.value
        guard intact else { throw problem("File tải về không khớp SHA-256. Không cài đặt.") }
        let unpacked = folder.appendingPathComponent("unpacked", isDirectory: true)
        try FileManager.default.createDirectory(at: unpacked, withIntermediateDirectories: false)
        try await run("/usr/bin/ditto", ["-xk", archive.path, unpacked.path])
        let named = ["GitPulse.app", "Bitbucket PR Approver.app"].map { unpacked.appendingPathComponent($0, isDirectory: true) }
        let app = FileManager.default.fileExists(atPath: named[0].path) ? named[0] : named[1]
        guard let bundle = Bundle(url: app), bundle.bundleIdentifier == Self.bundleId,
              bundle.infoDictionary?["CFBundleShortVersionString"] as? String == manifest.version else {
            throw problem("Ứng dụng trong bản tải về không hợp lệ.")
        }
        try await run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
        return app
    }

    // MARK: Install

    /// Always installs the one copy in the person's own Applications folder, wherever this copy was opened from.
    private func restart() async {
        guard phase == .ready, let manifest, let candidate, let stageFolder else { return }
        phase = .installing
        do {
            try refuseSecondCopy()
            // It may have waited for hours since it was verified.
            try await run("/usr/bin/codesign", ["--verify", "--deep", "--strict", candidate.path])
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = [stageFolder.appendingPathComponent("update-app.sh").path, candidate.path, AppModel.installLocation.path,
                                 String(ProcessInfo.processInfo.processIdentifier), manifest.version,
                                 Bundle.main.bundleURL.path, AppModel.updateResultFile.path]
            try process.run()
            phase = .restarting
            try? await Task.sleep(for: .milliseconds(600))
            // The helper cannot replace the bundle until this process exits. SwiftUI can keep
            // a sheet alive after terminate(_:) returns, so exit after the verified helper starts.
            Darwin.exit(EXIT_SUCCESS)
        } catch {
            discard()
            fail(.install, error)
        }
    }

    private func refuseSecondCopy() throws {
        let own = ProcessInfo.processInfo.processIdentifier, target = AppModel.installLocation.path
        if NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleId)
            .contains(where: { $0.processIdentifier != own && $0.bundleURL?.path == target }) {
            throw problem("Một cửa sổ GitPulse khác đang chạy từ \(target). Thoát nó rồi thử lại.")
        }
    }

    /// How the update that restarted the app ended, as the installer wrote it.
    /// Returns what to say in a toast when there is no "what's new" to show.
    func finish(_ result: AppUpdateResult) -> String? {
        guard result.succeeded else {
            phase = .failed(.install, reason: result.reason.isEmpty ? "Trình cài đặt không cho biết lý do." : result.reason, offline: false)
            return "Chưa cài được bản \(result.version), app vẫn là bản cũ. \(result.reason)"
        }
        let defaults = UserDefaults.standard
        guard UpdateWelcome.shouldShow(installed: result.version, running: current, lastShown: defaults.string(forKey: Self.welcomeKey)) else {
            return "Đã cập nhật lên \(result.version) · \(result.target)"
        }
        defaults.set(current, forKey: Self.welcomeKey)
        welcome = current
        loadNotes(current)
        presenting = true
        return nil
    }

    func closeWelcome() {
        presenting = false
    }

    /// After the sheet is gone, so it does not change its content while closing.
    func sheetClosed() { welcome = nil }

    // MARK: Release notes

    private struct Release: Decodable { let body: String?; let published_at: String? }

    /// From the same GitHub release the server takes the download from.
    func loadNotes(_ version: String, again: Bool = false) {
        guard again || notesVersion != version else { return }
        notesVersion = version
        notes = .loading
        releasedAt = nil
        Task {
            do {
                var request = URLRequest(url: URL(string: "https://api.github.com/repos/HungNguyen0731/bit-auto-approve/releases/tags/v\(version)")!)
                request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                request.timeoutInterval = 15
                let session = URLSession(configuration: .ephemeral)
                defer { session.finishTasksAndInvalidate() }
                let (data, response) = try await session.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 500_000 else {
                    throw problem("GitHub chưa trả ghi chú của bản này.")
                }
                let release = try JSONDecoder().decode(Release.self, from: data)
                guard notesVersion == version else { return }
                releasedAt = release.published_at.flatMap { try? Date($0, strategy: .iso8601) }
                notes = .loaded(ReleaseNotes(markdown: release.body ?? ""))
            } catch {
                guard notesVersion == version else { return }
                notes = .failed(explain(error).reason)
            }
        }
    }

    // MARK: Helpers

    private func discard() {
        downloader?.close()
        downloader = nil
        candidate = nil
        if let stageFolder { try? FileManager.default.removeItem(at: stageFolder) }
        stageFolder = nil
        canPause = false
    }

    private func fail(_ stage: UpdateStage, _ error: Error) {
        let (reason, offline) = explain(error)
        phase = .failed(stage, reason: reason, offline: offline)
    }

    private func explain(_ error: Error) -> (reason: String, offline: Bool) {
        switch error {
        case let error as URLError:
            switch error.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed: return ("Mất kết nối mạng.", true)
            case .timedOut: return ("Server không phản hồi kịp.", true)
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed: return ("Không kết nối được tới server.", true)
            default: return (error.localizedDescription, false)
            }
        case UpdateDownloader.Failure.status(let code): return ("Server chưa gửi được bản cập nhật (HTTP \(code)). Thử lại sau ít phút.", false)
        case UpdateDownloader.Failure.tooLarge, UpdateDownloader.Failure.incomplete:
            return ("File tải về không đúng dung lượng đã công bố.", false)
        default: return (error.localizedDescription, false)
        }
    }

    private func problem(_ message: String) -> NSError {
        NSError(domain: "App Update", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    private func run(_ path: String, _ arguments: [String]) async throws {
        let (status, detail) = try await Task.detached {
            let process = Process()
            let errors = Pipe()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments
            process.standardError = errors
            try process.run()
            let details = errors.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (process.terminationStatus, String(decoding: details, as: UTF8.self))
        }.value
        guard status == 0 else {
            throw problem(detail.isEmpty ? "Không xác minh được bản cập nhật." : detail.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}
