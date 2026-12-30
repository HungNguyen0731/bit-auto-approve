import Foundation

@main enum PullRequestTargetsTests {
    static func main() async {
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print((ok ? "ok   " : "FAIL ") + name)
            if !ok { failures += 1 }
        }
        typealias T = PullRequestTargets
        check("three by default, prod only when ticked", T.list(ticked: T.preselected, typed: "", source: "feature/x") == ["dev", "qc", "uat"]
              && T.list(ticked: ["prod", "dev"], typed: "", source: "feature/x") == ["dev", "prod"])
        check("typed branches, no repeats, never the source", T.list(ticked: ["dev"], typed: "main, dev  release/1", source: "main") == ["dev", "release/1"])
        for remote in ["git@bitbucket.org:team/app.git", "https://someone@bitbucket.org/team/app.git", "ssh://git@bitbucket.org/team/app"] {
            check("offers for " + remote, T.offers(source: "feature/x", remote: remote))
        }
        check("no offer on shared or detached", !["dev", "QC", "prod", "main", "Detached abc123", ""].contains { T.offers(source: $0, remote: "git@bitbucket.org:a/b.git") })
        check("no offer for another host", !T.offers(source: "feature/x", remote: "git@github.com:a/b.git") && !T.offers(source: "feature/x", remote: "https://evil.test/bitbucket.org/a"))

        var sent: [URLRequest] = []
        var reply: (Int, String, [String: String]) = (200, "{}", [:])
        let creator = PullRequestCreator(base: "https://api.test/2.0", repository: "team/app",
                                         authorize: { $0.setValue("yes", forHTTPHeaderField: "X-Auth") },
                                         send: { request in
            sent.append(request)
            return (Data(reply.1.utf8), HTTPURLResponse(url: request.url!, statusCode: reply.0, httpVersion: nil, headerFields: reply.2)!)
        })
        func failure(_ work: () async throws -> Void) async -> String {
            do { try await work(); return "" } catch { return error.localizedDescription }
        }

        reply.1 = """
        {"values":[
         {"id":7,"source":{"branch":{"name":"feature/a+b"},"repository":{"full_name":"team/app"}},"destination":{"branch":{"name":"dev"}}},
         {"id":8,"source":{"branch":{"name":"feature/a+b"},"repository":{"full_name":"fork/app"}},"destination":{"branch":{"name":"qc"}}},
         {"id":9,"source":{"branch":{"name":"other"},"repository":{"full_name":"team/app"}},"destination":{"branch":{"name":"uat"}}}]}
        """
        let open = try? await creator.open(from: "feature/a+b")
        check("open ones: same branch and repository only", open == ["dev": OpenPullRequest(number: 7, url: "https://bitbucket.org/team/app/pull-requests/7")])
        check("plus sign is escaped, request is signed", sent[0].url!.absoluteString.contains("a%2Bb") && sent[0].value(forHTTPHeaderField: "X-Auth") == "yes")
        reply = (200, "<html>sign in</html>", [:])
        check("unreadable list is an error, not 'none open'", await failure { _ = try await creator.open(from: "x") }.contains("Không đọc được"))

        reply = (201, #"{"id":12}"#, [:])
        let created = try? await creator.create(from: "feature/x", to: "prod", title: "T", description: "D", reviewers: ["{b}", "{a}"])
        let body = (try? JSONSerialization.jsonObject(with: sent.last!.httpBody!)) as? NSDictionary
        check("created", created?.pullRequest.number == 12 && sent.last!.httpMethod == "POST")
        check("body", body == ["title": "T", "description": "D", "close_source_branch": false, "source": ["branch": ["name": "feature/x"]],
                               "destination": ["branch": ["name": "prod"]], "reviewers": [["uuid": "{a}"], ["uuid": "{b}"]]] as NSDictionary)
        reply = (201, "", ["Location": "https://bitbucket.org/!api/2.0/repositories/team/app/pullrequests/13"])
        check("number from Location", (try? await creator.create(from: "a", to: "dev", title: "T", description: "", reviewers: []))?.pullRequest.number == 13)
        reply = (400, #"{"error":{"message":"destination: branch not found"}}"#, [:])
        check("refusal says why", await failure { _ = try await creator.create(from: "a", to: "prod", title: "T", description: "", reviewers: []) }
              == "Bitbucket báo HTTP 400: destination: branch not found")
        exit(failures == 0 ? 0 : 1)
    }
}
