import Foundation

/// Owner session with the control plane. The server forgets it after 8 hours or a restart, so an
/// expired session is signed in again with the saved password and the request is sent once more.
@MainActor final class ControlPlaneSession {
    struct Reply {
        let data: Data
        let status: Int

        var errorCode: String? {
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            return (json?["error"] as? [String: Any])?["code"] as? String
        }

        /// A 503 without our JSON comes from the proxy: the backend never saw the request.
        var isProxyOutage: Bool {
            status == 503 && (try? JSONSerialization.jsonObject(with: data)) == nil
        }

        /// The backend refused before doing anything, so signing in and sending again is safe.
        /// Other 401/403 replies are about permissions or Bitbucket; a new session cannot fix them.
        var isSessionExpired: Bool {
            (status == 401 && ["SESSION_INVALID", "SESSION_REQUIRED"].contains(errorCode ?? "")) ||
                (status == 403 && ["CSRF_INVALID", "CSRF_REQUIRED"].contains(errorCode ?? ""))
        }
    }

    enum SignIn {
        case accepted
        /// No usable password: only the user can continue.
        case rejected(Reply)
        /// Server or network trouble; the password was not judged.
        case unavailable(Reply)
    }

    typealias Transport = (URLRequest) async throws -> Reply

    private let transport: Transport
    private let savedPassword: () -> String?
    private let sleep: (Int) async throws -> Void
    private var csrf = ""
    /// Changes with every sign-in or sign-out; tells a late 401 that a new session already exists.
    private var generation = 0
    private var renewal: Task<SignIn, Error>?

    init(savedPassword: @escaping () -> String?,
         sleep: @escaping (Int) async throws -> Void = { try await Task.sleep(for: .seconds($0)) },
         transport: @escaping Transport) {
        self.savedPassword = savedPassword
        self.sleep = sleep
        self.transport = transport
    }

    /// Signs in with a password, or resumes/opens a password-less local session when it is nil.
    func signIn(origin: URL, password: String?) async throws -> SignIn {
        let started = generation
        var reply = try await transport(Self.signInRequest(origin: origin, password: password))
        // A local backend without an owner password refuses passwords and hands out sessions freely.
        if password != nil, reply.status == 409, reply.errorCode == "AUTH_DISABLED" {
            reply = try await transport(Self.signInRequest(origin: origin, password: nil))
        }
        if (200..<300).contains(reply.status), let token = Self.token(in: reply.data) {
            // Signed out, or signed in elsewhere, while this was on its way: do not bring it back.
            guard started == generation else { throw CancellationError() }
            csrf = token
            generation += 1
            return .accepted
        }
        return [400, 401, 403].contains(reply.status) ? .rejected(reply) : .unavailable(reply)
    }

    func forget() {
        generation += 1
        csrf = ""
        renewal?.cancel()
        renewal = nil
    }

    /// `patient` waits out a short proxy outage (redeploy); background reads are polled again anyway.
    /// `ended` is true when the session is gone and the saved password cannot bring it back.
    func send(_ request: URLRequest, origin: URL, patient: Bool,
              waiting: (Int) -> Void = { _ in }) async throws -> (reply: Reply, ended: Bool) {
        var result = try await attempt(request, origin: origin)
        guard patient else { return result }
        for delay in [2, 4, 8, 10, 12] where result.reply.isProxyOutage {
            waiting(delay)
            try await sleep(delay)
            result = try await attempt(request, origin: origin)
        }
        return result
    }

    private func attempt(_ request: URLRequest, origin: URL) async throws -> (reply: Reply, ended: Bool) {
        let used = generation
        let reply = try await transport(signed(request))
        guard reply.isSessionExpired else { return (reply, false) }
        if used == generation {
            switch try await renew(origin: origin) {
            case .accepted: break
            case .rejected: return (reply, true)
            case .unavailable(let outage): return (outage, false)
            }
        }
        return (try await transport(signed(request)), false)
    }

    /// Requests that expire together share one sign-in.
    private func renew(origin: URL) async throws -> SignIn {
        if let renewal { return try await renewal.value }
        let task = Task { try await signIn(origin: origin, password: savedPassword()) }
        renewal = task
        defer { if renewal == task { renewal = nil } }
        return try await task.value
    }

    private func signed(_ request: URLRequest) -> URLRequest {
        guard request.httpMethod != "GET", !csrf.isEmpty else { return request }
        var request = request
        request.setValue(csrf, forHTTPHeaderField: "X-CSRF-Token")
        return request
    }

    private static func signInRequest(origin: URL, password: String?) throws -> URLRequest {
        let path = password == nil ? "/api/session" : "/api/session/login"
        guard let url = URL(string: path, relativeTo: origin)?.absoluteURL else { throw URLError(.badURL) }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let password {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: ["password": password])
        }
        return request
    }

    private static func token(in data: Data) -> String? {
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard json?["success"] as? Bool == true else { return nil }
        return (json?["data"] as? [String: Any])?["csrfToken"] as? String
    }
}
