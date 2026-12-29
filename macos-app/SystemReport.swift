import Foundation

/// What the whole system is doing, as the overview tells it.
enum SystemMood: Equatable {
    case operational, running, attention, failed, offline, unknown
}

/// One sentence about the system, made only from what is known. Anything that has not been
/// read, or could not be read, is never reported as healthy.
struct SystemReport: Equatable {
    enum Link: Equatable { case up, checking, degraded, down }

    var vpn = Link.checking
    var worker = Link.checking
    var server = Link.checking
    var running = 0
    var pendingPRs = 0
    /// Things a person has to act on, connection problems included.
    var problems = 0
    var lastRunFailed = false
    /// The first answer has not arrived yet.
    var loading = true
    /// Something was read, but part of it failed or is old.
    var stale = false

    var mood: SystemMood {
        if server == .down { return .offline }
        if loading || server == .checking { return .unknown }
        if vpn == .down || worker == .down { return .offline }
        if running > 0 { return .running }
        if lastRunFailed { return .failed }
        if problems > 0 || stale || vpn != .up || worker != .up || server != .up { return .attention }
        return .operational
    }

    var title: String {
        if server == .down { return "Mất kết nối tới server" }
        if loading || server == .checking { return "Đang kiểm tra hệ thống" }
        if vpn == .down { return "VPN đang ngắt" }
        if worker == .down { return "Worker không phản hồi" }
        if running > 0 { return running == 1 ? "Đang chạy 1 tác vụ" : "Đang chạy \(running) tác vụ" }
        if lastRunFailed { return "Lượt chạy gần nhất thất bại" }
        if problems > 0 { return "Có \(problems) việc cần xử lý" }
        if stale { return "Dữ liệu chưa đầy đủ" }
        if vpn == .checking || worker == .checking { return "Đang kiểm tra kết nối" }
        if vpn == .degraded { return "VPN đang kết nối lại" }
        if worker == .degraded { return "Worker cần được chú ý" }
        if server == .degraded { return "Server đang phản hồi chập chờn" }
        return "Hệ thống đang hoạt động ổn định"
    }

    var detail: String {
        if server == .down { return "Số liệu bên dưới là lần đọc gần nhất." }
        if loading || server == .checking { return "Đang đọc trạng thái và lịch sử chạy." }
        let work = running == 0 ? "Không có tác vụ đang chạy" : "\(running) tác vụ đang chạy"
        if vpn == .down { return "Job tạm chờ cho tới khi VPN trở lại. \(work)." }
        if worker == .down { return "Job tự động duyệt chỉ chạy khi Worker hoạt động." }
        if stale { return "\(work) · Lịch sử có thể chưa mới nhất" }
        return "\(work) · " + (pendingPRs == 0 ? "Không có PR cần xử lý" : "\(pendingPRs) PR chưa xong")
    }
}
