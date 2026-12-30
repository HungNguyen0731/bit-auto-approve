import Foundation

/// Where GitPulse lives. The person's own Applications folder needs no administrator, on any Mac.
enum AppPlace {
    static func installed(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        home.appendingPathComponent("Applications/GitPulse.app", isDirectory: true)
    }

    /// Versions before 0.3.46 were installed for the whole Mac and may stay there, because removing them can need an
    /// administrator. Opened again, such a copy gives way to the newer one instead of offering the same update.
    static func successor(of running: URL, version: String, installed: URL, shared: String = "/Applications/") -> URL? {
        guard running.standardizedFileURL.path.hasPrefix(shared), running.standardizedFileURL.path != installed.standardizedFileURL.path,
              let info = NSDictionary(contentsOf: installed.appendingPathComponent("Contents/Info.plist")),
              info["CFBundleIdentifier"] as? String == "com.hungnv.bitbucket-pr-approver.mac",
              let newer = info["CFBundleShortVersionString"] as? String,
              newer.compare(version, options: .numeric) == .orderedDescending else { return nil }
        return installed
    }
}
