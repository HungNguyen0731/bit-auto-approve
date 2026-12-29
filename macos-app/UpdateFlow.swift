import Foundation

/// The steps an update really goes through, in order.
enum UpdateStage: Int, CaseIterable, Sendable {
    case check, download, verify, install, relaunch

    var title: String { ["Kiểm tra", "Tải về", "Xác minh", "Cài đặt", "Khởi động lại"][rawValue] }
    var symbol: String { ["magnifyingglass", "arrow.down", "checkmark.shield", "shippingbox", "arrow.clockwise"][rawValue] }
}

enum StageStatus: Equatable, Sendable { case pending, active, done, failed }

enum UpdateAction: Hashable, Sendable {
    case check, updateNow, downloadInBackground, pause, resume, cancel, retry, restart, later
}

/// Everything the update can be doing. One value, so the sidebar, Settings and the sheet can never disagree.
enum UpdatePhase: Equatable, Sendable {
    case idle, checking, upToDate, available
    case downloading, paused, verifying
    case ready, installing, restarting
    /// `offline` separates "no network" from a file or server problem.
    case failed(UpdateStage, reason: String, offline: Bool)

    /// The stage this phase is in, or nil before anything started.
    var stage: UpdateStage? {
        switch self {
        case .idle, .upToDate: nil
        case .checking: .check
        case .available, .downloading, .paused: .download
        case .verifying: .verify
        case .ready, .installing: .install
        case .restarting: .relaunch
        case .failed(let stage, _, _): stage
        }
    }

    /// Work that a new check must not interrupt.
    var isWorking: Bool {
        switch self {
        case .checking, .downloading, .paused, .verifying, .ready, .installing, .restarting: true
        case .idle, .upToDate, .available, .failed: false
        }
    }

    /// Something is moving right now, so an ambient animation has a reason to run.
    var isActive: Bool {
        switch self {
        case .checking, .downloading, .verifying, .installing, .restarting: true
        default: false
        }
    }

    /// Quitting now would hand over to the installer or lose the bundle being placed.
    var isInstalling: Bool { self == .installing || self == .restarting }

    func status(of stage: UpdateStage) -> StageStatus {
        if self == .upToDate { return stage == .check ? .done : .pending }
        guard let current = self.stage else { return .pending }
        if stage.rawValue < current.rawValue { return .done }
        if stage.rawValue > current.rawValue { return .pending }
        switch self {
        case .failed: return .failed
        case .available, .ready: return .pending
        default: return .active
        }
    }

    /// Only actions that work in this phase. `canPause` is what the server's reply allows.
    func actions(canPause: Bool) -> [UpdateAction] {
        switch self {
        case .idle, .upToDate: [.check]
        case .checking, .verifying, .installing, .restarting: []
        case .available: [.updateNow, .downloadInBackground, .later]
        case .downloading: canPause ? [.pause, .cancel] : [.cancel]
        case .paused: [.resume, .cancel]
        case .ready: [.restart, .later]
        case .failed: [.retry, .later]
        }
    }
}

/// Speed and time left, from bytes that really arrived. No total means no percentage.
struct TransferMeter: Equatable, Sendable {
    private(set) var received: Int64 = 0
    private(set) var total: Int64?
    private var samples: [Sample] = []
    private struct Sample: Equatable, Sendable { let at: TimeInterval; let bytes: Int64 }
    private static let window: TimeInterval = 3

    init(total: Int64? = nil) { self.total = total.flatMap { $0 > 0 ? $0 : nil } }

    mutating func record(_ bytes: Int64, at time: TimeInterval) {
        received = max(0, bytes)
        samples.append(Sample(at: time, bytes: received))
        // One sample older than the window stays, so a slow link still has two points to compare.
        while samples.count > 2, time - samples[1].at >= Self.window { samples.removeFirst() }
    }

    /// Time spent paused must not count as a slow download.
    mutating func pause() { samples.removeAll() }

    var fraction: Double? {
        guard let total else { return nil }
        return min(1, Double(received) / Double(total))
    }

    /// Bytes per second, once there is enough to tell.
    var speed: Double? {
        guard let first = samples.first, let last = samples.last, last.at - first.at >= 0.4, last.bytes > first.bytes else { return nil }
        return Double(last.bytes - first.bytes) / (last.at - first.at)
    }

    var secondsLeft: Int? {
        guard let total, let speed, speed > 0, received < total else { return nil }
        return max(1, Int((Double(total - received) / speed).rounded(.up)))
    }

    var percentText: String? { fraction.map { "\(Int(($0 * 100).rounded(.down)))%" } }

    var amountText: String {
        guard let total else { return Self.size(received) }
        return "\(Self.size(received)) / \(Self.size(total))"
    }

    var speedText: String? { speed.map { "\(Self.size(Int64($0)))/s" } }

    var timeLeftText: String? {
        secondsLeft.map { seconds in
            if seconds < 60 { return "Còn khoảng \(seconds) giây" }
            let minutes = Int((Double(seconds) / 60).rounded())
            return minutes < 60 ? "Còn khoảng \(minutes) phút" : "Còn hơn 1 giờ"
        }
    }

    static func size(_ bytes: Int64) -> String {
        let value = Double(max(0, bytes))
        if value < 1_000 { return "\(Int(value)) B" }
        if value < 1_000_000 { return "\(Int((value / 1_000).rounded())) KB" }
        return String(format: "%.1f MB", locale: Locale(identifier: "en_US_POSIX"), value / 1_000_000)
    }
}

/// Release notes from the release provider, sorted into the groups people look for.
struct ReleaseNotes: Equatable, Sendable {
    enum Category: String, CaseIterable, Sendable {
        case features = "Tính năng mới", improvements = "Cải tiến", fixes = "Sửa lỗi"
        case performance = "Hiệu năng", security = "Bảo mật"

        var symbol: String {
            switch self {
            case .features: "sparkles"
            case .improvements: "wand.and.stars"
            case .fixes: "wrench.and.screwdriver"
            case .performance: "gauge.with.dots.needle.67percent"
            case .security: "lock.shield"
            }
        }

        init?(heading: String) {
            let text = heading.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi"))
                .replacingOccurrences(of: "đ", with: "d")
            func has(_ words: String...) -> Bool { words.contains { text.contains($0) } }
            if has("security", "bao mat") { self = .security }
            else if has("performance", "hieu nang", "toc do") { self = .performance }
            else if has("fix", "bug", "sua loi") { self = .fixes }
            else if has("feature", "tinh nang", "what's new", "added") || ["moi", "new"].contains(text) { self = .features }
            else if has("improve", "cai tien", "cai thien", "enhance") { self = .improvements }
            else { return nil }
        }
    }

    struct Section: Equatable, Sendable, Identifiable {
        let id: Int
        /// The heading as written when it is not one of the five groups. Never relabelled by guesswork.
        let title: String
        let category: Category?
        /// Inline Markdown, one per bullet or paragraph.
        var items: [String]
    }

    let sections: [Section]
    var isEmpty: Bool { sections.isEmpty }

    init(markdown: String) {
        var found: [Section] = []
        var inCode = false, openItem = false

        func append(_ text: String) {
            if found.isEmpty { found.append(Section(id: 0, title: "", category: nil, items: [])) }
            found[found.count - 1].items.append(text)
        }
        for raw in markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") { inCode.toggle(); openItem = false; continue }
            if line.isEmpty { openItem = false; continue }
            if !inCode, line.hasPrefix("#") {
                let title = line.drop { $0 == "#" }.trimmingCharacters(in: CharacterSet(charactersIn: " #:*"))
                if !title.isEmpty {
                    found.append(Section(id: found.count, title: title, category: Category(heading: title), items: []))
                }
                openItem = false
            } else if !inCode, let bullet = line.range(of: #"^([-*+]|\d+[.)])\s+"#, options: .regularExpression) {
                append(String(line[bullet.upperBound...]))
                openItem = true
            } else if openItem, let last = found.indices.last, let item = found[last].items.indices.last {
                found[last].items[item] += " " + line
            } else {
                append(line)
                openItem = !inCode
            }
        }
        sections = found.filter { !$0.items.isEmpty }
    }
}

/// Decides when "what's new" is shown: once per version, and only after the installer confirmed it.
enum UpdateWelcome {
    static func shouldShow(installed: String, running: String, lastShown: String?) -> Bool {
        installed == running && lastShown != running
    }
}
