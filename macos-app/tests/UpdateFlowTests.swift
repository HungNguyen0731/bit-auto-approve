import Foundation

@main enum UpdateFlowTests {
    static func main() {
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print(ok ? "ok   \(name)" : "FAIL \(name)")
            if !ok { failures += 1 }
        }
        let failed = UpdatePhase.failed(.verify, reason: "x", offline: false)

        check("a failure marks its own stage, not the later ones",
              UpdateStage.allCases.map(failed.status) == [.done, .done, .failed, .pending, .pending])
        check("nothing is done before the first check", UpdateStage.allCases.allSatisfy { UpdatePhase.idle.status(of: $0) == .pending })
        check("ready is not reported as installed", UpdatePhase.ready.status(of: .install) == .pending && UpdatePhase.ready.status(of: .verify) == .done)
        check("pause is offered only when the server can resume",
              UpdatePhase.downloading.actions(canPause: true) == [.pause, .cancel] && UpdatePhase.downloading.actions(canPause: false) == [.cancel])
        check("installing cannot be interrupted", UpdatePhase.installing.actions(canPause: true).isEmpty && UpdatePhase.restarting.actions(canPause: true).isEmpty)
        check("a failure can be retried", failed.actions(canPause: false).contains(.retry) && !failed.isWorking)
        check("a background check leaves a download alone", UpdatePhase.paused.isWorking && UpdatePhase.ready.isWorking && !UpdatePhase.available.isWorking)

        var unknown = TransferMeter(total: nil)
        unknown.record(500, at: 0); unknown.record(1500, at: 1)
        check("unknown size has no percentage or time left", unknown.fraction == nil && unknown.percentText == nil && unknown.secondsLeft == nil && unknown.speed == 1000)

        var meter = TransferMeter(total: 36_500_000)
        check("no speed before there is evidence", meter.speed == nil && meter.fraction == 0)
        meter.record(16_400_000, at: 10); meter.record(24_800_000, at: 12)
        check("figures", meter.percentText == "67%" && meter.amountText == "24.8 MB / 36.5 MB" && meter.speedText == "4.2 MB/s" && meter.timeLeftText == "Còn khoảng 3 giây")
        meter.pause()
        check("a pause forgets the old speed", meter.speed == nil && meter.received == 24_800_000)
        meter.record(24_800_000, at: 100); meter.record(36_500_000, at: 101)
        check("done is 100% with nothing left", meter.fraction == 1 && meter.secondsLeft == nil && meter.percentText == "100%")
        var slow = TransferMeter(total: 1_000_000)
        for second in 0...20 { slow.record(Int64(second < 10 ? second * 50_000 : 450_000 + (second - 9) * 1_000), at: Double(second)) }
        check("speed follows the last seconds", (slow.speed ?? 0) < 2_000)

        let notes = ReleaseNotes(markdown: "Intro\n\n## Tính năng mới\n- Một **đậm**\n  nối tiếp\n* Hai\n\n### Bug fixes:\n1. Ba\n\n## Verification\nĐoạn văn\n\n## Trống\n")
        check("notes keep their groups and order", notes.sections.map(\.title) == ["", "Tính năng mới", "Bug fixes", "Verification"])
        check("notes know the groups", notes.sections.map(\.category) == [nil, .features, .fixes, nil])
        check("a bullet keeps its second line", notes.sections[1].items == ["Một **đậm** nối tiếp", "Hai"])
        check("no notes is empty", ReleaseNotes(markdown: "\n \n").isEmpty)
        check("security heading in Vietnamese", ReleaseNotes.Category(heading: "Bảo mật") == .security && ReleaseNotes.Category(heading: "Sửa lỗi") == .fixes)

        check("welcome shows once", UpdateWelcome.shouldShow(installed: "1.0.1", running: "1.0.1", lastShown: "1.0.0")
              && !UpdateWelcome.shouldShow(installed: "1.0.1", running: "1.0.1", lastShown: "1.0.1"))
        check("no welcome when another version is running", !UpdateWelcome.shouldShow(installed: "1.0.2", running: "1.0.1", lastShown: nil))
        exit(failures == 0 ? 0 : 1)
    }
}
