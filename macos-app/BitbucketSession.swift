import Foundation

// One Bitbucket browser session: the Cookie header and its CSRF token always travel together.
// Nothing here logs, stores or prints a credential.
struct BitbucketSession: Equatable {
    let cookie: String
    let csrfToken: String

    struct Identity: Equatable {
        let uuid: String
        let displayName: String
    }

    enum Failure: LocalizedError, Equatable {
        case empty, wrongSite(String), noCookie, noCsrf
        case notSignedIn, rateLimited, rejected(Int), badResponse

        var errorDescription: String? {
            switch self {
            case .empty: return "Clipboard đang trống."
            case .wrongSite(let host): return "cURL này gọi tới \(host), không phải bitbucket.org. Hãy copy một request của bitbucket.org."
            case .noCookie: return "Không tìm thấy Cookie. Trong DevTools → Network, chuột phải một request có \"!api\" → Copy as cURL (bash)."
            case .noCsrf: return "Có Cookie nhưng thiếu CSRF (cookie csrftoken hoặc header x-csrftoken). Hãy copy lại toàn bộ cURL."
            case .notSignedIn: return "Bitbucket báo phiên này chưa đăng nhập hoặc đã hết hạn (HTTP 401)."
            case .rateLimited: return "Bitbucket đang giới hạn số request (HTTP 429). Đợi vài phút rồi thử lại."
            case .rejected(403): return "Bitbucket từ chối (HTTP 403). Kiểm tra VPN/mạng: IP của máy này phải nằm trong whitelist."
            case .rejected(let code): return "Bitbucket từ chối phiên này (HTTP \(code))."
            case .badResponse: return "Bitbucket trả dữ liệu không đọc được khi kiểm tra phiên."
            }
        }
    }

    static let apiBase = "https://bitbucket.org/!api/2.0"
    private static let apiURL = URL(string: apiBase + "/user")!

    // MARK: Cookies

    /// Builds the Cookie header a browser would send to the internal API, minus analytics cookies
    /// (they only make the header too large for the server to store).
    static func cookieHeader(from cookies: [HTTPCookie], now: Date = Date()) -> String {
        let usable = cookies.filter { cookie in
            guard matches(domain: cookie.domain), pathMatches(cookie.path), !isAnalytics(cookie.name),
                  !cookie.value.isEmpty, isSafe(cookie.name), isSafe(cookie.value) else { return false }
            if let expires = cookie.expiresDate, expires <= now { return false }
            return true
        }
        // Most specific path first; a host-only cookie wins over a domain cookie of the same name.
        let ordered = usable.sorted {
            if $0.path.count != $1.path.count { return $0.path.count > $1.path.count }
            let left = $0.domain.hasPrefix("."), right = $1.domain.hasPrefix(".")
            if left != right { return !left }
            return $0.name < $1.name
        }
        var seen = Set<String>()
        return ordered.filter { seen.insert($0.name).inserted }
            .map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
    }

    static func csrf(inCookieHeader header: String) -> String {
        pairs(header).first { $0.name.lowercased() == "csrftoken" }?.value ?? ""
    }

    private static func matches(domain: String) -> Bool {
        let host = domain.lowercased()
        return host == "bitbucket.org" || host == ".bitbucket.org"
    }

    private static func pathMatches(_ path: String) -> Bool {
        let target = "/!api/2.0/user"
        if path.isEmpty || path == "/" || path == target { return true }
        return target.hasPrefix(path.hasSuffix("/") ? path : path + "/")
    }

    private static func isAnalytics(_ name: String) -> Bool {
        let lower = name.lowercased()
        return ["_ga", "_gid", "_gat", "_gcl", "_fbp", "_hj", "_mkto", "_uet", "__utm", "ajs_", "amp_", "amplitude",
                "optimizely", "optanon", "amcv_", "mbox"].contains { lower.hasPrefix($0) }
    }

    private static func isSafe(_ text: String) -> Bool {
        !text.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7f || $0 == ";" }
    }

    private static func pairs(_ header: String) -> [(name: String, value: String)] {
        header.split(separator: ";").compactMap { part in
            guard let equals = part.firstIndex(of: "=") else { return nil }
            let name = part[..<equals].trimmingCharacters(in: .whitespaces)
            let value = part[part.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? nil : (name, value)
        }
    }

    /// Normalizes a pasted header: drops junk and analytics cookies. Empty when it is not a cookie list.
    static func cleanCookie(_ raw: String) -> String {
        let text = stripHeader(raw, name: "cookie")
        let separators = CharacterSet(charactersIn: "()<>@,;:\\\"/[]?={} \t")
        var seen = Set<String>()
        return pairs(text).filter { pair in
            pair.name.rangeOfCharacter(from: separators) == nil && isSafe(pair.name) && isSafe(pair.value)
                && !isAnalytics(pair.name) && seen.insert(pair.name).inserted
        }.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
    }

    static func cleanCsrf(_ raw: String) -> String {
        let text = stripHeader(raw, name: "x-csrftoken")
        return text.contains(where: \.isWhitespace) ? "" : text
    }

    private static func stripHeader(_ raw: String, name: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.lowercased().hasPrefix(name + ":") {
            text = String(text.dropFirst(name.count + 1)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if text.count >= 2, let first = text.first, first == text.last, first == "\"" || first == "'" {
            text = String(text.dropFirst().dropLast())
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Pasted text

    /// Accepts Copy as cURL (bash), Copy as fetch, copied request headers, or a bare Cookie value.
    static func parse(_ text: String) throws -> BitbucketSession {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { throw Failure.empty }
        var cookie = "", csrf = ""
        func take(_ name: String, _ value: String) {
            switch name.trimmingCharacters(in: .whitespaces).lowercased() {
            case "cookie": if cookie.isEmpty { cookie = cleanCookie(value) }
            case "x-csrftoken": if csrf.isEmpty { csrf = cleanCsrf(value) }
            default: break
            }
        }

        if input.hasPrefix("curl ") || input.hasPrefix("curl\t") {
            let words = shellWords(input)
            var index = 1
            while index < words.count {
                let word = words[index]
                let next = index + 1 < words.count ? words[index + 1] : ""
                switch word {
                case "-H", "--header":
                    if let colon = next.firstIndex(of: ":") { take(String(next[..<colon]), String(next[next.index(after: colon)...])) }
                    index += 1
                case "-b", "--cookie":
                    take("cookie", next); index += 1
                case "-X", "--request", "-d", "--data", "--data-raw", "--data-binary", "-A", "--user-agent", "-e", "--referer":
                    index += 1
                default:
                    if let url = URL(string: word), let host = url.host?.lowercased(), url.scheme?.hasPrefix("http") == true,
                       host != "bitbucket.org" { throw Failure.wrongSite(host) }
                }
                index += 1
            }
        } else {
            let lines = input.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
            for (index, line) in lines.enumerated() {
                let next = index + 1 < lines.count ? lines[index + 1] : ""
                for name in ["cookie", "x-csrftoken"] {
                    let lower = line.lowercased()
                    if lower == name || lower == name + ":" { take(name, next) } // DevTools puts the value on the next line
                    else if lower.hasPrefix(name + ":") { take(name, String(line.dropFirst(name.count + 1))) }
                    else if lower.hasPrefix("\"\(name)\":") { take(name, jsonString(String(line.dropFirst(name.count + 3)))) }
                }
            }
            if cookie.isEmpty, lines.count == 1 { cookie = cleanCookie(input) }
        }

        guard !cookie.isEmpty else { throw Failure.noCookie }
        if csrf.isEmpty { csrf = self.csrf(inCookieHeader: cookie) }
        guard !csrf.isEmpty else { throw Failure.noCsrf }
        return BitbucketSession(cookie: cookie, csrfToken: csrf)
    }

    private static func jsonString(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespaces)
        if text.hasSuffix(",") { text.removeLast() }
        return (try? JSONDecoder().decode(String.self, from: Data(text.utf8))) ?? ""
    }

    /// The bash quoting that browsers emit: '…', "…", $'…' and backslash line continuations.
    private static func shellWords(_ command: String) -> [String] {
        let chars = Array(command.replacingOccurrences(of: "\r\n", with: "\n"))
        var words: [String] = [], word = "", started = false, i = 0
        func hex(_ start: Int, _ limit: Int) -> (Character, Int)? {
            var end = start
            while end < chars.count, end - start < limit, chars[end].isHexDigit { end += 1 }
            guard end > start, let code = UInt32(String(chars[start..<end]), radix: 16), let scalar = UnicodeScalar(code) else { return nil }
            return (Character(scalar), end)
        }
        while i < chars.count {
            let c = chars[i]
            if c == "'" {
                started = true; i += 1
                while i < chars.count, chars[i] != "'" { word.append(chars[i]); i += 1 }
                i += 1
            } else if c == "$", i + 1 < chars.count, chars[i + 1] == "'" {
                started = true; i += 2
                while i < chars.count, chars[i] != "'" {
                    guard chars[i] == "\\", i + 1 < chars.count else { word.append(chars[i]); i += 1; continue }
                    let escape = chars[i + 1]
                    if escape == "u" || escape == "x", let (value, end) = hex(i + 2, escape == "u" ? 4 : 2) {
                        word.append(value); i = end
                    } else {
                        word.append(escape == "n" ? "\n" : escape == "r" ? "\r" : escape == "t" ? "\t" : escape); i += 2
                    }
                }
                i += 1
            } else if c == "\"" {
                started = true; i += 1
                while i < chars.count, chars[i] != "\"" {
                    if chars[i] == "\\", i + 1 < chars.count, "\"\\$`".contains(chars[i + 1]) { i += 1 }
                    word.append(chars[i]); i += 1
                }
                i += 1
            } else if c == "\\", i + 1 < chars.count {
                if chars[i + 1] != "\n" { word.append(chars[i + 1]); started = true }
                i += 2
            } else if c.isWhitespace {
                if started { words.append(word); word = ""; started = false }
                i += 1
            } else {
                word.append(c); started = true; i += 1
            }
        }
        if started { words.append(word) }
        return words
    }

    // MARK: Saving

    struct Candidate {
        let id: String, name: String
        var username: String?
        /// Bitbucket user last confirmed for this account on this Mac.
        var owner: String?
    }

    /// The account a confirmed sign-in belongs to, or nil when it needs a new one. An account known to be someone
    /// else's is never chosen. `opened` is the account the sign-in was started from; without other evidence it only
    /// counts when a person has just signed in (`trusted`), not for a remembered session.
    static func account(for user: Identity, email: String?, among all: [Candidate], opened: String?, trusted: Bool) -> String? {
        func same(_ left: String, _ right: String) -> Bool { left.caseInsensitiveCompare(right) == .orderedSame }
        func pick(_ found: [Candidate]) -> String? { (found.first { $0.id == opened } ?? found.first)?.id }
        if let id = pick(all.filter { $0.owner.map { same($0, user.uuid) } ?? false }) { return id }
        let unknown = all.filter { $0.owner == nil }
        if let email, let id = pick(unknown.filter { same($0.username ?? "", email) || same($0.name, email) }) { return id }
        // A name alone is weaker evidence, so it has to point at exactly one account of nobody else's address.
        let nobody = unknown.filter { !($0.username ?? "").contains("@") }
        let local = email.flatMap { $0.split(separator: "@").first.map(String.init) }
        let named = nobody.filter { account in
            same(account.name, "Bitbucket - \(user.displayName)") || (local.map { same(account.name, $0) } ?? false)
        }
        if named.count == 1 { return named[0].id }
        return trusted ? nobody.first { $0.id == opened }?.id : nil
    }

    // MARK: Requests

    static func applyHeaders(to request: inout URLRequest, cookie: String, csrfToken: String, referer: String) {
        request.httpShouldHandleCookies = false
        if !cookie.isEmpty { request.setValue(cookie, forHTTPHeaderField: "Cookie") }
        if !csrfToken.isEmpty { request.setValue(csrfToken, forHTTPHeaderField: "x-csrftoken") }
        request.setValue("XMLHttpRequest", forHTTPHeaderField: "x-requested-with")
        request.setValue("frontbucket", forHTTPHeaderField: "x-bitbucket-frontend")
        request.setValue("https://bitbucket.org", forHTTPHeaderField: "origin")
        request.setValue(referer, forHTTPHeaderField: "referer")
    }

    /// Only the signed-in user endpoint proves that a cookie works: Bitbucket also sets cookies for visitors.
    static func identity(cookie: String, using session: URLSession) async throws -> Identity {
        var request = URLRequest(url: apiURL)
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        applyHeaders(to: &request, cookie: cookie, csrfToken: "", referer: "https://bitbucket.org/")
        let (data, response) = try await session.data(for: request)
        return try identity(status: (response as? HTTPURLResponse)?.statusCode ?? 0, data: data)
    }

    /// The primary address of the signed-in user. Nil when Bitbucket does not tell; the user's UUID then decides alone.
    static func email(cookie: String, using session: URLSession) async -> String? {
        var request = URLRequest(url: URL(string: apiBase + "/user/emails")!)
        request.timeoutInterval = 10
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        applyHeaders(to: &request, cookie: cookie, csrfToken: "", referer: "https://bitbucket.org/")
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return email(in: data)
    }

    static func email(in data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["values"] as? [[String: Any]] else { return nil }
        let primary = list.first { $0["is_primary"] as? Bool == true }
        return (primary?["email"] as? String).flatMap { $0.contains("@") ? $0 : nil }
    }

    static func identity(status: Int, data: Data) throws -> Identity {
        switch status {
        case 200: break
        case 300..<400, 401: throw Failure.notSignedIn
        case 429: throw Failure.rateLimited
        default: throw Failure.rejected(status)
        }
        guard let user = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let uuid = user["uuid"] as? String, !uuid.isEmpty else { throw Failure.badResponse }
        let name = [user["display_name"], user["nickname"], user["username"]].compactMap { $0 as? String }.first { !$0.isEmpty }
        return Identity(uuid: uuid, displayName: name ?? "Bitbucket")
    }
}
