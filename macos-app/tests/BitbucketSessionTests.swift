import Foundation

// All credentials below are made up.
@main enum BitbucketSessionTests {
    static var failures = 0
    static func check(_ name: String, _ ok: Bool) {
        print((ok ? "ok   " : "FAIL ") + name)
        if !ok { failures += 1 }
    }
    static func parsed(_ text: String) -> BitbucketSession? { try? BitbucketSession.parse(text) }
    static func failure(_ text: String) -> BitbucketSession.Failure? {
        do { _ = try BitbucketSession.parse(text); return nil } catch { return error as? BitbucketSession.Failure }
    }
    static func cookie(_ name: String, _ value: String, domain: String = ".bitbucket.org", path: String = "/", expires: Date? = nil) -> HTTPCookie {
        var props: [HTTPCookiePropertyKey: Any] = [.name: name, .value: value, .domain: domain, .path: path]
        if let expires { props[.expires] = expires }
        return HTTPCookie(properties: props)!
    }
    static func status(_ code: Int, _ body: String) -> BitbucketSession.Failure? {
        do { _ = try BitbucketSession.identity(status: code, data: Data(body.utf8)); return nil } catch { return error as? BitbucketSession.Failure }
    }

    static func main() {
        let want = BitbucketSession(cookie: "cloud.session.token=aa.bb-c; csrftoken=T1", csrfToken: "T1")

        check("curl -b", parsed("curl 'https://bitbucket.org/!api/2.0/user' \\\n  -H 'accept: application/json' \\\n  -b 'cloud.session.token=aa.bb-c; csrftoken=T1' \\\n  -H 'x-csrftoken: T1' \\\n  --compressed") == want)
        check("curl -H cookie", parsed("curl 'https://bitbucket.org/x' \\\n  -H 'Cookie: cloud.session.token=aa.bb-c; csrftoken=T1' \\\n  -H 'X-CSRFToken: T1' \\\n  --compressed") == want)
        check("curl $'' escapes", parsed("curl $'https://bitbucket.org/\\u0021api/2.0/user' --cookie $'cloud.session.token=aa.bb-c; csrftoken=T1'") == want)
        check("curl double quotes", parsed("curl \"https://bitbucket.org/x\" -H \"cookie: cloud.session.token=aa.bb-c; csrftoken=T1\"") == want)
        check("curl POST body ignored", parsed("curl 'https://bitbucket.org/x' -X POST --data-raw '{\"u\":\"https://evil.test\"}' -b 'cloud.session.token=aa.bb-c; csrftoken=T1'") == want)
        check("curl other site refused", failure("curl 'https://api.github.com/x' -b 'a=b; csrftoken=T1'") == .wrongSite("api.github.com"))
        check("raw headers", parsed("accept: */*\ncookie: cloud.session.token=aa.bb-c; csrftoken=T1\nx-csrftoken: T1") == want)
        check("headers on two lines", parsed("cookie\ncloud.session.token=aa.bb-c; csrftoken=T1\nx-csrftoken\nT1") == want)
        check("copy as fetch", parsed("fetch(\"https://bitbucket.org/x\", {\n  \"headers\": {\n    \"cookie\": \"cloud.session.token=aa.bb-c; csrftoken=T1\",\n    \"x-csrftoken\": \"T1\"\n  }\n});") == want)
        check("bare cookie", parsed("cloud.session.token=aa.bb-c; csrftoken=T1") == want)
        check("header csrf beats cookie", parsed("cookie: a=1; csrftoken=OLD\nx-csrftoken: NEW")?.csrfToken == "NEW")
        check("value keeps '='", parsed("a=eyJ0==; csrftoken=T1")?.cookie == "a=eyJ0==; csrftoken=T1")
        check("analytics dropped", parsed("_ga=1; ajs_user_id=2; cloud.session.token=aa.bb-c; csrftoken=T1") == want)
        check("missing csrf", failure("cookie: cloud.session.token=aa") == .noCsrf)
        check("csrf only", failure("x-csrftoken: T1") == .noCookie)
        check("prose is not a cookie", failure("xin chao; day la ghi chu") == .noCookie)
        check("code is not a cookie", failure("let a = 1;\nlet b = 2;") == .noCookie)
        check("empty", failure("  \n") == .empty)
        check("unfinished quote is safe", failure("curl 'https://bitbucket.org/x") == .noCookie)

        let now = Date()
        let header = BitbucketSession.cookieHeader(from: [
            cookie("csrftoken", "T1"), cookie("cloud.session.token", "aa"),
            cookie("lookalike", "x", domain: "notbitbucket.org"), cookie("sub", "x", domain: "id.bitbucket.org"),
            cookie("atlassian", "x", domain: ".atlassian.com"), cookie("_ga", "x"),
            cookie("old", "x", expires: now.addingTimeInterval(-60)), cookie("other", "x", path: "/account"),
            cookie("dup", "root"), cookie("dup", "api", path: "/!api"),
        ], now: now)
        check("cookie filter", header == "dup=api; cloud.session.token=aa; csrftoken=T1")
        check("csrf from cookie", BitbucketSession.csrf(inCookieHeader: header) == "T1")
        check("first sign-in saves itself", BitbucketSession.savesItself(user: "{A}", owner: nil, fresh: true))
        check("remembered sign-in asks for a new place", !BitbucketSession.savesItself(user: "{A}", owner: nil, fresh: false))
        check("remembered owner saves itself", BitbucketSession.savesItself(user: "{a}", owner: "{A}", fresh: false))
        check("another user never overwrites by itself", !BitbucketSession.savesItself(user: "{B}", owner: "{A}", fresh: false)
              && !BitbucketSession.savesItself(user: "{B}", owner: "{A}", fresh: true))
        check("visitor has no session proof", status(401, "{}") == .notSignedIn)
        check("429", status(429, "") == .rateLimited)
        check("503", status(503, "") == .rejected(503))
        check("200 html", status(200, "<html>") == .badResponse)
        check("identity", (try? BitbucketSession.identity(status: 200, data: Data("{\"uuid\":\"{1}\",\"display_name\":\"A\"}".utf8)))?.displayName == "A")
        var request = URLRequest(url: URL(string: "https://bitbucket.org/")!)
        BitbucketSession.applyHeaders(to: &request, cookie: "a=1", csrfToken: "T1", referer: "https://bitbucket.org/")
        check("headers", request.value(forHTTPHeaderField: "Cookie") == "a=1" && request.value(forHTTPHeaderField: "x-csrftoken") == "T1" && !request.httpShouldHandleCookies)

        print(failures == 0 ? "All passed" : "\(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }
}
