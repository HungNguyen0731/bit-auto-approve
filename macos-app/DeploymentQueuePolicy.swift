import Foundation

// Rules for the self-running deployment queue. No credentials and no network access here.
enum DeploymentQueuePolicy {
    /// Workspaces of the repositories GitPulse already works with, so the queue never reaches into another one by itself.
    static func workspaces(of repositories: [String]) -> [String] {
        var seen = Set<String>()
        return repositories.compactMap { name in
            let parts = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                .split(separator: "/", omittingEmptySubsequences: false)
            guard parts.count == 2, !parts[1].isEmpty,
                  parts[0].range(of: #"^[a-z0-9_-]+$"#, options: .regularExpression) != nil,
                  seen.insert(String(parts[0])).inserted else { return nil }
            return String(parts[0])
        }
    }

    /// Bitbucket reads share one hourly budget with PR monitoring; the queue keeps to about 360 an hour.
    static func delay(afterReads reads: Int) -> TimeInterval { min(900, max(30, Double(reads) * 10)) }
}
