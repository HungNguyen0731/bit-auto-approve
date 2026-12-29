import Foundation

// A made-up server; no network and no real password.
@MainActor final class FakeServer {
    var password: String? = "right"
    var token: String? = nil
    var issued = 0
    var signIns = 0
    var handled = 0
    var outages = 0
    var offline = false
    var forbidden = false
    var denyEverySession = false
    var signInStatus: Int?
    var slowSignIn = false

    func reply(_ status: Int, _ json: String) -> ControlPlaneSession.Reply { .init(data: Data(json.utf8), status: status) }
    func refuse(_ status: Int, _ code: String) -> ControlPlaneSession.Reply { reply(status, #"{"success":false,"error":{"code":"\#(code)"}}"#) }

    func handle(_ request: URLRequest) async throws -> ControlPlaneSession.Reply {
        await Task.yield()
        if offline { throw URLError(.notConnectedToInternet) }
        if outages > 0 { outages -= 1; return reply(503, "no available server") }
        let path = request.url!.path
        if path.hasPrefix("/api/session") {
            signIns += 1
            if slowSignIn { try await Task.sleep(for: .milliseconds(50)) }
            if let signInStatus { return reply(signInStatus, "") }
            if path == "/api/session/login" {
                guard password != nil else { return refuse(409, "AUTH_DISABLED") }
                let sent = (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data())) as? [String: String]
                guard sent?["password"] == password else { return refuse(401, "AUTH_INVALID") }
            } else if password != nil { return refuse(401, "SESSION_REQUIRED") }
            issued += 1; token = "T\(issued)"
            return reply(200, #"{"success":true,"data":{"csrfToken":"T\#(issued)"}}"#)
        }
        guard token != nil, !denyEverySession else { return refuse(401, "SESSION_INVALID") }
        if request.httpMethod != "GET", request.value(forHTTPHeaderField: "X-CSRF-Token") != token { return refuse(403, "CSRF_INVALID") }
        if forbidden { return refuse(403, "FORBIDDEN") }
        handled += 1
        return reply(200, #"{"success":true,"data":{}}"#)
    }
}

@main @MainActor enum ControlPlaneSessionTests {
    static var failures = 0
    static let origin = URL(string: "http://localhost:1")!
    static func check(_ name: String, _ ok: Bool) {
        print((ok ? "ok   " : "FAIL ") + name)
        if !ok { failures += 1 }
    }
    static func request(_ method: String) -> URLRequest {
        var request = URLRequest(url: origin.appendingPathComponent("api/jobs")); request.httpMethod = method
        return request
    }
    static func client(_ server: FakeServer, saved: String? = "right") -> ControlPlaneSession {
        ControlPlaneSession(savedPassword: { saved }, sleep: { _ in }, transport: { try await server.handle($0) })
    }
    static func accepted(_ outcome: ControlPlaneSession.SignIn?) -> Bool { if case .accepted? = outcome { true } else { false } }
    static func rejected(_ outcome: ControlPlaneSession.SignIn?) -> Bool { if case .rejected? = outcome { true } else { false } }
    static func unavailable(_ outcome: ControlPlaneSession.SignIn?) -> Bool { if case .unavailable? = outcome { true } else { false } }

    static func main() async throws {
        var server = FakeServer(), session = client(server)
        check("sign in", accepted(try await session.signIn(origin: origin, password: "right")))
        server.token = nil
        var result = try await session.send(request("POST"), origin: origin, patient: true)
        check("expired: signs in again and sends once more", result.reply.status == 200 && !result.ended && server.signIns == 2 && server.handled == 1)

        server.token = "restarted elsewhere"
        result = try await session.send(request("POST"), origin: origin, patient: true)
        check("stale CSRF: signs in again", result.reply.status == 200 && server.signIns == 3 && server.handled == 2)

        server.token = nil; server.signIns = 0; server.handled = 0; server.slowSignIn = true
        try await withThrowingTaskGroup(of: Int.self) { group in
            for _ in 0..<8 { group.addTask { try await session.send(request("GET"), origin: origin, patient: false).reply.status } }
            for try await status in group where status != 200 { failures += 1; print("FAIL shared sign-in returned \(status)") }
        }
        check("eight expired requests share one sign-in", server.signIns == 1 && server.handled == 8)

        server = FakeServer(); session = client(server, saved: "old")
        check("wrong password rejected", rejected(try await session.signIn(origin: origin, password: "old")))
        server.signIns = 0
        result = try await session.send(request("GET"), origin: origin, patient: true)
        check("wrong saved password: ends, no loop", result.ended && server.signIns == 1)

        server = FakeServer(); session = client(server, saved: nil)
        result = try await session.send(request("GET"), origin: origin, patient: true)
        check("no saved password: ends", result.ended && result.reply.status == 401)

        server = FakeServer(); session = client(server)
        _ = try await session.signIn(origin: origin, password: "right")
        server.offline = true
        do { _ = try await session.send(request("GET"), origin: origin, patient: true); check("offline throws", false) }
        catch { check("offline: network error, session not ended", error is URLError) }
        server.offline = false; server.token = nil; server.signInStatus = 502
        result = try await session.send(request("GET"), origin: origin, patient: false)
        check("server trouble while renewing: not ended", !result.ended && result.reply.status == 502)
        check("server trouble: password not judged", unavailable(try await session.signIn(origin: origin, password: "right")))

        server = FakeServer(); session = client(server)
        _ = try await session.signIn(origin: origin, password: "right")
        server.forbidden = true
        result = try await session.send(request("POST"), origin: origin, patient: true)
        check("permission 403: no new sign-in", result.reply.status == 403 && !result.ended && server.signIns == 1)

        server.forbidden = false; server.denyEverySession = true
        result = try await session.send(request("GET"), origin: origin, patient: true)
        check("still refused after renewal: stops", result.reply.status == 401 && server.signIns == 2)

        server = FakeServer(); session = client(server)
        _ = try await session.signIn(origin: origin, password: "right")
        server.outages = 3
        var waits: [Int] = []
        result = try await session.send(request("POST"), origin: origin, patient: true) { waits.append($0) }
        check("outage: change waits and is handled once", result.reply.status == 200 && waits == [2, 4, 8] && server.handled == 1)
        server.outages = 1
        check("outage: background read does not wait", try await session.send(request("GET"), origin: origin, patient: false).reply.isProxyOutage)

        server = FakeServer(); server.password = nil; session = client(server, saved: "right")
        check("password-less local backend", accepted(try await session.signIn(origin: origin, password: "right")))

        server = FakeServer(); server.slowSignIn = true; session = client(server)
        let late = Task { try await session.signIn(origin: origin, password: "right") }
        try await Task.sleep(for: .milliseconds(15))
        session.forget()
        do { _ = try await late.value; check("sign-out wins", false) } catch { check("sign-out beats a sign-in on its way", error is CancellationError) }

        print(failures == 0 ? "All passed" : "\(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }
}
