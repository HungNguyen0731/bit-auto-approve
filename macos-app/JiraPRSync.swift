import Foundation
import Darwin

struct JiraReleaseVersion: Codable, Equatable {
    let id: String
    let name: String
    let projectID: String
    static func read(_ object: [String:Any], projectID: String) -> JiraReleaseVersion? {
        guard object["released"] as? Bool == false, object["archived"] as? Bool == false,
              let id = object["id"] as? String, id.range(of: "^[0-9]+$", options: .regularExpression) != nil,
              let name = object["name"] as? String,
              String(describing: object["projectId"] ?? "") == projectID else { return nil }
        return JiraReleaseVersion(id: id, name: String(name.prefix(255)), projectID: projectID)
    }
}

struct JiraIssueSnapshot {
    let projectID: String
    let fixVersions: Set<String>
    static func read(_ data: Data) throws -> JiraIssueSnapshot {
        guard data.count <= 2_000_000,
              let object = try JSONSerialization.jsonObject(with: data) as? [String:Any],
              let fields = object["fields"] as? [String:Any], let project = fields["project"] as? [String:Any],
              let id = project["id"] as? String, id.range(of: "^[0-9]+$", options: .regularExpression) != nil,
              let versions = fields["fixVersions"] as? [[String:Any]], versions.allSatisfy({ $0["id"] is String }) else {
            throw TeamsNotificationError("Jira thiếu project hoặc Fix Version; chưa thay đổi task.")
        }
        return JiraIssueSnapshot(projectID: id, fixVersions: Set(versions.compactMap { $0["id"] as? String }))
    }
}

struct JiraSyncHTTPError: LocalizedError {
    let status: Int
    let delay: TimeInterval
    let message: String
    var errorDescription: String? { message }
    static func delay(_ raw: String?) -> TimeInterval {
        let formatter = DateFormatter(); formatter.locale = Locale(identifier:"en_US_POSIX"); formatter.timeZone = TimeZone(secondsFromGMT:0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        let seconds = raw.flatMap { Double($0) ?? formatter.date(from:$0)?.timeIntervalSinceNow } ?? 300
        return seconds.isFinite ? max(60, seconds) : 300
    }
}

struct JiraConnection {
    enum Resource {
        case issue, links, versions(Int), version(String)
    }
    let reference: JiraIssueReference
    let config: TeamsNotificationConfig
    let cloudID: String?
    let snapshot: JiraIssueSnapshot
    let client: JiraIssueClient
    var route: String { cloudID == nil ? "Jira site" : "Atlassian API" }

    func request(_ resource: Resource, method: String = "GET", body: [String:Any]? = nil) throws -> URLRequest {
        var req = try JiraIssueClient.request(reference: reference, config: config, cloudID: cloudID)
        // Start from the locally validated origin/route; never follow a provider-supplied URL.
        var url = req.url!.deletingLastPathComponent().deletingLastPathComponent()
        var query: [URLQueryItem] = []
        switch resource {
        case .issue:
            url = url.appendingPathComponent("issue").appendingPathComponent(reference.key)
            query = [URLQueryItem(name: "fields", value: "project,fixVersions"), URLQueryItem(name: "updateHistory", value: "false")]
        case .links:
            url = url.appendingPathComponent("issue").appendingPathComponent(reference.key).appendingPathComponent("remotelink")
        case .versions(let offset):
            guard offset >= 0 else { throw TeamsNotificationError("Phân trang Jira không hợp lệ.") }
            url = url.appendingPathComponent("project").appendingPathComponent(snapshot.projectID).appendingPathComponent("version")
            query = [URLQueryItem(name: "startAt", value: String(offset)), URLQueryItem(name: "maxResults", value: "50"),
                     URLQueryItem(name: "status", value: "unreleased"), URLQueryItem(name: "orderBy", value: "-sequence")]
        case .version(let id):
            guard id.range(of: "^[0-9]+$", options: .regularExpression) != nil else { throw TeamsNotificationError("Version Jira không hợp lệ.") }
            url = url.appendingPathComponent("version").appendingPathComponent(id)
        }
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        parts.queryItems = query.isEmpty ? nil : query
        req.url = parts.url; req.httpMethod = method
        if method != "GET" {
            guard ["basic","bearer","cookie"].contains(config.jiraAuthType ?? "none"),
                  URL(string: JiraIssueReference.normalizedBase(config.jiraBaseURL)) == reference.base else {
                throw TeamsNotificationError("Cần xác thực Jira đã cấu hình để gắn PR/Fix Version.")
            }
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try body.map { try JSONSerialization.data(withJSONObject: $0) }
        }
        return req
    }
    func perform(_ resource: Resource, method: String = "GET", body: [String:Any]? = nil, accepted: Set<Int> = [200]) async throws -> Data {
        let (data, http) = try await client.response(request(resource, method: method, body: body))
        guard accepted.contains(http.statusCode) else {
            let delay = JiraSyncHTTPError.delay(http.value(forHTTPHeaderField: "Retry-After"))
            let message = JiraIssueClient.failure(status: http.statusCode, data: data, mode: config.jiraAuthType ?? "none", route: route)
            throw JiraSyncHTTPError(status: http.statusCode, delay: delay, message: message)
        }
        guard data.count <= 2_000_000 else { throw TeamsNotificationError("Phản hồi Jira quá lớn; dừng đồng bộ.") }
        return data
    }
    func latestUnreleased() async throws -> JiraReleaseVersion? {
        var offset = 0
        for _ in 0..<20 {
            let data = try await perform(.versions(offset))
            guard let page = try JSONSerialization.jsonObject(with: data) as? [String:Any],
                  let rows = page["values"] as? [[String:Any]], page["startAt"] as? Int == offset else {
                throw TeamsNotificationError("Danh sách release Jira không hợp lệ.")
            }
            // Jira sequence is the order displayed in Releases; descending selects the latest.
            if let selected = rows.compactMap({ JiraReleaseVersion.read($0, projectID: snapshot.projectID) }).first { return selected }
            let next = offset + rows.count
            if page["isLast"] as? Bool == true || (page["total"] as? Int).map({ next >= $0 }) == true { return nil }
            guard !rows.isEmpty, next > offset else { throw TeamsNotificationError("Phân trang release Jira không tiến triển.") }
            offset = next
        }
        throw TeamsNotificationError("Jira vượt 20 trang release; chưa chọn Fix Version.")
    }
    func version(_ id: String) async throws -> JiraReleaseVersion? {
        let data = try await perform(.version(id))
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String:Any] else { throw TeamsNotificationError("Không đọc được release Jira.") }
        guard object["id"] as? String == id else { throw TeamsNotificationError("Jira trả sai release ID.") }
        return JiraReleaseVersion.read(object, projectID: snapshot.projectID)
    }
    func issue() async throws -> JiraIssueSnapshot { try JiraIssueSnapshot.read(await perform(.issue)) }
    func hasPR(_ url: String) async throws -> Bool {
        let data = try await perform(.links)
        guard let links = try JSONSerialization.jsonObject(with: data) as? [[String:Any]] else { throw TeamsNotificationError("Không đọc được liên kết Jira.") }
        return links.contains {
            guard let value = ($0["object"] as? [String:Any])?["url"] as? String,
                  let expected = URLComponents(string: url), let actual = URLComponents(string: value) else { return false }
            return actual.scheme == expected.scheme && actual.host == expected.host && actual.port == expected.port
                && actual.user == nil && actual.password == nil
                && actual.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) == expected.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        }
    }
    func addPR(repo: String, number: Int, title: String) async throws {
        guard PRIdentity.repository(repo) == repo, number > 0 else { throw TeamsNotificationError("PR không hợp lệ để gắn vào Jira.") }
        let body: [String:Any] = ["globalId": "gitpulse:bitbucket:\(repo):\(number)",
            "application": ["type":"com.hungnv.gitpulse.bitbucket", "name":"Bitbucket"], "relationship":"pull request",
            "object": ["url":"https://bitbucket.org/\(repo)/pull-requests/\(number)", "title":"\(repo) #\(number): \(String(title.prefix(500)))"]]
        _ = try await perform(.links, method: "POST", body: body, accepted: [200,201])
    }
    func addVersion(_ id: String) async throws {
        guard id.range(of: "^[0-9]+$", options: .regularExpression) != nil else { throw TeamsNotificationError("Fix Version không hợp lệ.") }
        // Add one member instead of replacing the field, preserving concurrent/manual versions.
        _ = try await perform(.issue, method: "PUT", body: ["update":["fixVersions":[["add":["id":id]]]]], accepted: [204])
    }
}

struct JiraPRSyncRecord: Codable, Identifiable {
    let id: String
    let repository: String
    let number: Int
    let ticket: String
    let site: String
    var linkDone = false
    var releaseDone = false
    var selectedVersion: JiraReleaseVersion?
    var detail = "Chờ đồng bộ"
    var retryAt = Date.distantPast
    var leaseUntil = Date.distantPast
    var owner = ""
    var updatedAt = Date()
    var complete: Bool { linkDone && releaseDone }
    static func key(site: String, repo: String, number: Int, ticket: String) -> String { site + "|" + repo + "|\(number)|" + ticket }
}

// Independent of Teams delivery: new comment references can sync after a notice was sent.
// A short persisted lease serializes local writers; every retried mutation first reads remote state.
final class JiraPRSyncLedger {
    private struct Store: Codable { var version = 1; var records: [String:JiraPRSyncRecord] = [:] }
    let url: URL
    init(url: URL) { self.url = url }
    private func access<T>(_ body: (inout Store) throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions:0o700])
        let fd = open(url.path + ".lock", O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw TeamsNotificationError("Không mở được khóa đồng bộ Jira.") }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { throw TeamsNotificationError("Không khóa được sổ Jira.") }
        defer { flock(fd, LOCK_UN) }
        var store = FileManager.default.fileExists(atPath:url.path) ? try JSONDecoder().decode(Store.self, from:Data(contentsOf:url)) : Store()
        guard store.version == 1, store.records.allSatisfy({ key, item in
            key == item.id && key == JiraPRSyncRecord.key(site:item.site,repo:item.repository,number:item.number,ticket:item.ticket)
                && PRIdentity.repository(item.repository) == item.repository && item.number > 0
                && item.ticket.range(of:"^[A-Z][A-Z0-9_]*-[0-9]+$",options:.regularExpression) != nil
        }) else { throw TeamsNotificationError("Sổ Jira không hợp lệ; dừng đồng bộ.") }
        let result = try body(&store)
        try JSONEncoder().encode(store).write(to:url,options:.atomic)
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
        return result
    }
    func claim(reference: JiraIssueReference, repo: String, number: Int, now: Date = Date()) throws -> JiraPRSyncRecord? {
        try access { store in
            let site = reference.base.absoluteString
            let id = JiraPRSyncRecord.key(site:site,repo:repo,number:number,ticket:reference.key)
            var entry = store.records[id] ?? JiraPRSyncRecord(id:id,repository:repo,number:number,ticket:reference.key,site:site)
            guard !entry.complete, entry.retryAt <= now, entry.leaseUntil <= now else { return nil }
            entry.owner = UUID().uuidString; entry.leaseUntil = now.addingTimeInterval(180)
            store.records[id] = entry; return entry
        }
    }
    func save(_ entry: inout JiraPRSyncRecord, releaseLease: Bool = false) throws {
        entry.updatedAt = Date()
        try access { store in
            guard let current = store.records[entry.id], !entry.owner.isEmpty, current.owner == entry.owner else {
                throw TeamsNotificationError("Lượt đồng bộ Jira đã đổi; dừng ghi.")
            }
            entry.leaseUntil = releaseLease ? .distantPast : Date().addingTimeInterval(180)
            if releaseLease { entry.owner = "" }
            store.records[entry.id] = entry
        }
    }
    func retryPending() throws {
        try access { store in
            for key in Array(store.records.keys) where store.records[key]?.complete == false && (store.records[key]?.leaseUntil ?? .distantFuture) <= Date() {
                store.records[key]?.retryAt = .distantPast
            }
        }
    }
    func all() throws -> [JiraPRSyncRecord] { try access { $0.records.values.sorted { $0.updatedAt > $1.updatedAt } } }
}

@MainActor final class JiraPRSynchronizer {
    let client: JiraIssueClient
    let ledger: JiraPRSyncLedger
    init(client: JiraIssueClient, ledger: JiraPRSyncLedger) { self.client = client; self.ledger = ledger }
    func sync(reference: JiraIssueReference, repo: String, number: Int, title: String, config: TeamsNotificationConfig,
              authorize: () async throws -> Bool) async throws {
        guard config.syncJira else { return }
        guard reference.base == URL(string:JiraIssueReference.normalizedBase(config.jiraBaseURL)) else {
            throw TeamsNotificationError("\(reference.key): khác Jira URL cấu hình; không gửi credential hay cập nhật task.")
        }
        guard var entry = try ledger.claim(reference:reference,repo:repo,number:number) else { return }
        do {
            let connection = try await client.connection(reference:reference,config:config)
            let prURL = "https://bitbucket.org/\(repo)/pull-requests/\(number)"
            if !entry.linkDone {
                if try await !connection.hasPR(prURL) {
                    guard try await authorize() else { throw TeamsNotificationError("PR đã đổi trạng thái, nhánh hoặc ticket; hoãn đồng bộ.") }
                    try ledger.save(&entry)
                    try await connection.addPR(repo:repo,number:number,title:title)
                    guard try await connection.hasPR(prURL) else { throw TeamsNotificationError("Chưa xác nhận được link PR; sẽ đọc lại trước khi thử tiếp.") }
                }
                entry.linkDone = true; entry.detail = "Đã gắn PR; chờ Fix Version"; try ledger.save(&entry)
            }
            if !entry.releaseDone {
                var snapshot = try await connection.issue()
                if entry.selectedVersion == nil { entry.selectedVersion = try await connection.latestUnreleased(); try ledger.save(&entry) }
                guard var version = entry.selectedVersion else { throw TeamsNotificationError("Project chưa có release Unreleased; đã giữ link PR, chờ bản phát hành.") }
                guard snapshot.projectID == version.projectID else { throw TeamsNotificationError("Task đã chuyển project; dừng gán Fix Version.") }
                // Recover a possibly successful PUT before looking for a newer release. If the
                // selected version was released meanwhile, never move this old task forward.
                if !snapshot.fixVersions.contains(version.id) {
                    if try await connection.version(version.id) == nil {
                        guard let latest = try await connection.latestUnreleased() else { throw TeamsNotificationError("Release đã phát hành/archive và chưa có bản Unreleased thay thế.") }
                        version = latest; entry.selectedVersion = latest; try ledger.save(&entry)
                    }
                    guard try await authorize() else { throw TeamsNotificationError("PR đã đổi trạng thái, nhánh hoặc ticket; hoãn đồng bộ.") }
                    guard try await connection.version(version.id) != nil else { throw TeamsNotificationError("Release vừa phát hành/archive; sẽ chọn lại ở lượt sau.") }
                    snapshot = try await connection.issue()
                    guard snapshot.projectID == version.projectID else { throw TeamsNotificationError("Task đã chuyển project; dừng gán Fix Version.") }
                    if !snapshot.fixVersions.contains(version.id) {
                        try ledger.save(&entry)
                        try await connection.addVersion(version.id)
                        guard try await connection.issue().fixVersions.contains(version.id) else { throw TeamsNotificationError("Chưa xác nhận được Fix Version; sẽ đọc lại trước khi thử tiếp.") }
                    }
                }
                entry.releaseDone = true; entry.detail = "Đã gắn PR · Fix Version: \(version.name)"
            }
            try ledger.save(&entry,releaseLease:true)
        } catch {
            entry.retryAt = Date().addingTimeInterval((error as? JiraSyncHTTPError)?.delay ?? 300)
            if let safe = error as? TeamsNotificationError { entry.detail = safe.message }
            else if let http = error as? JiraSyncHTTPError { entry.detail = http.message }
            else if let read = error as? PRReadError { entry.detail = read.localizedDescription }
            else { entry.detail = "Kết nối Jira gián đoạn; đọc lại trạng thái trước khi thử tiếp." }
            try ledger.save(&entry,releaseLease:true)
            if let read = error as? PRReadError { throw read }
            if let http = error as? JiraSyncHTTPError, [401,403,429].contains(http.status) { throw http }
        }
    }
}
