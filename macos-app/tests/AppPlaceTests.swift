import Foundation

@main enum AppPlaceTests {
    static func main() throws {
        var failures = 0
        func check(_ name: String, _ ok: Bool) { print((ok ? "ok   " : "FAIL ") + name); if !ok { failures += 1 } }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("app-place-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let mine = AppPlace.installed(home: root), old = URL(fileURLWithPath: "/Applications/GitPulse.app")
        check("own Applications folder", mine.path == root.path + "/Applications/GitPulse.app")
        func put(_ version: String, id: String = "com.hungnv.bitbucket-pr-approver.mac") throws {
            try FileManager.default.createDirectory(at: mine.appendingPathComponent("Contents"), withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": id, "CFBundleShortVersionString": version], format: .xml, options: 0)
                .write(to: mine.appendingPathComponent("Contents/Info.plist"))
        }
        func next(_ running: URL, _ version: String) -> URL? { AppPlace.successor(of: running, version: version, installed: mine) }
        check("no other copy, nothing to do", next(old, "0.3.45") == nil)
        try put("0.3.100")
        check("old copy gives way to the newer one", next(old, "0.3.45") == mine)
        check("same version stays", next(old, "0.3.100") == nil)
        check("newer copy stays", next(old, "0.4.0") == nil)
        check("the new copy never hands over", next(mine, "0.3.45") == nil)
        check("a build opened from elsewhere stays", next(URL(fileURLWithPath: "/tmp/dist/GitPulse.app"), "0.3.45") == nil)
        try put("0.3.100", id: "com.example.other")
        check("another app is not opened", next(old, "0.3.45") == nil)
        exit(failures == 0 ? 0 : 1)
    }
}
