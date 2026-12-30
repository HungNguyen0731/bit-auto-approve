import Foundation

/// Finds new commits by reading Git's own record of HEAD, whichever tool made them.
/// Only reads files; it never runs Git and never writes to a repository.
enum CommitWatch {
    struct Event: Equatable {
        let branch: String
        let commit: String
        let subject: String
        let date: Date
        let amended: Bool
    }

    /// Commits recorded after `cursor`, oldest first, and the cursor to keep for next time.
    /// Without a cursor the repository is new to us: everything in it is old news.
    static func events(log: String, branch: String?, after cursor: String?) -> (events: [Event], cursor: String) {
        // The last piece is empty, or a line Git is still writing.
        let lines = log.split(separator: "\n", omittingEmptySubsequences: false).dropLast().compactMap(Line.init)
        let newest = lines.last?.id ?? cursor ?? ""
        guard let cursor else { return ([], newest) }
        let seenAt = cursor.split(separator: " ").last.flatMap { TimeInterval($0) } ?? 0
        let known = lines.contains { $0.id == cursor }
        var branch = branch
        var found: [Event] = []
        // Backwards from the branch that is checked out now, so a commit belongs to the branch it was made on.
        for line in lines.reversed() {
            if known ? line.id == cursor : line.time <= seenAt { break }
            if let from = line.leaving { branch = from.count == 40 && from.allSatisfy(\.isHexDigit) ? nil : from }
            guard let branch, let subject = line.subject else { continue }
            found.append(Event(branch: branch, commit: line.commit, subject: subject,
                               date: Date(timeIntervalSince1970: line.time), amended: line.action == "commit (amend)"))
        }
        return (found.reversed(), newest)
    }

    private struct Line {
        let id: String, commit: String, time: TimeInterval, action: String, text: String

        /// "old new Name <mail> 1700000000 +0700<TAB>commit: subject"
        init?(_ raw: Substring) {
            let halves = raw.split(separator: "\t", maxSplits: 1)
            guard halves.count == 2 else { return nil }
            let fields = halves[0].split(separator: " ")
            guard fields.count >= 4, fields[1].count == 40 || fields[1].count == 64, let time = TimeInterval(fields[fields.count - 2]) else { return nil }
            let words = halves[1].split(separator: ":", maxSplits: 1)
            commit = String(fields[1])
            self.time = time
            // Switching branches keeps the commit, so commit and second alone can name two lines.
            id = "\(fields[0]) \(commit) \(halves[1]) \(fields[fields.count - 2])"
            action = words.first.map(String.init) ?? ""
            text = words.count > 1 ? words[1].trimmingCharacters(in: .whitespaces) : ""
        }

        var subject: String? { action == "commit" || action.hasPrefix("commit (") || action == "cherry-pick" ? text : nil }
        var leaving: String? {
            guard action == "checkout", text.hasPrefix("moving from "), let to = text.range(of: " to ", options: .backwards) else { return nil }
            return String(text[text.index(text.startIndex, offsetBy: 12)..<to.lowerBound])
        }
    }

    // MARK: Files

    /// `.git` itself, or the folder a worktree's `.git` file points to.
    static func directory(of repository: String) -> URL? {
        let git = URL(fileURLWithPath: repository).appendingPathComponent(".git")
        var folder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: git.path, isDirectory: &folder) else { return nil }
        if folder.boolValue { return git }
        guard let text = read(git), text.hasPrefix("gitdir: ") else { return nil }
        return URL(fileURLWithPath: String(text.dropFirst(8)), relativeTo: URL(fileURLWithPath: repository, isDirectory: true)).standardizedFileURL
    }

    /// The other folders this repository is checked out in.
    static func worktrees(of repository: String) -> [String] {
        let list = URL(fileURLWithPath: repository).appendingPathComponent(".git/worktrees")
        return ((try? FileManager.default.contentsOfDirectory(atPath: list.path)) ?? []).sorted().compactMap { name in
            read(list.appendingPathComponent(name + "/gitdir")).flatMap { $0.hasSuffix("/.git") ? String($0.dropLast(5)) : nil }
        }
    }

    static func currentBranch(in directory: URL) -> String? {
        read(directory.appendingPathComponent("HEAD")).flatMap { $0.hasPrefix("ref: refs/heads/") ? String($0.dropFirst(16)) : nil }
    }

    static func logFile(in directory: URL) -> URL { directory.appendingPathComponent("logs/HEAD") }

    /// The end of the log is enough: it holds hundreds of entries.
    static func recentLog(in directory: URL) -> String {
        guard let handle = try? FileHandle(forReadingFrom: logFile(in: directory)) else { return "" }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size > 131_072 ? size - 131_072 : 0)
        return String(decoding: (try? handle.readToEnd()) ?? Data(), as: UTF8.self)
    }

    /// The commit origin had when this Mac last talked to it.
    static func remoteTip(of branch: String, in directory: URL) -> String? {
        let shared = read(directory.appendingPathComponent("commondir"))
            .map { URL(fileURLWithPath: $0, relativeTo: directory.appendingPathComponent("", isDirectory: true)).standardizedFileURL } ?? directory
        let ref = "refs/remotes/origin/" + branch
        if let loose = read(shared.appendingPathComponent(ref)) { return loose }
        return read(shared.appendingPathComponent("packed-refs"))?.split(separator: "\n")
            .first { $0.hasSuffix(" " + ref) }.map { String($0.prefix { $0 != " " }) }
    }

    private static func read(_ file: URL) -> String? {
        (try? String(contentsOf: file, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// One branch that got commits. A branch has one record however many commits it gets.
struct BranchRecord: Codable, Identifiable, Equatable {
    let repository: String
    let branch: String
    /// Folder the last commit was made in.
    var path: String
    var commit: String
    var subject: String
    var date: Date
    var commits = 1
    var ticked = PullRequestTargets.preselected
    var extra: [String] = []
    var open: [String: OpenPullRequest] = [:]
    /// Had a pull request that is merged or declined, with no commit since.
    var closed: Set<String> = []
    var pushed = false
    /// Words the person typed instead of the commit's own.
    var title = ""
    var details = ""

    var id: String { repository.lowercased() + "|" + branch }
    var needsPullRequest: Bool { open.isEmpty }
    /// Every chosen pull request exists and has the newest commit. Kept, but not shown until the next commit.
    var settled: Bool { !open.isEmpty && pending.isEmpty && pushed }
    /// Ticked branches still without a pull request.
    var pending: [String] {
        PullRequestTargets.list(ticked: ticked, typed: extra.joined(separator: " "), source: branch).filter { open[$0] == nil }
    }
    /// Every branch shown on the row.
    var targets: [String] {
        var seen: Set<String> = [branch]
        return (PullRequestTargets.standard + extra + open.keys.sorted()).filter { seen.insert($0).inserted }
    }

    init(repository: String, path: String, event: CommitWatch.Event) {
        self.repository = repository
        self.path = path
        branch = event.branch
        commit = event.commit
        subject = event.subject
        date = event.date
    }

    mutating func add(_ event: CommitWatch.Event, path: String) {
        self.path = path
        commit = event.commit
        subject = event.subject
        date = event.date
        pushed = false
        if !event.amended { commits += 1 }
        // What was merged before does not have this commit, so it needs a new pull request.
        ticked.formUnion(closed.intersection(PullRequestTargets.standard))
        closed = []
    }

    /// Takes over what Bitbucket has open now. False when every pull request is finished and nothing is left to create.
    mutating func update(open now: [String: OpenPullRequest]) -> Bool {
        closed.formUnion(open.keys.filter { now[$0] == nil })
        closed.subtract(now.keys)
        open = now
        ticked.subtract(now.keys)
        extra.removeAll { now[$0] != nil || closed.contains($0) }
        return !(open.isEmpty && !closed.isEmpty && pending.isEmpty)
    }
}
