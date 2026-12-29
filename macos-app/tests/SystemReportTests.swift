import Foundation

@main enum SystemReportTests {
    static func main() {
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print((ok ? "ok   " : "FAIL ") + name)
            if !ok { failures += 1 }
        }
        let healthy = SystemReport(vpn: .up, worker: .up, server: .up, loading: false)
        check("healthy when everything is known and up", healthy.mood == .operational)
        check("unknown before the first answer", SystemReport().mood == .unknown)

        // No combination may claim health while something is unknown, down or waiting.
        let links: [SystemReport.Link] = [.up, .checking, .degraded, .down]
        var falseHealth = 0, contradictions = 0
        for vpn in links { for worker in links { for server in links {
            for running in [0, 2] { for problems in [0, 1] { for flags in 0..<8 {
                let report = SystemReport(vpn: vpn, worker: worker, server: server, running: running, problems: problems,
                                          lastRunFailed: flags & 1 > 0, loading: flags & 2 > 0, stale: flags & 4 > 0)
                let fine = report == healthy
                if (report.mood == .operational) != fine || report.title.contains("ổn định") != fine { falseHealth += 1 }
                if report.mood == .running, !report.title.hasPrefix("Đang chạy") { contradictions += 1 }
                if report.mood == .running, report.detail.contains("Không có tác vụ") { contradictions += 1 }
            } } }
        } } }
        check("never healthy without proof", falseHealth == 0)
        check("words and drawing agree", contradictions == 0)

        var down = healthy
        down.server = .down; down.running = 3
        check("a lost server hides old running work", down.mood == .offline && !down.detail.contains("đang chạy"))
        var work = healthy
        work.running = 1; work.pendingPRs = 4
        check("running work is counted", work.title == "Đang chạy 1 tác vụ" && work.detail.contains("4 PR"))
        exit(failures == 0 ? 0 : 1)
    }
}
