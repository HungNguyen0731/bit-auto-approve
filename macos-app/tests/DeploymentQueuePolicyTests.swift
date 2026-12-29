import Foundation

@main enum DeploymentQueuePolicyTests {
    static func main() {
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print((ok ? "ok   " : "FAIL ") + name)
            if !ok { failures += 1 }
        }
        check("one entry per workspace", DeploymentQueuePolicy.workspaces(of: ["demo/a", " Demo/b ", "other/c"]) == ["demo", "other"])
        check("patterns and junk are ignored", DeploymentQueuePolicy.workspaces(of: ["*", "", "*/x", "a/b/c", "demo/", "../x", "de mo/x"]).isEmpty)
        check("never faster than 30 seconds", DeploymentQueuePolicy.delay(afterReads: 0) == 30 && DeploymentQueuePolicy.delay(afterReads: 3) == 30)
        check("slows down with more reads", DeploymentQueuePolicy.delay(afterReads: 12) == 120)
        check("at most fifteen minutes", DeploymentQueuePolicy.delay(afterReads: 500) == 900)
        exit(failures == 0 ? 0 : 1)
    }
}
