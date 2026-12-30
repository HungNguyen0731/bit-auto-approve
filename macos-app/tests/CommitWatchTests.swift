import Foundation

@main enum CommitWatchTests {
    static func main() throws {
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print((ok ? "ok   " : "FAIL ") + name)
            if !ok { failures += 1 }
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("commit-watch-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let repo = root.appendingPathComponent("app").path
        @discardableResult func git(_ arguments: String..., at path: String? = nil) throws -> String {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            process.arguments = ["-C", path ?? repo, "-c", "user.name=T T", "-c", "user.email=t@example.test", "-c", "commit.gpgsign=false"] + arguments
            // Everything in one second, as a script would do it.
            process.environment = ProcessInfo.processInfo.environment.merging(["GIT_COMMITTER_DATE": "1700000000 +0700"]) { $1 }
            process.standardOutput = pipe; process.standardError = FileHandle.nullDevice
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        try git("init", "-q", "-b", "prod", repo, at: root.path)
        var cursor: String?
        func scan(_ path: String? = nil) -> [CommitWatch.Event] {
            let folder = CommitWatch.directory(of: path ?? repo)!
            let result = CommitWatch.events(log: CommitWatch.recentLog(in: folder), branch: CommitWatch.currentBranch(in: folder), after: cursor)
            cursor = result.cursor
            return result.events
        }
        check("empty repository", scan().isEmpty && cursor == "")
        try git("commit", "-q", "--allow-empty", "-m", "init")
        check("first commit is found", scan().map(\.branch) == ["prod"])
        try git("checkout", "-q", "-b", "feature/a")
        try git("commit", "-q", "--allow-empty", "-m", "DP2-1 feat: một: hai")
        try git("commit", "-q", "--allow-empty", "-m", "second")
        try git("checkout", "-q", "-b", "feature/b", "prod")
        try git("commit", "-q", "--allow-empty", "-m", "third")
        try git("commit", "-q", "--allow-empty", "--amend", "-m", "third again")
        try git("checkout", "-q", "prod")
        let events = scan()
        check("each commit on the branch it was made on", events.map(\.branch) == ["feature/a", "feature/a", "feature/b", "feature/b"])
        check("subject keeps its colons", events.first?.subject == "DP2-1 feat: một: hai")
        check("amend is marked", events.map(\.amended) == [false, false, false, true])
        check("nothing twice", scan().isEmpty)
        try git("merge", "-q", "--ff-only", "feature/b"); try git("reset", "-q", "--hard", "HEAD~1")
        check("merge and reset are not commits", scan().isEmpty)
        try git("checkout", "-q", "--detach"); try git("commit", "-q", "--allow-empty", "-m", "loose"); try git("checkout", "-q", "feature/a")
        check("no branch, no event", scan().isEmpty)
        cursor = nil
        check("a repository added later starts quiet", scan().isEmpty && cursor != nil)
        cursor = "0000 1"
        check("a lost cursor falls back to time", scan().count == 5)

        try git("worktree", "add", "-q", "-b", "feature/w", root.appendingPathComponent("tree").path)
        let tree = root.appendingPathComponent("tree").path
        cursor = nil; _ = scan(tree)
        try git("commit", "-q", "--allow-empty", "-m", "in worktree", at: tree)
        check("worktree", scan(tree).map(\.branch) == ["feature/w"])

        check("worktree is listed", CommitWatch.worktrees(of: repo).map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path } == [URL(fileURLWithPath: tree).resolvingSymlinksInPath().path])

        try git("init", "-q", "--bare", root.appendingPathComponent("origin.git").path)
        try git("remote", "add", "origin", root.appendingPathComponent("origin.git").path)
        let folder = CommitWatch.directory(of: tree)!
        check("not pushed", CommitWatch.remoteTip(of: "feature/w", in: folder) == nil)
        try git("push", "-q", "origin", "feature/w")
        let tip = try git("rev-parse", "feature/w")
        check("pushed, seen from a worktree", CommitWatch.remoteTip(of: "feature/w", in: folder) == tip)
        try git("pack-refs", "--all")
        check("pushed, packed", CommitWatch.remoteTip(of: "feature/w", in: folder) == tip)

        func event(_ commit: String, amended: Bool = false) -> CommitWatch.Event {
            .init(branch: "feature/a", commit: commit, subject: commit, date: Date(), amended: amended)
        }
        let pr = OpenPullRequest(number: 1, url: "u")
        var record = BranchRecord(repository: "Team/App", path: "/a", event: event("1"))
        record.add(event("2"), path: "/b"); record.add(event("3", amended: true), path: "/b")
        check("one record, two commits", record.commits == 2 && record.subject == "3" && record.path == "/b" && record.id == "team/app|feature/a")
        check("three waiting", record.pending == ["dev", "qc", "uat"] && record.needsPullRequest)
        check("open ones stop waiting", record.update(open: ["dev": pr, "qc": pr]) && record.pending == ["uat"] && !record.needsPullRequest)
        check("merged is not asked again", record.update(open: ["qc": pr]) && record.pending == ["uat"])
        record.add(event("4"), path: "/b")
        check("a new commit needs the merged branch again", record.pending == ["dev", "uat"])
        var done = record
        done.ticked = []; done.open = ["dev": pr]; done.pushed = true
        check("all made and pushed: settled", done.settled)
        done.ticked = ["prod"]
        check("a refused one keeps it", !done.settled)
        done.ticked = []; done.add(event("later"), path: "p")
        check("a new commit brings it back", !done.settled && done.open["dev"] == pr)
        check("merged, but others still wait", record.update(open: [:]) && record.pending == ["dev", "uat"])
        record.ticked = []
        check("all merged: record is finished", !record.update(open: [:]))
        var fresh = BranchRecord(repository: "t/a", path: "/a", event: event("1"))
        check("nothing open yet keeps the record", fresh.update(open: [:]))
        let copy = try JSONDecoder().decode(BranchRecord.self, from: JSONEncoder().encode(record))
        check("survives a restart", copy == record)
        exit(failures == 0 ? 0 : 1)
    }
}
