import AppKit
import SwiftUI
import UserNotifications

/// Tells macOS about committed branches. One branch has one notification; a newer commit replaces it.
@MainActor final class CommitNotifier: NSObject, ObservableObject {
    static let shared = CommitNotifier()
    /// Set when the person clicks a notification.
    @Published var opened: String?
    @Published private(set) var blocked = false

    func activate() { UNUserNotificationCenter.current().delegate = self }

    func refreshPermission() async {
        blocked = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    func announce(_ records: [BranchRecord]) async {
        let center = UNUserNotificationCenter.current()
        // Asked at the first commit, when it is clear what it is for.
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return await refreshPermission() }
        blocked = false
        // After a long absence one line is enough.
        guard records.count <= 3 else {
            return await post("commits", title: "\(records.count) nhánh vừa có commit", subtitle: "", body: "Bấm để chọn nhánh đích và tạo PR.")
        }
        for record in records {
            let open = record.open.values.map { "#\($0.number)" }.sorted().joined(separator: ", ")
            await post(record.id, title: record.branch, subtitle: record.repository,
                       body: record.subject + "\n" + (open.isEmpty ? "Bấm để chọn nhánh đích và tạo PR." : "PR \(open) đang mở sẽ nhận commit này sau khi push."))
        }
    }

    func withdraw(_ id: String) { UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [id]) }

    private func post(_ id: String, title: String, subtitle: String, body: String) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.subtitle = subtitle
        content.body = body
        content.sound = .default
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }
}

extension CommitNotifier: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let id = response.notification.request.identifier
        await MainActor.run { opened = id }
    }
}

/// Branches that got commits in the repositories of the Git page, kept until their pull requests are finished.
@MainActor final class CommitInbox: ObservableObject {
    @Published private(set) var records: [BranchRecord] = []
    /// What is being done for a branch right now, by record.
    @Published private(set) var working: [String: String] = [:]
    @Published private(set) var failures: [String: [String: String]] = [:]
    @Published private(set) var problems: [String: String] = [:]
    @Published private(set) var readError = ""
    @Published private(set) var reading = false

    private struct Store: Codable { var records: [BranchRecord] = []; var cursors: [String: String] = [:] }
    private struct Found { let path: String, repository: String, event: CommitWatch.Event }
    private struct Scan { var found: [Found] = []; var cursors: [String: String] = [:]; var stamps: [String: Date] = [:]; var pushed: [String: Bool] = [:] }
    private let file: URL
    private var cursors: [String: String] = [:]
    private var stamps: [String: Date] = [:]
    private var scanning = false
    private var readAt = Date.distantPast
    /// Changes whenever a record does, so a slow answer about an older state is dropped.
    private var versions: [String: Int] = [:]

    /// Branches with something left to do. The settled ones stay stored, so a later commit knows their pull requests.
    var visible: [BranchRecord] { records.filter { !$0.settled || working[$0.id] != nil } }

    init(file: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("GitPulse/committed-branches.json")) {
        self.file = file
        if let data = try? Data(contentsOf: file), let store = try? JSONDecoder().decode(Store.self, from: data) {
            records = store.records
            cursors = store.cursors
        }
    }

    // MARK: Finding commits

    func tick(_ repositories: [String], app: AppModel) {
        guard !scanning, !repositories.isEmpty || !records.isEmpty else { return }
        scanning = true
        let cursors = cursors, stamps = stamps, records = records
        Task {
            defer { scanning = false }
            let scan = await Task.detached(priority: .utility) { Self.scan(repositories, cursors: cursors, stamps: stamps, records: records) }.value
            await apply(scan, app: app)
        }
    }

    nonisolated private static func scan(_ repositories: [String], cursors: [String: String], stamps: [String: Date], records: [BranchRecord]) -> Scan {
        var scan = Scan()
        // A worktree shares branches and remotes with its repository, so its commits are listed under the repository:
        // that folder is still there after the worktree is removed.
        var places: [(folder: String, repository: String)] = []
        var cursors = cursors
        for repository in repositories {
            places.append((repository, repository))
            let mark = repository + "/.git/worktrees"
            for tree in CommitWatch.worktrees(of: repository) where !repositories.contains(tree) {
                places.append((tree, repository))
                // One added while we were watching is new in full, not old news.
                if cursors[mark] != nil, cursors[tree] == nil { cursors[tree] = "" }
            }
            if cursors[mark] == nil { scan.cursors[mark] = "seen" }
        }
        for (path, home) in places {
            guard let folder = CommitWatch.directory(of: path) else { continue }
            // Nothing is written to the log, nothing to read. A repository without a log still gets its starting point.
            let changed = (try? FileManager.default.attributesOfItem(atPath: CommitWatch.logFile(in: folder).path))?[.modificationDate] as? Date ?? .distantPast
            if stamps[path] == changed, cursors[path] != nil { continue }
            scan.stamps[path] = changed
            let result = CommitWatch.events(log: CommitWatch.recentLog(in: folder), branch: CommitWatch.currentBranch(in: folder), after: cursors[path])
            scan.cursors[path] = result.cursor
            guard !result.events.isEmpty else { continue }
            let remote = BitbucketRemote.url(at: path)
            guard let repository = BitbucketRemote.repository(in: remote) else { continue }
            scan.found += result.events.filter { PullRequestTargets.offers(source: $0.branch, remote: remote) }
                .map { Found(path: home, repository: repository, event: $0) }
        }
        for record in records {
            guard let folder = CommitWatch.directory(of: record.path) else { continue }
            scan.pushed[record.id] = CommitWatch.remoteTip(of: record.branch, in: folder) == record.commit
        }
        return scan
    }

    private func apply(_ scan: Scan, app: AppModel) async {
        stamps.merge(scan.stamps) { $1 }
        var next = records
        for index in next.indices { if let pushed = scan.pushed[next[index].id] { next[index].pushed = pushed } }
        var touched: [String] = []
        for found in scan.found {
            let id = found.repository.lowercased() + "|" + found.event.branch
            if let index = next.firstIndex(where: { $0.id == id }) { next[index].add(found.event, path: found.path) } else {
                next.append(BranchRecord(repository: found.repository, path: found.path, event: found.event))
            }
            if !touched.contains(id) { touched.append(id) }
            versions[id, default: 0] += 1
        }
        let moved = scan.cursors.contains { cursors[$0.key] != $0.value }
        cursors.merge(scan.cursors) { $1 }
        next = Array(next.sorted { $0.date > $1.date }.prefix(100))
        if next != records { records = next } else if !moved { return }
        save()
        guard !touched.isEmpty else { return }
        for id in touched { failures[id] = nil; problems[id] = nil }
        if app.authenticated { await readOpen(records.filter { touched.contains($0.id) }, app: app) }
        await CommitNotifier.shared.announce(records.filter { touched.contains($0.id) })
    }

    private func save() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(Store(records: records, cursors: cursors)).write(to: file, options: .atomic)
    }

    // MARK: The person's choices

    func edit(_ id: String, _ change: (inout BranchRecord) -> Void) {
        guard working[id] == nil, let index = records.firstIndex(where: { $0.id == id }) else { return }
        change(&records[index])
        save()
    }

    func toggle(_ target: String, for id: String) {
        failures[id]?[target] = nil
        edit(id) { record in
            if record.extra.contains(target) { record.extra.removeAll { $0 == target } }
            else if record.ticked.remove(target) == nil { record.ticked.insert(target) }
        }
    }

    func remove(_ id: String) {
        guard working[id] == nil else { return }
        records.removeAll { $0.id == id }
        failures[id] = nil; problems[id] = nil
        save()
        CommitNotifier.shared.withdraw(id)
    }

    // MARK: Bitbucket

    /// Pull requests are merged elsewhere, so the list asks again when it is shown.
    func refreshOpen(_ app: AppModel, force: Bool = false) async {
        await CommitNotifier.shared.refreshPermission()
        guard app.authenticated, !reading, !records.isEmpty, force || Date().timeIntervalSince(readAt) > 30 else { return }
        reading = true
        defer { reading = false }
        await readOpen(records, app: app)
        readAt = Date()
    }

    private func readOpen(_ list: [BranchRecord], app: AppModel) async {
        let config = app.pipelineConfig
        for record in list {
            let version = versions[record.id, default: 0]
            do {
                let open = try await app.pullRequestCreator(repository: record.repository, config: config).open(from: record.branch)
                readError = ""
                guard version == versions[record.id, default: 0], working[record.id] == nil else { continue }
                accept(open, for: record.id)
            } catch {
                // The rest would fail for the same reason.
                readError = error.localizedDescription
                return
            }
        }
    }

    private func accept(_ open: [String: OpenPullRequest], for id: String) {
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        var record = records[index]
        if !record.update(open: open) { records.remove(at: index); CommitNotifier.shared.withdraw(id) }
        else if record != records[index] { records[index] = record } else { return }
        save()
    }

    func create(_ id: String, app: AppModel) async {
        guard working[id] == nil, let record = records.first(where: { $0.id == id }), !record.pending.isEmpty else { return }
        working[id] = "Đang chuẩn bị…"
        failures[id] = nil; problems[id] = nil
        do {
            let result = try await app.createPullRequests(path: record.path, branch: record.branch, targets: record.pending,
                                                          title: record.title.isEmpty ? record.subject : record.title,
                                                          description: record.details) { working[id] = $0 }
            versions[id, default: 0] += 1
            accept(result.open, for: id)
            markPushed(id, record.commit)
            if !result.failures.isEmpty { failures[id] = result.failures }
            if !result.created.isEmpty {
                CommitNotifier.shared.withdraw(id)
                app.message = "Đã tạo \(result.created.count) PR từ \(record.branch). Link đã được sao chép."
            }
        } catch { problems[id] = error.localizedDescription }
        working[id] = nil
    }

    func push(_ id: String) async {
        guard working[id] == nil, let record = records.first(where: { $0.id == id }) else { return }
        working[id] = "Đang push…"
        problems[id] = nil
        do {
            try await BitbucketRemote.publish(record.branch, at: record.path)
            markPushed(id, record.commit)
        } catch { problems[id] = error.localizedDescription }
        working[id] = nil
    }

    private func markPushed(_ id: String, _ commit: String) {
        guard let index = records.firstIndex(where: { $0.id == id && $0.commit == commit }) else { return }
        records[index].pushed = true
        save()
    }
}
