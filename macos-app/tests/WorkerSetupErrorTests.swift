import Foundation

@main
struct WorkerSetupErrorTests {
    static func expect(_ ok: Bool, _ name: String) {
        guard ok else { print("FAIL \(name)"); exit(1) }
        print("ok \(name)")
    }

    static func main() {
        func message(_ step: WorkerSetupError.Step, _ output: String) -> String {
            WorkerSetupError.message(step: step, status: 1, output: output)
        }
        expect(message(.install, "xcode-select: note: No developer tools were found, requesting install.").contains("xcode-select --install"),
               "missing tools say how to install them")
        expect(message(.install, "xcrun: error: invalid active developer path").contains("xcode-select --install"), "broken tools too")
        expect(message(.install, "Worker bundle changed during setup. Try again").contains("Đợi vài phút"), "server deploying")
        expect(message(.install, "curl: (6) Could not resolve host: nodejs.org").contains("nodejs.org"), "network keeps the host")
        expect(message(.install, "Node runtime checksum verification failed.\n").hasSuffix("Node runtime checksum verification failed."), "plain reason is shown")

        let node = """
        file:///x/worker-bundle.mjs:120
              reject(Object.assign(new Error("error: nope")));
                     ^

        Error: Keychain set failed: -25308
            at ChildProcess.<anonymous> (file:///x/worker-bundle.mjs:120:11)

        Node.js v24.14.0
        """
        expect(WorkerSetupError.detail(node) == "Error: Keychain set failed: -25308", "node error line, not source or version")
        expect(message(.pair, node).contains("Keychain đăng nhập"), "keychain advice")

        let secret = "TypeError: Invalid URL 'bitbucket-pr-worker://pair?controlPlane=https://a.test&code=SECRET123'"
        expect(!message(.pair, secret).contains("SECRET123"), "pairing link code is hidden")
        expect(!message(.pair, "Error: bad code=SECRET123").contains("SECRET123"), "bare code is hidden")
        expect(message(.launch, "").contains("không cho biết lý do"), "empty output")
        expect(WorkerSetupError.detail(String(repeating: "a", count: 999)).count == 241, "long lines are cut")
    }
}
