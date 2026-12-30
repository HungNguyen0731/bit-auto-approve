import AppKit
import Foundation

/// Where a local repository lives on Bitbucket.
enum BitbucketRemote {
    static func url(at path: String) -> String {
        ((try? GitProcessService.run(path, ["remote", "get-url", "origin"])) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// "workspace/slug", or nil when the address has another shape.
    static func repository(in url: String) -> String? {
        var text = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasSuffix(".git") { text.removeLast(4) }
        if let scheme = text.range(of: "://") {
            text = String(text[scheme.upperBound...])
            guard let slash = text.firstIndex(of: "/") else { return nil }
            text = String(text[text.index(after: slash)...])
        } else if let colon = text.firstIndex(of: ":") { text = String(text[text.index(after: colon)...]) }
        let parts = text.split(separator: "/")
        return parts.count >= 2 ? parts.suffix(2).joined(separator: "/") : nil
    }

    static func repository(at path: String) async -> String? {
        await Task.detached { repository(in: url(at: path)) }.value
    }

    /// Pushes the branch. A refused push is fine only when origin already has its newest commit.
    static func publish(_ branch: String, at path: String) async throws {
        try await Task.detached {
            do { _ = try GitProcessService.run(path, ["push", "-u", "origin", branch]) }
            catch {
                if (try? GitProcessService.run(path, ["merge-base", "--is-ancestor", "refs/heads/" + branch, "refs/remotes/origin/" + branch])) != nil { return }
                throw GitCommandError(message: "Push nhánh '\(branch)' thất bại: " + error.localizedDescription.split(whereSeparator: \.isNewline).joined(separator: " "))
            }
        }.value
    }
}

/// The one way the app creates pull requests, used by the Git page and by the list of committed branches.
extension AppModel {
    struct PullRequestResult {
        var open: [String: OpenPullRequest] = [:]
        var created: [String] = []
        var failures: [String: String] = [:]
    }

    func pullRequestCreator(repository: String, config: PipelineConfig) -> PullRequestCreator {
        let session = URLSession(configuration: .ephemeral, delegate: SameOriginRedirects(), delegateQueue: nil)
        return PullRequestCreator(base: bitbucketAPIBase(config), repository: repository,
                                  authorize: { self.authorize(&$0, config: config, repository: repository) },
                                  send: { try await session.data(for: $0) })
    }

    private func authorize(_ request: inout URLRequest, config: PipelineConfig, repository: String) {
        applyAuth(to: &request, config: config, repo: repository)
        if usesBitbucketSession(config) {
            request.setValue("https://bitbucket.org/\(repository)/pull-requests/new", forHTTPHeaderField: "referer")
        }
    }

    /// Bitbucket's suggestions, or the repository's default reviewers.
    func suggestedReviewers(repository: String) async -> [BitbucketReviewer] {
        for address in ["https://bitbucket.org/!api/internal/repositories/\(repository)/recommended-reviewers",
                        "https://bitbucket.org/!api/2.0/repositories/\(repository)/default-reviewers"] {
            guard let url = URL(string: address) else { continue }
            var request = URLRequest(url: url, timeoutInterval: 15)
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            authorize(&request, config: pipelineConfig, repository: repository)
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) == true,
                  let json = try? JSONSerialization.jsonObject(with: data) else { continue }
            let found = BitbucketReviewer.parseArray(json as? [[String: Any]] ?? (json as? [String: Any])?["values"] as? [[String: Any]] ?? [])
            if !found.isEmpty { return found }
        }
        return []
    }

    /// Pushes the branch, then creates one pull request per target. A target that already has one is left as it is,
    /// and one refusal does not stop the rest. Without a reviewer choice, Bitbucket's suggested reviewers are used.
    func createPullRequests(path: String, branch: String, targets: [String], title: String, description: String,
                            reviewers chosen: Set<String>? = nil, progress: (String) -> Void) async throws -> PullRequestResult {
        let config = pipelineConfig
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        progress("Đang xác định tài khoản…")
        let identity: String
        do { identity = try await resolvePRIdentity(config: config) }
        catch { throw PRReadError(message: "Không xác định được tài khoản Bitbucket. " + error.localizedDescription) }
        guard config == pipelineConfig else { throw PRReadError(message: "Tài khoản vừa đổi. Hãy tạo PR lại.") }
        guard let repository = await BitbucketRemote.repository(at: path) else {
            throw PRReadError(message: "Không tìm thấy remote 'origin' trỏ tới một repository Bitbucket.")
        }
        progress("Đang push nhánh…")
        try await BitbucketRemote.publish(branch, at: path)
        progress("Đang kiểm tra PR…")
        let creator = pullRequestCreator(repository: repository, config: config)
        var result = PullRequestResult(open: try await creator.open(from: branch))
        let reviewers: Set<String>
        if let chosen { reviewers = chosen } else { reviewers = Set(await suggestedReviewers(repository: repository).map(\.uuid)) }
        for target in targets where result.open[target] == nil {
            progress("Đang tạo vào \(target)…")
            do {
                let made = try await creator.create(from: branch, to: target, title: title.isEmpty ? branch : title,
                                                    description: description.trimmingCharacters(in: .whitespacesAndNewlines), reviewers: reviewers)
                recordAppCreatedPR(repository: repository, config: config, identity: identity,
                                   status: made.status, data: made.data, location: made.location)
                result.open[target] = made.pullRequest
                result.created.append(target)
                logConsole("🎉 Đã tạo Pull Request #\(made.pullRequest.number) vào '\(target)' (\(reviewers.count) reviewer): \(made.pullRequest.url)")
            } catch {
                result.failures[target] = error.localizedDescription
                logConsole("❌ Không tạo được PR vào '\(target)': \(error.localizedDescription)")
            }
        }
        if !result.created.isEmpty {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(result.created.compactMap { result.open[$0]?.url }.joined(separator: "\n"), forType: .string)
        }
        return result
    }
}
