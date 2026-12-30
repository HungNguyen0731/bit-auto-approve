import Foundation

struct OpenPullRequest: Codable, Equatable {
    let number: Int
    let url: String
}

/// Which branches one source branch can be sent to. No credentials and no network access here.
enum PullRequestTargets {
    static let standard = ["dev", "qc", "uat", "prod"]
    /// Prod is always a deliberate extra tick.
    static let preselected: Set<String> = ["dev", "qc", "uat"]
    private static let shared: Set<String> = Set(standard + ["main", "master", "develop"])

    /// Ticked branches in release order, then the typed ones; never the source itself, never twice.
    static func list(ticked: Set<String>, typed: String, source: String) -> [String] {
        var seen: Set<String> = [source]
        let extra = typed.split(whereSeparator: { $0 == "," || $0.isWhitespace }).map(String.init)
        return (standard.filter(ticked.contains) + extra).filter { seen.insert($0).inserted }
    }

    /// After a commit only a working branch is worth asking about.
    static func offers(source: String, remote: String) -> Bool {
        !source.isEmpty && !source.contains(" ") && !shared.contains(source.lowercased())
            && remote.range(of: #"^(git@|ssh://([^@/]+@)?|https://([^@/]+@)?)(altssh\.)?bitbucket\.org[:/]"#, options: .regularExpression) != nil
    }
}

/// Creates pull requests in one Bitbucket repository. The caller supplies sign-in and transport.
struct PullRequestCreator {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
    struct Created {
        let pullRequest: OpenPullRequest
        let status: Int
        let data: Data
        let location: String?
    }

    let base: String
    let repository: String
    let authorize: (inout URLRequest) -> Void
    let send: (URLRequest) async throws -> (Data, URLResponse)

    /// Open pull requests from the branch, by destination.
    func open(from source: String) async throws -> [String: OpenPullRequest] {
        let quoted = source.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        var parts = URLComponents(string: "\(base)/repositories/\(repository)/pullrequests/")
        parts?.queryItems = [URLQueryItem(name: "q", value: "source.branch.name=\"\(quoted)\" AND state=\"OPEN\""),
                             URLQueryItem(name: "pagelen", value: "50")]
        // URLComponents leaves "+" alone, and a server reads it as a space.
        let query = parts?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        parts?.percentEncodedQuery = query
        guard let url = parts?.url else { throw Failure(message: "Tên repository không hợp lệ: \(repository)") }
        let (data, response) = try await exchange(URLRequest(url: url))
        guard response.statusCode == 200,
              let values = Self.json(data)?["values"] as? [[String: Any]] else {
            throw Failure(message: "Không đọc được các PR đang mở. " + Self.reason(data, response))
        }
        var result: [String: OpenPullRequest] = [:]
        for value in values {
            let from = value["source"] as? [String: Any]
            let origin = (from?["repository"] as? [String: Any])?["full_name"] as? String
            guard Self.branch(from) == source, origin == nil || origin?.lowercased() == repository.lowercased(),
                  let target = Self.branch(value["destination"]), let number = value["id"] as? Int else { continue }
            result[target] = OpenPullRequest(number: number, url: link(number))
        }
        return result
    }

    func create(from source: String, to target: String, title: String, description: String, reviewers: Set<String>) async throws -> Created {
        guard let url = URL(string: "\(base)/repositories/\(repository)/pullrequests/?fields=id,links.html.href") else {
            throw Failure(message: "Tên repository không hợp lệ: \(repository)")
        }
        var body: [String: Any] = ["title": title, "description": description, "close_source_branch": false,
                                   "source": ["branch": ["name": source]], "destination": ["branch": ["name": target]]]
        if !reviewers.isEmpty { body["reviewers"] = reviewers.sorted().map { ["uuid": $0] } }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await exchange(request)
        guard [200, 201].contains(response.statusCode) else { throw Failure(message: Self.reason(data, response)) }
        let location = response.value(forHTTPHeaderField: "Location")
        guard let number = Self.json(data)?["id"] as? Int
                ?? location.flatMap({ Int($0.split(separator: "/").last ?? "") }) else {
            throw Failure(message: "Bitbucket đã nhận nhưng không trả số PR. Kiểm tra trên Bitbucket.")
        }
        return Created(pullRequest: OpenPullRequest(number: number, url: link(number)),
                       status: response.statusCode, data: data, location: location)
    }

    private func exchange(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        var request = request
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        authorize(&request)
        let (data, response) = try await send(request)
        guard let http = response as? HTTPURLResponse else { throw Failure(message: "Không nhận được phản hồi từ Bitbucket.") }
        return (data, http)
    }

    private func link(_ number: Int) -> String { "https://bitbucket.org/\(repository)/pull-requests/\(number)" }

    private static func json(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private static func branch(_ side: Any?) -> String? {
        ((side as? [String: Any])?["branch"] as? [String: Any])?["name"] as? String
    }

    private static func reason(_ data: Data, _ response: HTTPURLResponse) -> String {
        let error = json(data)?["error"] as? [String: Any]
        let words = [error?["message"], error?["detail"]].compactMap { $0 as? String }.filter { !$0.isEmpty }
        let status = "Bitbucket báo HTTP \(response.statusCode)"
        if !words.isEmpty { return status + ": " + words.joined(separator: ": ") }
        return [301, 302, 401].contains(response.statusCode) ? status + ": phiên Bitbucket đã hết hạn, hãy đăng nhập lại." : status + "."
    }
}
