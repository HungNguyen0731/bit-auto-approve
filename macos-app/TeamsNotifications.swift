import Foundation
import Darwin

struct TeamsNotificationConfig: Codable, Equatable {
    var enabled = false
    var endpoint = "https://teams.cloud.microsoft/api/chatsvc/apac/v1/users/ME/conversations/19%3Ad51da967c6324544a320a60f55685b43%40thread.v2/messages"
    var repositories = ""
    var branches = "prod"
    var sender = ""
    var jiraBaseURL = ""
    var jiraAuthType: String?
    var jiraUsername: String?
    var jiraCredential: String?
    var jiraAPIRoute: String?
    var jiraSyncEnabled: Bool?
    var syncJira: Bool { jiraSyncEnabled != false && !jiraBaseURL.isEmpty }
    // These fields are stored separately in the encrypted vault, never in preferences.
    var bearer = ""
    var cookie = ""
    var csrf = ""
    var csrfHeader = "x-csrftoken"

    var repositoryList: [String] { Array(Set(Self.list(repositories))).sorted() }
    var branchList: [String] { Array(Set(Self.list(branches))).sorted() }
    static func list(_ text: String) -> [String] {
        text.components(separatedBy: CharacterSet(charactersIn: ",\n")).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
    var conversation: String { (try? validatedURL().path.components(separatedBy: "/conversations/").last?.components(separatedBy: "/").first) ?? "" }
    func validatedURL() throws -> URL {
        guard let u = URL(string: endpoint), u.scheme == "https", u.host == "teams.cloud.microsoft", u.port == nil,
              u.user == nil, u.password == nil, u.query == nil, u.fragment == nil,
              u.path.range(of: "^/api/chatsvc/[a-z]+/v1/users/ME/conversations/19:[A-Za-z0-9_-]+@thread\\.v2/messages$", options: .regularExpression) != nil else {
            throw TeamsNotificationError("URL phải là endpoint chatsvc HTTPS của teams.cloud.microsoft, kết thúc bằng /messages.")
        }
        return u
    }
    func validate() throws {
        _ = try validatedURL()
        guard !repositoryList.isEmpty, repositoryList.allSatisfy({ PRIdentity.repository($0) == $0 }) else {
            throw TeamsNotificationError("Nhập repository dạng workspace/repo, không dùng wildcard.")
        }
        guard !branchList.isEmpty, branchList.allSatisfy({ !$0.contains("\"") && !$0.contains("\\") && $0.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) } }) else {
            throw TeamsNotificationError("Nhập ít nhất một nhánh đích hợp lệ, ví dụ prod.")
        }
        guard !bearer.isEmpty, sender.hasPrefix("8:orgid:"), UUID(uuidString: String(sender.dropFirst(8))) != nil else {
            throw TeamsNotificationError("Cần Bearer token và fromUserId dạng 8:orgid:<UUID> từ request Teams.")
        }
        let tokenCharacters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "!#$%&'*+-.^_`|~"))
        guard !csrfHeader.isEmpty, csrfHeader.unicodeScalars.allSatisfy({ $0.isASCII && tokenCharacters.contains($0) }),
              !["authorization", "cookie", "host", "content-type", "content-length", "origin", "referer"].contains(csrfHeader.lowercased()),
              [bearer, cookie, csrf, sender].allSatisfy({ $0.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) } }) else {
            throw TeamsNotificationError("Header không hợp lệ; mỗi credential phải nằm trên một dòng.")
        }
        if !jiraBaseURL.isEmpty {
            guard let u = URL(string: jiraBaseURL), Self.safeLink(u), u.query == nil, u.fragment == nil else {
                throw TeamsNotificationError("Jira base URL phải là HTTPS, ví dụ https://company.atlassian.net.")
            }
        }
        try validateJira()
    }
    func validateJira() throws {
        let mode = jiraAuthType ?? "none"
        guard ["none", "basic", "bearer", "cookie"].contains(mode),
              ["auto", "site", "scoped"].contains(jiraAPIRoute ?? "auto"),
              [jiraUsername ?? "", jiraCredential ?? ""].allSatisfy({ $0.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) } }) else {
            throw TeamsNotificationError("Cấu hình xác thực Jira không hợp lệ.")
        }
        if mode != "none" {
            guard !jiraBaseURL.isEmpty, !(jiraCredential ?? "").isEmpty,
                  mode != "basic" || (!(jiraUsername ?? "").isEmpty && !(jiraUsername ?? "").contains(":")) else {
                throw TeamsNotificationError("Cần Jira URL và credential riêng; Basic cần email/username.")
            }
        }
    }
    mutating func normalizeJiraFields() {
        jiraBaseURL = JiraIssueReference.normalizedBase(jiraBaseURL)
        jiraUsername = jiraUsername?.trimmingCharacters(in: .whitespacesAndNewlines)
        jiraCredential = jiraCredential?.trimmingCharacters(in: .whitespacesAndNewlines)
        if !["basic", "bearer"].contains(jiraAuthType ?? "none") { jiraAPIRoute = nil }
        if jiraAuthType == "cookie", (jiraCredential ?? "").lowercased().hasPrefix("cookie:") {
            jiraCredential = String((jiraCredential ?? "").dropFirst(7)).trimmingCharacters(in: .whitespaces)
        }
        if jiraAuthType == "bearer", (jiraCredential ?? "").lowercased().hasPrefix("bearer ") {
            jiraCredential = String((jiraCredential ?? "").dropFirst(7)).trimmingCharacters(in: .whitespaces)
        }
    }
    static func safeLink(_ u: URL) -> Bool { u.scheme == "https" && u.host != nil && u.user == nil && u.password == nil }
}

struct TeamsNotificationError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct TeamsPRNotice: Codable, Identifiable {
    let id: String
    let repository: String
    let number: Int
    let targetBranch: String
    let title: String
    let html: String
    let observedAt: Date
    // Missing on legacy merge notices. Preserve the old date key so history decodes.
    let event: String?
    enum CodingKeys: String, CodingKey {
        case id, repository, number, targetBranch, title, html, cardsJSON, clientMessageID, event, state, detail, retryAt
        case observedAt = "mergedAt"
    }
    var cardsJSON: String? = nil
    let clientMessageID: String
    var state = "pending"
    var detail = "Đang chờ gửi"
    var retryAt = Date.distantPast
}

enum TeamsNoticeContent {
    static func date(_ text: String?) -> Date? {
        guard let text else { return nil }
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }
    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "'", with: "&#39;")
    }
    static func matches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text).map { String(text[$0]) } }
    }
    static func jiraLinks(text: String, base: String) -> [String] {
        let text = text.replacingOccurrences(of: "&amp;", with: "&")
        var links = matches("(?i)https://[^\\s<>\\\"'()\\[\\]]+/browse/[A-Z][A-Z0-9_]*-[0-9]+", in: text)
            .compactMap { raw -> String? in
                guard let u = URL(string: raw), TeamsNotificationConfig.safeLink(u), var c = URLComponents(url:u,resolvingAgainstBaseURL:false),
                      let range = c.path.range(of:"/browse/",options:.caseInsensitive) else { return nil }
                c.path = String(c.path[..<range.lowerBound]) + "/browse/" + c.path[range.upperBound...].uppercased()
                c.query = nil; c.fragment = nil
                return c.url?.absoluteString
            }
        if !base.isEmpty {
            for key in matches("\\b[A-Z][A-Z0-9_]*-[0-9]+\\b", in: text) {
                if !links.contains(where: { $0.hasSuffix("/browse/" + key) }) {
                    links.append(base.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/browse/" + key)
                }
            }
        }
        return Array(Set(links)).sorted()
    }
    static func make(pr: [String:Any], repo: String, conversation: String, jiraBase: String, clientMessageID: String? = nil, comments: [[String:Any]] = []) throws -> TeamsPRNotice {
        guard let number = pr["id"] as? Int, number > 0, pr["state"] as? String == "OPEN",
              let title = pr["title"] as? String, let author = pr["author"] as? [String:Any],
              let name = author["display_name"] as? String,
              let source = ((pr["source"] as? [String:Any])?["branch"] as? [String:Any])?["name"] as? String,
              let target = ((pr["destination"] as? [String:Any])?["branch"] as? [String:Any])?["name"] as? String else {
            throw TeamsNotificationError("Bitbucket thiếu nội dung PR Open.")
        }
        let link = "https://bitbucket.org/\(repo)/pull-requests/\(number)"
        var html = "<p><b>PR đang Open vào \(escape(target))</b></p><p><a href=\"\(escape(link))\">\(escape(repo)) #\(number): \(escape(String(title.prefix(500))))</a></p>"
        let createdAt = date(pr["created_on"] as? String)
        html += "<p>Người tạo: \(escape(name))<br>Nhánh: \(escape(source)) → \(escape(target))"
        if let createdAt { html += "<br>Ngày tạo: \(ISO8601DateFormatter().string(from: createdAt))" }
        html += "</p>"
        let refs = JiraIssueReference.find(pr: pr, base: jiraBase, comments: comments)
        if !refs.isEmpty {
            html += "<p>Jira: " + refs.map { "<a href=\"\(escape($0.url.absoluteString))\">\(escape($0.key))</a>" }.joined(separator: " · ") + "</p>"
        }
        return TeamsPRNotice(id: conversation + "|" + repo + "|\(number)", repository: repo, number: number, targetBranch: target, title: title, html: html,
                                observedAt: createdAt ?? Date(), event: "OPEN", clientMessageID: clientMessageID ?? String(UInt64.random(in: 1...UInt64(Int64.max))))
    }
}

struct JiraIssueReference: Hashable {
    let key: String
    let base: URL
    var url: URL { base.appendingPathComponent("browse").appendingPathComponent(key) }

    static func normalizedBase(_ raw: String) -> String {
        guard var c = URLComponents(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              let u = c.url, TeamsNotificationConfig.safeLink(u) else { return raw.trimmingCharacters(in: .whitespacesAndNewlines) }
        if (c.host ?? "").hasSuffix(".atlassian.net") { c.path = "" }
        else if let range = c.path.range(of: "/browse/") { c.path = String(c.path[..<range.lowerBound]) }
        c.query = nil; c.fragment = nil
        return c.url?.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) ?? raw
    }
    static func find(pr: [String:Any], base: String, comments: [[String:Any]] = []) -> [JiraIssueReference] {
        let rendered = ((pr["rendered"] as? [String:Any])?["description"] as? [String:Any])?["html"] as? String ?? ""
        let commentText = comments.filter { $0["deleted"] as? Bool != true }.map { comment -> String in
            let content = comment["content"] as? [String:Any] ?? [:]
            return (content["raw"] as? String ?? "") + "\n" + (content["html"] as? String ?? "")
        }.joined(separator: "\n")
        let text = (pr["title"] as? String ?? "") + "\n" + (pr["description"] as? String ?? "") + "\n" + rendered + "\n" + commentText
        let links = TeamsNoticeContent.jiraLinks(text: text, base: base)
        var seen = Set<JiraIssueReference>()
        return links.compactMap { link in
            guard let u = URL(string: link), var c = URLComponents(url: u, resolvingAgainstBaseURL: false),
                  let range = c.path.range(of: "/browse/", options: .backwards) else { return nil }
            let key = String(c.path[range.upperBound...])
            guard key.range(of: "^[A-Z][A-Z0-9_]*-[0-9]+$", options: .regularExpression) != nil else { return nil }
            c.path = String(c.path[..<range.lowerBound]); c.query = nil; c.fragment = nil
            guard let origin = c.url, TeamsNotificationConfig.safeLink(origin) else { return nil }
            let ref = JiraIssueReference(key: key, base: origin)
            return seen.insert(ref).inserted ? ref : nil
        }
    }
}

final class JiraIssueClient: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let injected: URLSession?
    private lazy var owned: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpShouldSetCookies = false; c.urlCache = nil
        c.timeoutIntervalForRequest = 8; c.timeoutIntervalForResource = 10
        return URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }()
    init(session: URLSession? = nil) { injected = session; super.init() }
    static func isCloud(_ base: URL) -> Bool {
        (base.host ?? "").hasSuffix(".atlassian.net") && base.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).isEmpty
    }
    static func request(reference: JiraIssueReference, config: TeamsNotificationConfig, cloudID: String? = nil) throws -> URLRequest {
        try config.validateJira()
        guard TeamsNotificationConfig.safeLink(reference.base), reference.key.range(of: "^[A-Z][A-Z0-9_]*-[0-9]+$", options: .regularExpression) != nil else {
            throw TeamsNotificationError("Link Jira không hợp lệ.")
        }
        let mode = config.jiraAuthType ?? "none"
        if mode != "none" {
            guard URL(string: JiraIssueReference.normalizedBase(config.jiraBaseURL)) == reference.base else {
                throw TeamsNotificationError("Link khác Jira URL đã cấu hình; không gửi credential.")
            }
        }
        let secret = config.jiraCredential ?? ""
        if mode == "bearer", secret.hasPrefix("ATATT") {
            throw TeamsNotificationError("Đây là API token Atlassian, cần chọn Email / username + API token và nhập email tạo token; không dùng Bearer.")
        }
        var base = reference.base
        if let cloudID {
            guard Self.isCloud(reference.base), ["basic", "bearer"].contains(mode), let uuid = UUID(uuidString: cloudID) else {
                throw TeamsNotificationError("Không xác định được Jira Cloud hợp lệ cho token có scopes.")
            }
            // Gateway origin and path are constructed locally, never followed from a redirect.
            base = URL(string: "https://api.atlassian.com/ex/jira/" + uuid.uuidString.lowercased())!
        } else if config.jiraAPIRoute == "scoped" {
            throw TeamsNotificationError("Cần lấy Cloud ID từ Jira URL trước khi dùng token có scopes.")
        }
        let version = Self.isCloud(reference.base) ? "3" : "2"
        var c = URLComponents(url: base.appendingPathComponent("rest/api/\(version)/issue/\(reference.key)"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "fields", value: "project,fixVersions"), URLQueryItem(name: "updateHistory", value: "false")]
        var req = URLRequest(url: c.url!); req.httpMethod = "GET"; req.httpShouldHandleCookies = false
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if mode == "basic" { req.setValue("Basic " + Data(((config.jiraUsername ?? "") + ":" + secret).utf8).base64EncodedString(), forHTTPHeaderField: "Authorization") }
        else if mode == "bearer" { req.setValue("Bearer " + secret, forHTTPHeaderField: "Authorization") }
        else if mode == "cookie" { req.setValue(secret, forHTTPHeaderField: "Cookie") }
        return req
    }
    func response(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await (injected ?? owned).data(for: request)
        guard let http = response as? HTTPURLResponse else { throw TeamsNotificationError("Không đọc được phản hồi Jira.") }
        return (data, http)
    }
    func cloudID(reference: JiraIssueReference, config: TeamsNotificationConfig) async throws -> String {
        guard Self.isCloud(reference.base), URL(string: JiraIssueReference.normalizedBase(config.jiraBaseURL)) == reference.base else {
            throw TeamsNotificationError("Jira URL phải là site Cloud đã cấu hình để tra Cloud ID.")
        }
        var req = URLRequest(url: reference.base.appendingPathComponent("_edge/tenant_info"))
        req.httpShouldHandleCookies = false; req.setValue("application/json", forHTTPHeaderField: "Accept")
        // Discovery is always anonymous: neither token nor Cookie is attached.
        let (data, http) = try await response(req)
        guard http.statusCode == 200, data.count < 100_000,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String:Any],
              let raw = obj["cloudId"] as? String, let id = UUID(uuidString: raw) else {
            throw TeamsNotificationError("Không lấy được Cloud ID từ Jira URL (HTTP \(http.statusCode)).")
        }
        return id.uuidString.lowercased()
    }
    static func failure(status: Int, data: Data, mode: String, route: String) -> String {
        let object = data.count < 100_000 ? (try? JSONSerialization.jsonObject(with: data) as? [String:Any]) : nil
        let messages = (object?["errorMessages"] as? [String] ?? []) + [object?["message"] as? String ?? "", object?["error"] as? String ?? ""]
        let signature = String(messages.joined(separator: " ").prefix(4000)).lowercased()
        let prefix = "Jira HTTP \(status) qua \(route): "
        // Classify the error without echoing server bodies, headers, account IDs or secrets.
        if signature.contains("scope") { return prefix + "token thiếu scope Jira; đồng bộ cần read:jira-work và write:jira-work hoặc các scope granular tương ứng." }
        if status == 401 { return prefix + "chưa xác thực; kiểm tra email tạo API token, token hết hạn và chế độ Basic/Bearer." }
        if status == 403 {
            if signature.contains("basic") && (signature.contains("disabled") || signature.contains("denied")) { return prefix + "Basic authentication bị chính sách tổ chức chặn; nhờ Jira admin kiểm tra." }
            return prefix + "truy cập bị từ chối; kiểm tra Browse Projects, Link Issues, Edit Issues, scope token và chính sách tổ chức."
        }
        if status == 404 { return prefix + (mode == "none" ? "đang đọc ẩn danh; ticket có thể riêng tư hoặc không tồn tại." : "ticket không tồn tại hoặc tài khoản chưa có quyền xem.") }
        if status == 429 { return prefix + "đang giới hạn lượt đọc; thử lại sau." }
        return prefix + "chưa thực hiện được thao tác Jira."
    }
    func connection(reference: JiraIssueReference, config: TeamsNotificationConfig) async throws -> JiraConnection {
        var site = config; site.jiraAPIRoute = "site"
        _ = try Self.request(reference: reference, config: site)
        var id: String?
        if config.jiraAPIRoute == "scoped" { id = try await cloudID(reference: reference, config: config) }
        var (data, http) = try await response(Self.request(reference: reference, config: config, cloudID: id))
        if (config.jiraAPIRoute ?? "auto") == "auto", [401,403].contains(http.statusCode), Self.isCloud(reference.base), ["basic","bearer"].contains(config.jiraAuthType ?? "none") {
            id = try await cloudID(reference: reference, config: config)
            (data, http) = try await response(Self.request(reference: reference, config: config, cloudID: id))
        }
        let route = id == nil ? "Jira site" : "Atlassian API"
        guard http.statusCode == 200 else {
            throw JiraSyncHTTPError(status:http.statusCode, delay:JiraSyncHTTPError.delay(http.value(forHTTPHeaderField:"Retry-After")),
                message:Self.failure(status:http.statusCode,data:data,mode:config.jiraAuthType ?? "none",route:route))
        }
        let snapshot = try JiraIssueSnapshot.read(data)
        return JiraConnection(reference: reference, config: config, cloudID: id, snapshot: snapshot, client: self)
    }
    func check(issue input: String, config: TeamsNotificationConfig) async -> String {
        var clean = config; clean.normalizeJiraFields()
        guard let ref = JiraIssueReference.find(pr: ["title":input], base:clean.jiraBaseURL).first else { return "Nhập mã/link Jira hợp lệ và Jira URL, ví dụ DP2-433." }
        do {
            let connection = try await connection(reference: ref, config: clean)
            let version = try await connection.latestUnreleased()
            return "Đọc được \(ref.key) qua \(connection.route). Release Unreleased mới nhất: \(version?.name ?? "chưa có"). Chỉ kiểm tra đọc; chưa ghi Jira/Teams."
        } catch let error as TeamsNotificationError { return error.message }
        catch let http as JiraSyncHTTPError { return http.message }
        catch { return "Chưa kết nối được Jira; kiểm tra cấu hình hoặc thử lại sau." }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}

// The file lock protects against two GitPulse processes sharing the same local store.
// Persist 'sending' before POST. A crash/timeout is uncertain and must never auto-resend.
final class TeamsNoticeLedger {
    struct Scope: Codable { var since: Date; var through: Date }
    private struct Store: Codable {
        var version = 1
        var scopes: [String:Scope] = [:]
        var notices: [String:TeamsPRNotice] = [:]
        var blockedUntil: [String:Date] = [:]
    }
    private let url: URL
    init(url: URL) { self.url = url }
    private func access<T>(_ body: (inout Store) throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let fd = open(url.path + ".lock", O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw TeamsNotificationError("Không mở được khóa sổ thông báo Teams.") }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { throw TeamsNotificationError("Không khóa được sổ thông báo Teams.") }
        defer { flock(fd, LOCK_UN) }
        var store = FileManager.default.fileExists(atPath: url.path) ? try JSONDecoder().decode(Store.self, from: Data(contentsOf: url)) : Store()
        guard store.version == 1, store.notices.allSatisfy({
            let n = $0.value
            return $0.key == n.id && PRIdentity.repository(n.repository) == n.repository && n.number > 0 && !n.targetBranch.isEmpty
                && n.id.hasSuffix("|" + n.repository + "|\(n.number)") && (UInt64(n.clientMessageID) ?? 0) > 0
                && ["pending","sending","sent","uncertain","cancelled"].contains(n.state)
        }) else {
            throw TeamsNotificationError("Sổ thông báo Teams không hợp lệ; dừng để tránh gửi trùng.")
        }
        let result = try body(&store)
        try JSONEncoder().encode(store).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        return result
    }
    func contains(_ id: String) throws -> Bool { try access { $0.notices[id] != nil } }
    func enqueue(_ notice: TeamsPRNotice) throws { try access { if $0.notices[notice.id] == nil { $0.notices[notice.id] = notice } } }
    func retryRejected(conversation: String) throws {
        try access { store in
            store.blockedUntil.removeValue(forKey: conversation)
            for id in Array(store.notices.keys) where id.hasPrefix(conversation + "|") && store.notices[id]?.state == "pending" {
                store.notices[id]?.retryAt = .distantPast
            }
        }
    }
    func all(conversation: String) throws -> [TeamsPRNotice] {
        try access { $0.notices.values.filter { $0.id.hasPrefix(conversation + "|") }.sorted { $0.observedAt > $1.observedAt } }
    }
    func ready(conversation: String, now: Date = Date()) throws -> [TeamsPRNotice] {
        try access { store in
            guard now >= (store.blockedUntil[conversation] ?? .distantPast) else { return [] }
            return store.notices.values.filter {
                $0.id.hasPrefix(conversation + "|") && $0.state == "pending" && $0.event == "OPEN" && $0.retryAt <= now
            }.sorted { $0.observedAt < $1.observedAt }
        }
    }
    func retireLegacyPending(conversation: String) throws {
        try access { store in
            for id in Array(store.notices.keys) where id.hasPrefix(conversation + "|") && store.notices[id]?.state == "pending" && store.notices[id]?.event != "OPEN" {
                store.notices[id]?.state = "cancelled"
                store.notices[id]?.detail = "Bỏ qua thông báo merge cũ; hiện chỉ báo PR Open"
            }
        }
    }
    func cancel(_ id: String) throws {
        try access { store in
            guard store.notices[id]?.state == "pending" else { return }
            store.notices[id]?.state = "cancelled"
            store.notices[id]?.detail = "Bỏ qua: PR đã đóng hoặc đổi nhánh đích"
        }
    }
    func claim(_ id: String, refreshingWith fresh: TeamsPRNotice? = nil, now: Date = Date()) throws -> TeamsPRNotice? {
        try access { store in
            guard var n = store.notices[id], n.event == "OPEN", n.state == "pending", n.retryAt <= now,
                  now >= (store.blockedUntil[id.components(separatedBy: "|")[0]] ?? .distantPast) else { return nil }
            if let fresh {
                guard fresh.id == n.id, fresh.clientMessageID == n.clientMessageID, fresh.event == "OPEN" else {
                    throw TeamsNotificationError("Nội dung thông báo không khớp sổ gửi.")
                }
                let retry = n.retryAt; n = fresh; n.retryAt = retry
            }
            n.state = "sending"; n.detail = "Đã bắt đầu gửi; nếu gián đoạn sẽ không tự gửi lại"
            store.notices[id] = n; return n
        }
    }
    func finish(_ id: String, result: TeamsMessageClient.Result) throws {
        try access { store in
            guard var n = store.notices[id], n.state == "sending" else { throw TeamsNotificationError("Trạng thái gửi Teams không hợp lệ.") }
            switch result {
            case .sent: n.state = "sent"; n.detail = "Teams đã nhận (201 Created)"
            case .rejected(let status, let delay):
                n.state = "pending"; n.retryAt = Date().addingTimeInterval(delay)
                store.blockedUntil[id.components(separatedBy: "|")[0]] = n.retryAt
                n.detail = "Teams HTTP \(status); \([401,403].contains(status) ? "cập nhật Bearer/Cookie/CSRF" : "chờ thử lại")"
            case .uncertain: n.state = "uncertain"; n.detail = "Chưa rõ Teams đã nhận chưa; không tự gửi lại để tránh trùng"
            }
            store.notices[id] = n
        }
    }
}

final class TeamsMessageClient: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    enum Result { case sent, rejected(Int, TimeInterval), uncertain }
    private lazy var session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpShouldSetCookies = false; c.urlCache = nil
        c.timeoutIntervalForRequest = 20; c.timeoutIntervalForResource = 25
        return URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }()
    static func request(config: TeamsNotificationConfig, notice: TeamsPRNotice) throws -> URLRequest {
        try config.validate()
        var req = URLRequest(url: try config.validatedURL()); req.httpMethod = "POST"; req.httpShouldHandleCookies = false
        req.setValue("Bearer " + config.bearer, forHTTPHeaderField: "Authorization")
        if !config.cookie.isEmpty { req.setValue(config.cookie, forHTTPHeaderField: "Cookie") }
        if !config.csrf.isEmpty { req.setValue(config.csrf, forHTTPHeaderField: config.csrfHeader) }
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("https://teams.cloud.microsoft", forHTTPHeaderField: "Origin")
        req.setValue("https://teams.cloud.microsoft/", forHTTPHeaderField: "Referer")
        req.setValue("True", forHTTPHeaderField: "x-ms-migration")
        req.setValue("redirectAs404", forHTTPHeaderField: "behavioroverride")
        let time = ISO8601DateFormatter().string(from: Date())
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "id": "-1", "type": "Message", "conversationid": config.conversation,
            "conversationLink": "blah/" + config.conversation, "from": config.sender, "fromUserId": config.sender,
            "composetime": time, "originalarrivaltime": time, "content": notice.html,
            "messagetype": "RichText/Html", "contenttype": "Text", "clientmessageid": notice.clientMessageID,
            "callId": "", "state": 0, "version": "0", "amsreferences": [], "crossPostChannels": [],
            "properties": ["importance": "", "subject": "", "title": "", "cards": "[]", "links": "[]", "mentions": "[]", "files": "[]", "formatVariant": "TEAMS"]
        ] as [String:Any])
        return req
    }
    static func classify(status: Int, retryAfter: String?) -> Result {
        if status == 201 { return .sent }
        // Only definite, non-timeout rejections can be retried automatically.
        if [400,401,403,404,405,413,415,422,429].contains(status) {
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(secondsFromGMT: 0); f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
            let delay = retryAfter.flatMap { Double($0) ?? f.date(from: $0)?.timeIntervalSinceNow } ?? (status == 429 ? 60 : 300)
            return .rejected(status, delay.isFinite ? max(30, delay) : 60)
        }
        return .uncertain
    }
    func send(_ request: URLRequest) async -> Result {
        do {
            let (_, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { return .uncertain }
            return Self.classify(status: http.statusCode, retryAfter: http.value(forHTTPHeaderField: "Retry-After"))
        } catch { return .uncertain }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}
