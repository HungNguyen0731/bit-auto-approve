import Foundation

/// Turns what a failed setup command wrote to stderr into something the user can act on.
enum WorkerSetupError {
    enum Step: String {
        case install = "Cài Worker"
        case pair = "Ghép đôi Worker"
        case launch = "Bật Worker chạy nền"
    }

    static func message(step: Step, status: Int32, output: String) -> String {
        let title = "\(step.rawValue) thất bại (mã \(status))."
        let text = output.lowercased()
        func has(_ parts: String...) -> Bool { parts.contains(where: text.contains) }

        if has("command line tools are required", "xcode-select", "xcrun: error", "xcodebuild") {
            return "\(title) Mac chưa có Apple Command Line Tools hoặc bản đang có bị hỏng. Mở Terminal, chạy: xcode-select --install, cài xong rồi thử lại."
        }
        if has("as root or with sudo") {
            return "\(title) GitPulse đang chạy bằng quyền root. Hãy mở app bằng tài khoản Mac bình thường."
        }
        if has("bundle changed during setup") {
            return "\(title) Server đang cập nhật. Đợi vài phút rồi thử lại."
        }
        if has("keychain set failed", "keychain get failed", "keychain delete failed") {
            return "\(title) Không truy cập được Keychain. Mở khóa Keychain đăng nhập rồi thử lại. Chi tiết: \(detail(output))"
        }
        if has("curl: (", "fetch failed", "enotfound", "econnrefused", "etimedout", "econnreset") {
            return "\(title) Không tải được dữ liệu. Kiểm tra mạng và VPN rồi thử lại. Chi tiết: \(detail(output))"
        }
        let reason = detail(output)
        return reason.isEmpty ? "\(title) Lệnh không cho biết lý do." : "\(title) Chi tiết: \(reason)"
    }

    /// The line that states the error. Node prints source and a stack around it, so the last line is only a fallback.
    static func detail(_ output: String) -> String {
        let lines = output.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        func first(_ pattern: String) -> String? {
            lines.first { $0.range(of: pattern, options: .regularExpression) != nil }
        }
        let line = first(#"^(Uncaught )?\w*Error( \[\w+\])?: "#) ?? first(#"(^|\s)error: "#) ?? lines.last ?? ""
        // A pairing link carries a one-time code; never show a link's query.
        let safe = line
            .replacingOccurrences(of: #"\?[^\s'"]+"#, with: "?…", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\bcode=[^\s&'"]+"#, with: "code=…", options: .regularExpression)
        return safe.count > 240 ? safe.prefix(240) + "…" : safe
    }
}
