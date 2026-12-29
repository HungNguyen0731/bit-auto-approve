import AppKit
import Foundation
import SwiftUI
import Darwin
import CryptoKit
import Security
import WebKit
import Network
import IOKit

// MARK: - Native Git Manager

struct GitRepository: Identifiable, Codable {
    var id: String { path }
    let path: String
    var branch: String
    var summary: String
    var dirty: Bool
    var ahead: Int
    var behind: Int
}

enum GitStatusCategory {
    case modified
    case added
    case deleted
    case untracked
    case conflicted
    case renamed
    case copied
    case unknown(Character)

    var code: String {
        switch self {
        case .modified: return "M"
        case .added: return "A"
        case .deleted: return "D"
        case .untracked: return "?"
        case .conflicted: return "!"
        case .renamed: return "R"
        case .copied: return "C"
        case .unknown(let ch): return String(ch)
        }
    }

    var label: String {
        switch self {
        case .modified: return "Modified"
        case .added: return "Added"
        case .deleted: return "Deleted"
        case .untracked: return "Untracked"
        case .conflicted: return "Conflicted"
        case .renamed: return "Renamed"
        case .copied: return "Copied"
        case .unknown: return "Changed"
        }
    }

    var systemImage: String {
        switch self {
        case .modified: return "square.and.pencil"
        case .added: return "plus.circle.fill"
        case .deleted: return "minus.circle.fill"
        case .untracked: return "questionmark.circle.fill"
        case .conflicted: return "exclamationmark.triangle.fill"
        case .renamed: return "arrow.triangle.branch"
        case .copied: return "doc.on.doc.fill"
        case .unknown: return "doc.badge.ellipsis"
        }
    }

    var color: Color {
        switch self {
        case .modified: return AppPalette.amber
        case .added: return AppPalette.mint
        case .deleted: return AppPalette.red
        case .untracked: return AppPalette.purple
        case .conflicted: return AppPalette.red
        case .renamed: return AppPalette.teal
        case .copied: return AppPalette.teal
        case .unknown: return Color.secondary
        }
    }
}

struct GitStatusBadge: View {
    let status: GitStatusCategory

    var body: some View {
        Text(status.code)
            .font(.system(size: 11, weight: .bold, design: .monospaced))
            .foregroundStyle(status.color)
            .frame(width: 20, height: 20)
            .background(status.color.opacity(0.13), in: RoundedRectangle(cornerRadius: Radius.key, style: .continuous))
            .help(status.label)
            .accessibilityLabel(status.label)
    }
}

/// Symbol, name and pending count of one Git command.
private struct GitToolLabel: View {
    let label: String
    let icon: String
    var count = 0
    var danger = false
    var compact = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 14, weight: .medium)).foregroundStyle(enabled ? AppPalette.blue : AppPalette.inkMuted)
            if !compact { Text(label).font(GPType.control).foregroundStyle(enabled ? AppPalette.ink : AppPalette.inkMuted) }
            if count > 0 {
                Text("\(count)").font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(AppPalette.onFill)
                    .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 16)
                    .background(danger ? AppPalette.dangerFill : AppPalette.accentFill, in: Capsule())
            }
        }
        .fixedSize()
        .padding(.horizontal, compact ? 7 : 8).frame(height: 30)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
    }
}

/// Heading of a Git dialog: what will happen and to which branch.
private struct GitSheetHeader: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            IconTile(symbol: symbol)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title).font(GPType.inspector).accessibilityAddTraits(.isHeader)
                Text(detail).font(GPType.meta).foregroundStyle(AppPalette.inkMuted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}

private struct GitSectionTitle: View {
    let title: String
    let count: Int
    let collapsed: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: collapsed ? "chevron.right" : "chevron.down").font(.system(size: 9, weight: .bold)).frame(width: 10)
            Text(title).font(.system(size: 12, weight: .semibold))
            Text("\(count)").font(GPType.meta).monospacedDigit()
        }
        .foregroundStyle(AppPalette.inkMuted)
        .frame(minHeight: 24)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Selection and hover of a row that is not one single button.
private struct GitRowFill: ViewModifier {
    let selected: Bool
    var radius = Radius.control
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .background(selected ? AppPalette.selected : hovering ? AppPalette.subtleFill : .clear,
                        in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .onHover { hovering = $0 }
            .animation(Motion.hover, value: hovering)
    }
}

private extension View {
    func gitRow(selected: Bool, radius: CGFloat = Radius.control) -> some View { modifier(GitRowFill(selected: selected, radius: radius)) }
}

struct GitFileChange: Identifiable {
    var id: String { path }
    let path: String
    let index: Character
    let worktree: Character
    var staged: Bool { index != " " && index != "?" }
    var unstaged: Bool { worktree != " " || index == "?" }
    var untracked: Bool { index == "?" }
    var conflicted: Bool { index == "U" || worktree == "U" || (index == "A" && worktree == "A") || (index == "D" && worktree == "D") }

    var filename: String {
        URL(fileURLWithPath: path).lastPathComponent
    }

    var directory: String {
        let parent = URL(fileURLWithPath: path).deletingLastPathComponent().path
        return (parent.isEmpty || parent == ".") ? "" : parent
    }

    func statusType(staged: Bool) -> GitStatusCategory {
        if conflicted { return .conflicted }
        let char = staged ? index : (untracked ? "?" : worktree)
        switch char {
        case "M": return .modified
        case "A": return .added
        case "D": return .deleted
        case "?": return .untracked
        case "U": return .conflicted
        case "R": return .renamed
        case "C": return .copied
        default: return .unknown(char)
        }
    }
}

struct GitCommit: Identifiable {
    let id: String
    let parents: [String]
    let refs: String
    let author: String
    let date: String
    let message: String
}

struct GitSnapshot {
    let repository: GitRepository
    let changes: [GitFileChange]
    let commits: [GitCommit]
    let branches: [String]
    let stashes: [String]
    var remotes: [String] = []
    var tags: [String] = []
    var remoteBranches: [String] = []
}

struct GitCommandError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

// MARK: - Hardware-Bound Secure Vault (Zero-Keychain Prompt Across App Updates)
enum AppSecureVault {
    private static var vaultURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("GitPulse", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        return dir.appendingPathComponent("credentials_vault.enc")
    }

    private static func deriveKey() -> SymmetricKey {
        let platformExpert = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        defer { if platformExpert != 0 { IOObjectRelease(platformExpert) } }
        let hardwareUUID: String
        if platformExpert != 0,
           let uuidString = IORegistryEntryCreateCFProperty(platformExpert, kIOPlatformUUIDKey as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String {
            hardwareUUID = uuidString
        } else {
            hardwareUUID = "GitPulse-Device-Hardware-UUID-Fallback"
        }
        let salt = Data("com.hungnv.gitpulse.vault.salt.v1".utf8)
        let inputMaterial = Data((hardwareUUID + ":" + NSUserName()).utf8)
        return HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: inputMaterial), salt: salt, outputByteCount: 32)
    }

    private static func loadVaultDict() -> [String: String] {
        let url = vaultURL
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url) else { return [:] }
        do {
            let key = deriveKey()
            let box = try AES.GCM.SealedBox(combined: data)
            let decryptedData = try AES.GCM.open(box, using: key)
            if let dict = try? JSONSerialization.jsonObject(with: decryptedData) as? [String: String] {
                return dict
            }
        } catch {
            // Decryption failure or corrupted payload
        }
        return [:]
    }

    private static func saveVaultDict(_ dict: [String: String]) {
        let url = vaultURL
        let key = deriveKey()
        guard let jsonData = try? JSONSerialization.data(withJSONObject: dict) else { return }
        guard let sealed = try? AES.GCM.seal(jsonData, using: key) else { return }
        guard let combined = sealed.combined else { return }
        try? combined.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    static func get(_ key: String) -> String? {
        loadVaultDict()[key]
    }

    static func set(_ key: String, value: String?) {
        var dict = loadVaultDict()
        if let value = value, !value.isEmpty {
            dict[key] = value
        } else {
            dict.removeValue(forKey: key)
        }
        saveVaultDict(dict)
    }

    static func remove(_ key: String) {
        var dict = loadVaultDict()
        dict.removeValue(forKey: key)
        saveVaultDict(dict)
    }
}

enum GitKeychainHelper {
    static func saveInternetPassword(server: String, account: String, password: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassInternetPassword,
            kSecAttrServer as String: server,
            kSecAttrAccount as String: account,
            kSecAttrProtocol as String: kSecAttrProtocolHTTPS
        ]
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = password.data(using: .utf8) ?? Data()
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    static func loadInternetPassword(server: String, account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassInternetPassword,
            kSecAttrServer as String: server,
            kSecAttrAccount as String: account,
            kSecAttrProtocol as String: kSecAttrProtocolHTTPS,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
           let data = result as? Data,
           let pass = String(data: data, encoding: .utf8) {
            return pass
        }
        return nil
    }
}

struct GitAuthError: Identifiable {
    let id = UUID()
    let host: String
    let username: String
    let remoteUrl: String
    let pendingCommands: [[String]]
}

/// Invoked only on GitManagerModel's serial worker queue. No shell interpolation.
enum GitProcessService {
    static func run(_ path: String, _ arguments: [String], allowed: Set<Int32> = [0], askpassPassword: String? = nil) throws -> String {
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let outURL = temporary.appendingPathComponent("stdout")
        let errURL = temporary.appendingPathComponent("stderr")
        FileManager.default.createFile(atPath: outURL.path, contents: nil)
        FileManager.default.createFile(atPath: errURL.path, contents: nil)
        let output = try FileHandle(forWritingTo: outURL)
        let errors = try FileHandle(forWritingTo: errURL)
        defer { try? output.close(); try? errors.close() }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = [
            "--literal-pathspecs",
            "-c", "credential.helper=osxkeychain",
            "-C", path
        ] + arguments
        process.standardOutput = output
        process.standardError = errors
        process.standardInput = FileHandle.nullDevice
        var environment = ProcessInfo.processInfo.environment
        environment["GIT_TERMINAL_PROMPT"] = "0"
        environment["GIT_PAGER"] = "cat"
        environment["LC_ALL"] = "C"
        environment["GIT_OPTIONAL_LOCKS"] = "0"

        var pathEnv = environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        let extraPaths = [
            "/Library/Developer/CommandLineTools/usr/libexec/git-core",
            "/Applications/Xcode.app/Contents/Developer/usr/libexec/git-core",
            "/opt/homebrew/bin",
            "/usr/local/bin"
        ]
        for p in extraPaths {
            if FileManager.default.fileExists(atPath: p) && !pathEnv.contains(p) {
                pathEnv = "\(p):\(pathEnv)"
            }
        }
        environment["PATH"] = pathEnv

        if let pass = askpassPassword {
            let script = temporary.appendingPathComponent("git-askpass.sh")
            let content = "#!/bin/sh\ncat << 'EOF_PASS'\n\(pass)\nEOF_PASS\n"
            try? content.write(to: script, atomically: true, encoding: .utf8)
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
            environment["GIT_ASKPASS"] = script.path
            environment["SSH_ASKPASS"] = script.path
        }

        process.environment = environment
        try process.run()
        let deadline = Date().addingTimeInterval(90)
        while process.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
        if process.isRunning {
            process.terminate()
            Thread.sleep(forTimeInterval: 0.2)
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            process.waitUntilExit()
            throw GitCommandError(message: "Git operation timed out after 90 seconds. Refresh before retrying.")
        }
        process.waitUntilExit()
        let result = String(decoding: try Data(contentsOf: outURL), as: UTF8.self)
        if !allowed.contains(process.terminationStatus) {
            let detail = String(decoding: (try? Data(contentsOf: errURL)) ?? Data(), as: UTF8.self)
            throw GitCommandError(message: detail.isEmpty ? "Git exited with status \(process.terminationStatus)." : detail)
        }
        return result
    }

    static func parseStatus(_ raw: String) -> [GitFileChange] {
        let entries = raw.split(separator: "\0", omittingEmptySubsequences: true).map(String.init)
        var changes: [GitFileChange] = []
        var i = 0
        while i < entries.count {
            let entry = entries[i]
            let characters = Array(entry)
            if characters.count >= 4 {
                let x = characters[0], y = characters[1]
                changes.append(GitFileChange(path: String(characters.dropFirst(3)), index: x, worktree: y))
                // Porcelain -z records destination first, followed by original path for renames/copies.
                if x == "R" || x == "C" || y == "R" || y == "C" { i += 1 }
            }
            i += 1
        }
        return changes
    }

    static func repository(_ path: String) throws -> GitRepository {
        let changes = parseStatus(try run(path, ["status", "--porcelain=v1", "-z", "--untracked-files=all"]))
        let branch = (try? run(path, ["symbolic-ref", "--quiet", "--short", "HEAD"]))?.trimmingCharacters(in: .whitespacesAndNewlines)
        let detached = (try? run(path, ["rev-parse", "--short", "HEAD"]))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "unborn"
        let counts = ((try? run(path, ["rev-list", "--left-right", "--count", "HEAD...@{upstream}"])) ?? "").split(whereSeparator: { $0.isWhitespace }).compactMap { Int($0) }
        let summary = ((try? run(path, ["log", "-1", "--format=%s"])) ?? "No commits yet").trimmingCharacters(in: .whitespacesAndNewlines)
        return GitRepository(path: path, branch: branch ?? "Detached \(detached)", summary: summary,
                             dirty: !changes.isEmpty, ahead: counts.first ?? 0, behind: counts.count > 1 ? counts[1] : 0)
    }

    static func scanSpecificFolders(_ urls: [URL]) -> [GitRepository] {
        let manager = FileManager.default
        var paths: Set<String> = []
        for url in urls {
            let standardized = url.standardizedFileURL
            if manager.fileExists(atPath: standardized.appendingPathComponent(".git").path) {
                paths.insert(standardized.path)
            } else if let subdirs = try? manager.contentsOfDirectory(at: standardized, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
                for sub in subdirs {
                    if manager.fileExists(atPath: sub.appendingPathComponent(".git").path) {
                        paths.insert(sub.standardizedFileURL.path)
                    }
                }
            }
        }
        return paths.sorted().compactMap { try? repository($0) }
    }

    static func scan(_ root: URL) throws -> [GitRepository] {
        let manager = FileManager.default
        var paths: Set<String> = []
        func inspect(_ url: URL) {
            if manager.fileExists(atPath: url.appendingPathComponent(".git").path) { paths.insert(url.standardizedFileURL.path) }
        }
        inspect(root)
        let excluded: Set<String> = [".git", "node_modules", ".build", "vendor", "Pods", "DerivedData", ".Trash"]
        guard let enumerator = manager.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [], errorHandler: { _, _ in true }) else {
            throw GitCommandError(message: "Cannot read the selected folder.")
        }
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if excluded.contains(url.lastPathComponent) || values?.isSymbolicLink == true { enumerator.skipDescendants(); continue }
            if values?.isDirectory == true { inspect(url) }
        }
        return paths.sorted().compactMap { try? repository($0) }
    }

    static func snapshot(_ path: String) throws -> GitSnapshot {
        let repo = try repository(path)
        let changes = parseStatus(try run(path, ["status", "--porcelain=v1", "-z", "--untracked-files=all"]))
        let raw = (try? run(path, ["log", "--all", "HEAD", "--topo-order", "-n", "250", "--date=iso-strict", "--format=%H%x00%P%x00%D%x00%an%x00%ad%x00%s%x00"])) ?? ""
        let fields = raw.components(separatedBy: "\0")
        var commits: [GitCommit] = []
        var i = 0
        while i + 5 < fields.count {
            let hash = fields[i].trimmingCharacters(in: .whitespacesAndNewlines)
            if !hash.isEmpty {
                commits.append(GitCommit(id: hash, parents: fields[i + 1].split(separator: " ").map(String.init), refs: fields[i + 2], author: fields[i + 3], date: fields[i + 4], message: fields[i + 5]))
            }
            i += 6
        }
        let branches = (try? run(path, ["for-each-ref", "--format=%(refname:short)", "refs/heads/"]))?
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty } ?? []
        let stashes = (try? run(path, ["stash", "list", "--format=%gd: %s"]))?
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty } ?? []
        let remotes = (try? run(path, ["remote"]))?
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty } ?? []
        let tags = (try? run(path, ["tag", "-l"]))?
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty } ?? []
        let remoteBranches = (try? run(path, ["branch", "-r", "--format=%(refname:short)"]))?
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasSuffix("/HEAD") } ?? []
        return GitSnapshot(repository: repo, changes: changes, commits: commits, branches: branches, stashes: stashes, remotes: remotes, tags: tags, remoteBranches: remoteBranches)
    }

    static func diff(_ path: String, change: GitFileChange?, staged: Bool, commit: GitCommit?) throws -> String {
        if let commit = commit { return try run(path, ["show", "--format=fuller", "--stat", "--patch", "--no-ext-diff", "--no-textconv", "--no-color", commit.id]) }
        guard let change = change else { return "Select a file or commit to inspect its diff." }
        if change.untracked {
            return try run(path, ["diff", "--no-index", "--no-ext-diff", "--no-textconv", "--no-color", "--", "/dev/null", change.path], allowed: [0, 1])
        }
        return try run(path, ["diff", "--no-ext-diff", "--no-textconv", "--no-color"] + (staged ? ["--cached"] : []) + ["--", change.path])
    }
}

enum GitViewMode {
    case repositoryBrowser
    case workspace
}

final class GitManagerModel: ObservableObject {
    @Published var root: URL?
    @Published var repositories: [GitRepository] = []
    @Published var excludedPaths: Set<String> = []
    @Published var selectedPath: String?
    @Published var viewMode: GitViewMode = .repositoryBrowser
    @Published var openTabs: [String] = []
    @Published var snapshot: GitSnapshot?
    @Published var diff = "Select a file or commit to inspect its diff."
    @Published var selectedCommit: GitCommit?
    @Published var selectedFile: GitFileChange?
    @Published var fileIsStaged = false
    @Published var busy = false
    @Published var message = "Choose a folder to discover Git repositories, including nested repositories."
    @Published var authErrorDetails: GitAuthError? = nil
    private let queue = DispatchQueue(label: "app.git-manager", qos: .userInitiated)
    private let excludedKey = "BitbucketPRApprover.GitManager.excludedPaths"
    private let reposKey = "BitbucketPRApprover.GitManager.repositories"
    private let selectedRepoKey = "BitbucketPRApprover.GitManager.selectedPath"
    private let openTabsKey = "BitbucketPRApprover.GitManager.openTabs"
    private var snapshotCache: [String: GitSnapshot] = [:]

    init() {
        if let stored = UserDefaults.standard.stringArray(forKey: excludedKey) {
            excludedPaths = Set(stored)
        }
        if let data = UserDefaults.standard.data(forKey: reposKey),
           let list = try? JSONDecoder().decode([GitRepository].self, from: data) {
            repositories = list.filter { !excludedPaths.contains($0.path) }
        }
        if let tabs = UserDefaults.standard.stringArray(forKey: openTabsKey) {
            openTabs = tabs
        }
        if let savedPath = UserDefaults.standard.string(forKey: selectedRepoKey),
           repositories.contains(where: { $0.path == savedPath }) {
            selectedPath = savedPath
            viewMode = .workspace
            refresh()
        }
    }

    private func persistExcluded() {
        UserDefaults.standard.set(Array(excludedPaths), forKey: excludedKey)
    }

    private func persistRepositories() {
        if let data = try? JSONEncoder().encode(repositories) {
            UserDefaults.standard.set(data, forKey: reposKey)
        }
    }

    private func persistTabsAndSelection() {
        UserDefaults.standard.set(openTabs, forKey: openTabsKey)
        if let selectedPath = selectedPath {
            UserDefaults.standard.set(selectedPath, forKey: selectedRepoKey)
        } else {
            UserDefaults.standard.removeObject(forKey: selectedRepoKey)
        }
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose Git Repositories or Workspace Folder"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            let urls = panel.urls
            if urls.count > 1 {
                scanMultiple(urls)
            } else if let single = urls.first {
                scan(single)
            }
        }
    }

    func scanMultiple(_ urls: [URL]) {
        guard !busy else { return }
        root = urls.first
        busy = true
        message = "Scanning \(urls.count) selected folders…"
        queue.async {
            let repos = GitProcessService.scanSpecificFolders(urls)
            DispatchQueue.main.async {
                self.repositories = repos.filter { !self.excludedPaths.contains($0.path) }
                self.persistRepositories()
                self.snapshot = nil
                self.selectedPath = nil
                self.selectedFile = nil
                self.selectedCommit = nil
                self.diff = "Select a file or commit to inspect its diff."
                self.busy = false
                self.viewMode = .repositoryBrowser
                let count = self.repositories.count
                let excludedCount = self.excludedPaths.count
                self.message = count == 0 ? "No Git repositories found in the selected folders." : "Found \(count) repositories\(excludedCount > 0 ? " (\(excludedCount) excluded)" : "")."
            }
        }
    }

    func scan(_ url: URL) {
        guard !busy else { return }
        root = url
        busy = true
        message = "Scanning \(url.path)…"
        queue.async {
            do {
                let repos = try GitProcessService.scan(url)
                DispatchQueue.main.async {
                    self.repositories = repos.filter { !self.excludedPaths.contains($0.path) }
                    self.persistRepositories()
                    self.snapshot = nil
                    self.selectedPath = nil
                    self.selectedFile = nil
                    self.selectedCommit = nil
                    self.diff = "Select a file or commit to inspect its diff."
                    self.busy = false
                    self.viewMode = .repositoryBrowser
                    let count = self.repositories.count
                    let excludedCount = self.excludedPaths.count
                    self.message = count == 0 ? "No repositories found. Bare repositories are not working copies." : "Found \(count) repositories\(excludedCount > 0 ? " (\(excludedCount) excluded)" : "")."
                }
            } catch { self.finish(error.localizedDescription) }
        }
    }

    func openTab(_ path: String) {
        if !openTabs.contains(path) {
            openTabs.append(path)
        }
        select(path)
        viewMode = .workspace
        persistTabsAndSelection()
    }

    func closeTab(_ path: String) {
        openTabs.removeAll { $0 == path }
        if selectedPath == path {
            if let next = openTabs.last {
                select(next)
            } else {
                selectedPath = nil
                snapshot = nil
                selectedFile = nil
                selectedCommit = nil
                diff = "Select a file or commit to inspect its diff."
                viewMode = .repositoryBrowser
            }
        }
        persistTabsAndSelection()
    }

    func showBrowser() {
        viewMode = .repositoryBrowser
    }

    func excludeRepository(_ path: String) {
        excludedPaths.insert(path)
        persistExcluded()
        withAnimation(.easeInOut(duration: 0.2)) {
            repositories.removeAll { $0.path == path }
            persistRepositories()
            openTabs.removeAll { $0 == path }
            if selectedPath == path {
                if let next = openTabs.last {
                    select(next)
                } else if let nextRepo = repositories.first {
                    select(nextRepo.path)
                } else {
                    selectedPath = nil
                    snapshot = nil
                    selectedFile = nil
                    selectedCommit = nil
                    diff = "Select a file or commit to inspect its diff."
                    viewMode = .repositoryBrowser
                }
            }
            persistTabsAndSelection()
        }
        let repoName = URL(fileURLWithPath: path).lastPathComponent
        message = "Excluded '\(repoName)' from list. (Files on disk remain unchanged)"
    }

    func restoreExcludedRepositories() {
        excludedPaths.removeAll()
        persistExcluded()
        if let root = root {
            scan(root)
        } else {
            message = "Excluded repository filters reset."
        }
    }

    func restoreRepository(_ path: String) {
        excludedPaths.remove(path)
        persistExcluded()
        if let root = root {
            scan(root)
        }
    }

    func select(_ path: String) {
        guard !busy else { return }
        selectedPath = path
        selectedCommit = nil
        selectedFile = nil
        diff = "Select a file or commit to inspect its diff."
        // Fast display from cache if available to prevent UI lag
        if let cached = snapshotCache[path] {
            snapshot = cached
        } else {
            snapshot = nil
        }
        persistTabsAndSelection()
        refresh()
    }

    private var lastRefreshTime: Date = .distantPast

    func refresh() {
        let now = Date()
        guard now.timeIntervalSince(lastRefreshTime) > 0.4 else { return }
        lastRefreshTime = now
        perform(nil)
    }

    func perform(_ arguments: [String]?, askpassPassword: String? = nil) {
        guard !busy, let path = selectedPath else { return }
        busy = true
        queue.async {
            do {
                if let arguments = arguments { _ = try GitProcessService.run(path, arguments, askpassPassword: askpassPassword) }
                let state = try GitProcessService.snapshot(path)
                DispatchQueue.main.async {
                    self.snapshotCache[path] = state
                    self.snapshot = state
                    if let index = self.repositories.firstIndex(where: { $0.path == path }) {
                        self.repositories[index] = state.repository
                        self.persistRepositories()
                    }
                    if arguments == nil, let currentFile = self.selectedFile {
                        if let updatedFile = state.changes.first(where: { $0.path == currentFile.path }) {
                            self.selectedFile = updatedFile
                            self.inspect(file: updatedFile, staged: self.fileIsStaged, commit: nil)
                        } else {
                            self.selectedFile = nil
                            self.diff = "Select a file or commit to inspect its diff."
                        }
                    } else if arguments != nil {
                        self.selectedFile = nil
                        self.selectedCommit = nil
                        self.diff = "Select a file or commit to inspect its diff."
                    }
                    self.busy = false
                    self.message = arguments == nil ? "Repository refreshed." : "Git operation completed."
                }
            } catch {
                let errText = error.localizedDescription
                self.finish(errText, failedCommands: arguments.map { [$0] } ?? [])
            }
        }
    }

    func performSequence(_ commands: [[String]], askpassPassword: String? = nil) {
        guard !busy, let path = selectedPath else { return }
        busy = true
        queue.async {
            do {
                for args in commands {
                    _ = try GitProcessService.run(path, args, askpassPassword: askpassPassword)
                }
                let state = try GitProcessService.snapshot(path)
                DispatchQueue.main.async {
                    self.snapshot = state
                    if let index = self.repositories.firstIndex(where: { $0.path == path }) { self.repositories[index] = state.repository }
                    self.selectedFile = nil
                    self.selectedCommit = nil
                    self.diff = "Select a file or commit to inspect its diff."
                    self.busy = false
                    self.message = "Git operations completed successfully."
                }
            } catch {
                let errText = error.localizedDescription
                self.finish(errText, failedCommands: commands)
            }
        }
    }

    func inspect(file: GitFileChange? = nil, staged: Bool = false, commit: GitCommit? = nil) {
        guard !busy, let path = selectedPath else { return }
        selectedFile = file
        fileIsStaged = staged
        selectedCommit = commit
        busy = true
        queue.async {
            do {
                let text = try GitProcessService.diff(path, change: file, staged: staged, commit: commit)
                DispatchQueue.main.async {
                    self.diff = text.isEmpty ? "No textual changes (the file may be binary)." : String(text.prefix(500_000))
                    self.busy = false
                }
            } catch { self.finish(error.localizedDescription) }
        }
    }

    func unstage(_ file: GitFileChange?) {
        let paths = file.map { [$0.path] } ?? ["."]
        // git rm --cached is the correct index-only operation on an unborn branch.
        if snapshot?.commits.isEmpty == true {
            perform(["rm", "--cached", "-r", "--"] + paths)
        } else { perform(["reset", "HEAD", "--"] + paths) }
    }

    private func finish(_ text: String, failedCommands: [[String]] = []) {
        DispatchQueue.main.async {
            self.message = text
            self.busy = false
            let lower = text.lowercased()
            if lower.contains("could not read password") ||
               lower.contains("terminal prompts disabled") ||
               lower.contains("authentication failed") ||
               lower.contains("invalid credentials") {
                self.handleAuthFailure(message: text, pendingCommands: failedCommands)
            }
        }
    }

    private func handleAuthFailure(message: String, pendingCommands: [[String]]) {
        var parsedUser = ""
        var parsedHost = "bitbucket.org"
        var parsedUrl = ""

        let pattern = "https?://([^@]+)@([^'/:]+)"
        if let regex = try? NSRegularExpression(pattern: pattern),
           let match = regex.firstMatch(in: message, range: NSRange(message.startIndex..., in: message)) {
            if let userRange = Range(match.range(at: 1), in: message) {
                parsedUser = String(message[userRange])
            }
            if let hostRange = Range(match.range(at: 2), in: message) {
                parsedHost = String(message[hostRange])
            }
        }

        if parsedUser.isEmpty, let path = selectedPath {
            if let remoteUrl = try? GitProcessService.run(path, ["remote", "get-url", "origin"]).trimmingCharacters(in: .whitespacesAndNewlines) {
                parsedUrl = remoteUrl
                if let regex = try? NSRegularExpression(pattern: pattern),
                   let match = regex.firstMatch(in: remoteUrl, range: NSRange(remoteUrl.startIndex..., in: remoteUrl)) {
                    if let userRange = Range(match.range(at: 1), in: remoteUrl) {
                        parsedUser = String(remoteUrl[userRange])
                    }
                    if let hostRange = Range(match.range(at: 2), in: remoteUrl) {
                        parsedHost = String(remoteUrl[hostRange])
                    }
                }
            }
        }

        if parsedUser.isEmpty { parsedUser = "phuongnn1" }

        self.authErrorDetails = GitAuthError(
            host: parsedHost,
            username: parsedUser,
            remoteUrl: parsedUrl,
            pendingCommands: pendingCommands
        )
    }

    func saveAndRetryWithCredentials(authError: GitAuthError, password: String, saveToKeychain: Bool) {
        if saveToKeychain {
            GitKeychainHelper.saveInternetPassword(server: authError.host, account: authError.username, password: password)
        }
        self.authErrorDetails = nil
        self.performSequence(authError.pendingCommands, askpassPassword: password)
    }
}

struct GitGraphRow {
    let lane: Int
    let before: [String]
    let after: [String]
    let parentLanes: [Int]
}

enum GitGraphLayout {
    static func rows(_ commits: [GitCommit]) -> [GitGraphRow] {
        var lanes: [String] = []
        return commits.map { commit in
            if !lanes.contains(commit.id) { lanes.append(commit.id) }
            let before = lanes
            let lane = lanes.firstIndex(of: commit.id)!
            lanes.remove(at: lane)
            for (offset, parent) in commit.parents.enumerated() where !lanes.contains(parent) {
                lanes.insert(parent, at: min(lane + offset, lanes.count))
            }
            return GitGraphRow(lane: lane, before: before, after: lanes, parentLanes: commit.parents.compactMap { lanes.firstIndex(of: $0) })
        }
    }
}

struct GitGraphCell: View {
    let row: GitGraphRow
    private let colors: [Color] = [AppPalette.blue, AppPalette.amber, AppPalette.purple, AppPalette.mint, AppPalette.teal, Color.pink]
    var body: some View {
        Canvas { context, size in
            func x(_ lane: Int) -> CGFloat { CGFloat(lane) * 16 + 10 }
            for (index, hash) in row.before.enumerated() where index != row.lane {
                if let next = row.after.firstIndex(of: hash) {
                    var path = Path()
                    path.move(to: CGPoint(x: x(index), y: 0))
                    path.addCurve(to: CGPoint(x: x(next), y: size.height), control1: CGPoint(x: x(index), y: size.height * 0.5), control2: CGPoint(x: x(next), y: size.height * 0.5))
                    context.stroke(path, with: .color(colors[index % colors.count]), lineWidth: 2)
                }
            }
            var incoming = Path()
            incoming.move(to: CGPoint(x: x(row.lane), y: 0))
            incoming.addLine(to: CGPoint(x: x(row.lane), y: size.height / 2))
            context.stroke(incoming, with: .color(colors[row.lane % colors.count]), lineWidth: 2)
            for parent in row.parentLanes {
                var path = Path()
                path.move(to: CGPoint(x: x(row.lane), y: size.height / 2))
                path.addCurve(to: CGPoint(x: x(parent), y: size.height), control1: CGPoint(x: x(row.lane), y: size.height * 0.8), control2: CGPoint(x: x(parent), y: size.height * 0.8))
                context.stroke(path, with: .color(colors[parent % colors.count]), lineWidth: 2)
            }
            context.fill(Path(ellipseIn: CGRect(x: x(row.lane) - 4, y: size.height / 2 - 4, width: 8, height: 8)), with: .color(colors[row.lane % colors.count]))
        }.frame(width: CGFloat(max(row.before.count, row.after.count, 1)) * 16 + 12, height: 50).accessibilityHidden(true)
    }
}

enum GitManagerSheet: Identifiable {
    case pull, push, fetch, branch, merge, stash, checkoutRemote(String), createPR
    var id: String {
        switch self {
        case .pull: return "pull"
        case .push: return "push"
        case .fetch: return "fetch"
        case .branch: return "branch"
        case .merge: return "merge"
        case .stash: return "stash"
        case .checkoutRemote(let b): return "checkoutRemote_\(b)"
        case .createPR: return "createPR"
        }
    }
}

struct BitbucketReviewer: Identifiable, Hashable {
    var id: String { uuid }
    let uuid: String
    let displayName: String
    let nickname: String
    let accountId: String
    let avatarUrl: String?

    static func parseArray(_ jsonList: [[String: Any]]) -> [BitbucketReviewer] {
        return jsonList.compactMap { dict in
            guard let uuid = dict["uuid"] as? String else { return nil }
            let name = dict["display_name"] as? String ?? dict["nickname"] as? String ?? "Reviewer"
            let nick = dict["nickname"] as? String ?? name
            let accId = dict["account_id"] as? String ?? ""
            let links = dict["links"] as? [String: Any]
            let avatar = links?["avatar"] as? [String: Any]
            let avatarUrl = avatar?["href"] as? String
            return BitbucketReviewer(uuid: uuid, displayName: name, nickname: nick, accountId: accId, avatarUrl: avatarUrl)
        }
    }
}

struct GitManagerView: View {
    @ObservedObject var model: GitManagerModel
    @ObservedObject var appModel: AppModel
    @State private var search = ""
    @State private var historySearch = ""
    @State private var mode = 0
    @State private var commitMessage = ""
    @State private var amend = false
    @State private var pushImmediately = true
    @State private var stashOnCommit = false
    @State private var selectedUnstagedPaths: Set<String> = []
    @State private var inputAuthPassword = ""
    @State private var rememberAuthInKeychain = true
    @State private var availableReviewers: [BitbucketReviewer] = []
    @State private var selectedReviewerUUIDs: Set<String> = []
    @State private var isLoadingReviewers = false
    @State private var branchName = ""
    @State private var stashMessage = ""
    @State private var discard: GitFileChange?
    @State private var confirmDiscard = false
    @State private var confirmAmend = false
    @State private var repoToExclude: GitRepository?
    @State private var confirmExclude = false
    @State private var isRepoListCollapsed = false
    @State private var isBranchesCollapsed = false
    @State private var isRemotesCollapsed = false
    @State private var isTagsCollapsed = false
    @State private var isStashesCollapsed = false
    @State private var isStagedListCollapsed = false
    @State private var isDiffCollapsed = false
    @State private var isDiffMaximized = false

    // SourceTree Header Sheets state
    @State private var activeSheet: GitManagerSheet? = nil
    @State private var pullRemote = "origin"
    @State private var pullBranch = ""
    @State private var pullRebase = false

    @State private var pushRemote = "origin"
    @State private var pushForce = false
    @State private var pushTags = false

    @State private var fetchRemote = "origin"
    @State private var fetchAllRemotes = true
    @State private var fetchPrune = true
    @State private var fetchTags = true

    @State private var branchTab = 0
    @State private var branchNameInput = ""
    @State private var checkoutTargetBranch = ""
    @State private var checkoutNewImmediately = true

    @State private var mergeTargetBranch = ""
    @State private var mergeNoFf = false

    @State private var stashMessageInput = ""

    // Checkout Remote Branch state (SourceTree style)
    @State private var checkoutRemoteTarget = ""
    @State private var checkoutRemoteLocalName = ""
    @State private var checkoutRemoteTrack = true
    @State private var checkoutRemotePull = true

    // Create PR state (Direct Bitbucket API Creation)
    @State private var prTargetBranch = "dev"
    @State private var prTitle = ""
    @State private var prDescription = ""
    @State private var isCreatingPR = false
    @State private var prStatusMessage = ""
    @State private var prErrorMessage = ""
    @State private var createdPRUrl: String? = nil
    @State private var createdPRNumber: String? = nil
    @State private var showingPRSuccessAlert = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            if model.viewMode == .workspace || !model.openTabs.isEmpty {
                navigationTabBar
                Hairline()
            }
            if model.viewMode == .repositoryBrowser || model.selectedPath == nil {
                repositoryBrowserView
            } else {
                workspaceView
            }
            // Before the first folder there is nothing to report; the page itself says what to do.
            if model.viewMode == .workspace || model.busy || model.root != nil || !model.repositories.isEmpty {
                Hairline()
                statusBar
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .disabled(model.busy)
        .alert("Bỏ thay đổi trong working copy?", isPresented: $confirmDiscard) {
            Button("Hủy", role: .cancel) { discard = nil }
            Button("Bỏ thay đổi", role: .destructive) {
                if let file = discard { model.perform(["restore", "--worktree", "--", file.path]) }
                discard = nil
            }
        } message: { Text("Thay đổi chưa stage của \(discard?.path ?? "file này") sẽ mất vĩnh viễn. Phần đã stage được giữ lại. File untracked không thể bỏ ở đây.") }
        .alert("Amend commit mới nhất?", isPresented: $confirmAmend) {
            Button("Hủy", role: .cancel) {}
            Button("Amend commit", role: .destructive) { commit() }
        } message: { Text("Amend ghi đè commit mới nhất của nhánh hiện tại. Tránh amend commit đã chia sẻ với người khác.") }
        .alert("Ẩn kho mã khỏi danh sách?", isPresented: $confirmExclude) {
            Button("Hủy", role: .cancel) { repoToExclude = nil }
            Button("Ẩn khỏi danh sách", role: .destructive) {
                if let repo = repoToExclude {
                    model.excludeRepository(repo.path)
                }
                repoToExclude = nil
            }
        } message: {
            Text("Ẩn '\(repoToExclude.map { URL(fileURLWithPath: $0.path).lastPathComponent } ?? "kho này")' khỏi danh sách đã quét?\n\nThao tác này chỉ ẩn kho trong trang Git. Không có file hay lịch sử Git nào bị xóa khỏi máy.")
        }
        .sheet(item: $activeSheet) { sheet in
            Group { switch sheet {
            case .pull: pullSheet
            case .push: pushSheet
            case .fetch: fetchSheet
            case .branch: branchSheet
            case .merge: mergeSheet
            case .stash: stashSheet
            case .checkoutRemote(let rb): checkoutRemoteSheet(rb)
            case .createPR: createPRSheet
            } }
            .buttonStyle(.quiet).foregroundStyle(AppPalette.ink).background(AppPalette.canvas)
        }
        .sheet(item: $model.authErrorDetails) { authError in
            gitAuthSheet(authError).buttonStyle(.quiet).foregroundStyle(AppPalette.ink).background(AppPalette.canvas)
        }
        .alert("Đã tạo Pull Request thành công!", isPresented: $showingPRSuccessAlert) {
            if let urlStr = createdPRUrl, let url = URL(string: urlStr) {
                Button("Mở PR trên Bitbucket") {
                    NSWorkspace.shared.open(url)
                }
            }
            Button("Đóng", role: .cancel) {}
        } message: {
            Text("Pull Request \(createdPRNumber ?? "") đã được tạo trực tiếp qua Bitbucket API thành công!\n\nĐường dẫn:\n\(createdPRUrl ?? "")\n\n(Đã tự động sao chép link vào Clipboard)")
        }
        .onAppear {
            if model.selectedPath != nil && !model.busy {
                model.refresh()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if model.selectedPath != nil && !model.busy {
                model.refresh()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            if model.selectedPath != nil && !model.busy {
                model.refresh()
            }
        }
        .onChange(of: mode) {
            if mode == 0 && model.selectedPath != nil && !model.busy {
                model.refresh()
            }
        }
        .onChange(of: model.snapshot?.repository.path) {
            selectedUnstagedPaths.removeAll()
        }
    }

    private func toBrowser() { withAnimation(reduceMotion ? nil : Motion.fade) { model.showBrowser() } }

    private var navigationTabBar: some View {
        HStack(spacing: Space.xs) {
            Button { toBrowser() } label: {
                HStack(spacing: 6) {
                    Text("Kho mã").font(GPType.control)
                    Text("\(model.repositories.count)").font(GPType.meta).monospacedDigit().foregroundStyle(AppPalette.inkMuted)
                }
                .padding(.horizontal, 10).frame(height: 28)
                .gitRow(selected: model.viewMode == .repositoryBrowser)
            }
            .buttonStyle(.plain)
            .help("Xem các kho mã đã tìm thấy")
            .accessibilityAddTraits(model.viewMode == .repositoryBrowser ? .isSelected : [])

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.xs) {
                    ForEach(model.openTabs, id: \.self) { path in repositoryTab(path) }
                    // Open another repository into a tab
                    IconButton(label: "Mở kho mã khác trong tab mới", symbol: "plus") { toBrowser() }
                }
            }
        }
        .padding(.horizontal, Space.m)
        .frame(height: 40)
    }

    private func repositoryTab(_ path: String) -> some View {
        let repo = model.repositories.first(where: { $0.path == path })
        let repoName = URL(fileURLWithPath: repo?.path ?? path).lastPathComponent
        let isActive = model.viewMode == .workspace && model.selectedPath == path
        let open = {
            withAnimation(reduceMotion ? nil : Motion.fade) {
                model.select(path)
                model.viewMode = .workspace
            }
        }
        return HStack(spacing: 6) {
            if repo?.dirty ?? false {
                Image(systemName: "pencil").font(.system(size: 12, weight: .semibold)).foregroundStyle(AppPalette.amber)
                    .help("Có thay đổi chưa commit").accessibilityLabel("Có thay đổi chưa commit")
            }
            Text(repoName).font(.system(size: 13, weight: isActive ? .semibold : .medium)).lineLimit(1)
            if let branch = repo?.branch {
                Text(branch).font(GPType.mono).foregroundStyle(AppPalette.inkMuted).lineLimit(1)
            }
            Button { withAnimation(reduceMotion ? nil : Motion.fade) { model.closeTab(path) } } label: {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(AppPalette.inkMuted)
                    .frame(width: 20, height: 20).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Đóng tab \(repoName)").accessibilityLabel("Đóng tab \(repoName)")
        }
        .padding(.leading, 10).padding(.trailing, Space.xs).frame(height: 28)
        .gitRow(selected: isActive)
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, open)
    }

    private var repositoryBrowserView: some View {
        let filtered = model.repositories.filter {
            search.isEmpty ||
            $0.path.localizedCaseInsensitiveContains(search) ||
            $0.branch.localizedCaseInsensitiveContains(search)
        }
        return VStack(spacing: 0) {
            if !model.repositories.isEmpty || !model.excludedPaths.isEmpty {
                FilterBar {
                    SearchInput(label: "Lọc kho mã", prompt: "Lọc theo tên hoặc nhánh", text: $search).frame(width: 260)
                    if let root = model.root {
                        Text(root.path).font(GPType.meta).foregroundStyle(AppPalette.inkMuted).lineLimit(1).truncationMode(.middle)
                            .frame(maxWidth: 260, alignment: .leading).help(root.path)
                    }
                } tools: {
                    if !model.excludedPaths.isEmpty {
                        Button("Khôi phục \(model.excludedPaths.count) kho đã ẩn") { model.restoreExcludedRepositories() }
                    }
                    IconButton(label: "Quét lại thư mục đang mở", symbol: "arrow.clockwise") { if let root = model.root { model.scan(root) } }
                        .disabled(model.root == nil)
                    if !model.repositories.isEmpty { chooseFolderButton }
                }
                Hairline()
            }
            if model.repositories.isEmpty {
                EmptyState(symbol: "folder.badge.plus", title: "Chưa có kho mã",
                           message: "Chọn một thư mục để tìm cả kho lồng nhau, hoặc chọn nhiều thư mục để thêm từng kho.") {
                    chooseFolderButton
                }
                .padding(.top, 72)
                Spacer(minLength: 0)
            } else if filtered.isEmpty {
                EmptyState(symbol: "magnifyingglass", title: "Không có kho nào khớp “\(search)”", message: "Thử tên khác hoặc xóa bộ lọc.") {
                    Button("Xóa bộ lọc") { search = "" }
                }
                .padding(.top, 72)
                Spacer(minLength: 0)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(filtered) { repo in
                            repoBrowserRow(repo)
                            if repo.id != filtered.last?.id { RowDivider(inset: 52) }
                        }
                    }
                    .padding(.horizontal, Space.m).padding(.vertical, Space.s)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var chooseFolderButton: some View {
        Button { model.chooseFolder() } label: { Label("Chọn thư mục…", systemImage: "folder.badge.plus") }
            .buttonStyle(.primaryAction)
            .help("Chọn một thư mục để quét mọi kho lồng nhau, hoặc chọn nhiều thư mục để thêm thẳng từng kho Git")
    }

    private func aheadBehind(_ repo: GitRepository) -> some View {
        HStack(spacing: Space.s) {
            if repo.ahead > 0 {
                Text("↑\(repo.ahead)").foregroundStyle(AppPalette.mint).help("\(repo.ahead) commit chưa push")
                    .accessibilityLabel("\(repo.ahead) commit chưa push")
            }
            if repo.behind > 0 {
                Text("↓\(repo.behind)").foregroundStyle(AppPalette.amber).help("\(repo.behind) commit chưa pull")
                    .accessibilityLabel("\(repo.behind) commit chưa pull")
            }
        }
        .font(.system(size: 12, weight: .semibold)).monospacedDigit()
    }

    private func repoBrowserRow(_ repo: GitRepository) -> some View {
        let repoName = URL(fileURLWithPath: repo.path).lastPathComponent
        let isTabOpen = model.openTabs.contains(repo.path)
        let open = { withAnimation(reduceMotion ? nil : Motion.fade) { model.openTab(repo.path) } }

        return HStack(spacing: Space.m) {
            IconTile(symbol: "folder.fill")
            ShareColumns(shares: [46, 28, 26], spacing: Space.l) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    HStack(spacing: Space.s) {
                        Text(repoName).font(GPType.row).lineLimit(1)
                        if isTabOpen { Text("đang mở").font(GPType.meta).foregroundStyle(AppPalette.blue) }
                    }
                    Text(repo.summary.isEmpty ? relative(repo.path) : "\(relative(repo.path)) · \(repo.summary)")
                        .font(GPType.meta).foregroundStyle(AppPalette.inkMuted).lineLimit(1).truncationMode(.middle)
                        .help(repo.path)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Label(repo.branch, systemImage: "arrow.triangle.branch")
                    .font(GPType.mono).lineLimit(1).truncationMode(.middle).help(repo.branch)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: Space.m) {
                    StateLabel(repo.dirty ? "Có thay đổi" : "Sạch", tone: repo.dirty ? .warning : .success,
                               symbol: repo.dirty ? "pencil" : "checkmark")
                    aheadBehind(repo)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: Space.xxs) {
                Button("Mở", action: open).buttonStyle(.quiet).controlSize(.small).help("Mở kho trong tab").padding(.trailing, Space.xs)
                IconButton(label: "Hiện trong Finder", symbol: "folder") {
                    NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: repo.path)
                }
                IconButton(label: "Mở Terminal", symbol: "terminal") {
                    let process = Process()
                    process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
                    process.arguments = ["-a", "Terminal", repo.path]
                    try? process.run()
                }
                IconButton(label: "Ẩn khỏi danh sách", symbol: "eye.slash") {
                    repoToExclude = repo
                    confirmExclude = true
                }
            }
        }
        .padding(.horizontal, Space.s)
        .frame(minHeight: 56)
        .gitRow(selected: false, radius: Radius.selection)
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: open)
    }

    private var workspaceView: some View {
        VStack(spacing: 0) {
            toolbar
            Hairline()
            HSplitView {
                if !isRepoListCollapsed && !isDiffMaximized {
                    repositoryList
                        .frame(minWidth: 200, idealWidth: 240, maxWidth: 340, maxHeight: .infinity)
                }
                if !isDiffMaximized {
                    centerPanel
                        .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
                }
                if !isDiffCollapsed || isDiffMaximized {
                    diffView
                        .frame(minWidth: 280, idealWidth: 460, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var toolbar: some View {
        HStack(spacing: Space.xs) {
            paneToggle("sidebar.left", on: !isRepoListCollapsed, label: isRepoListCollapsed ? "Hiện cột nhánh (⌘1)" : "Ẩn cột nhánh (⌘1)") {
                if isDiffMaximized { isDiffMaximized = false }
                isRepoListCollapsed.toggle()
            }
            .keyboardShortcut("1", modifiers: .command)
            IconButton(label: "Chọn thư mục khác", symbol: "folder.badge.plus") { model.chooseFolder() }
            Divider().frame(height: 18).padding(.horizontal, Space.xs)

            // Names beside the symbols when they fit, symbols alone otherwise.
            ViewThatFits(in: .horizontal) {
                gitActions(compact: false)
                ScrollView(.horizontal, showsIndicators: false) { gitActions(compact: true) }
            }
            Spacer(minLength: Space.s)

            HStack(spacing: Space.xxs) {
                if let snapshot = model.snapshot {
                    repositoryBranchMenu(snapshot).padding(.trailing, Space.xs)
                }
                Group {
                    IconButton(label: "Mở kho trên web", symbol: "globe") { viewRemote() }
                    IconButton(label: "Hiện kho trong Finder", symbol: "folder") { showInFinder() }
                    IconButton(label: "Mở Terminal tại kho", symbol: "terminal") { openTerminal() }
                    IconButton(label: "Tải lại trạng thái kho", symbol: "arrow.clockwise") { model.refresh() }
                }
                .disabled(model.selectedPath == nil)
                paneToggle("sidebar.right", on: !isDiffCollapsed, label: "Hiện hoặc ẩn khung Diff (⌘3)") {
                    if isDiffMaximized { isDiffMaximized = false }
                    isDiffCollapsed.toggle()
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(1)
        }
        .padding(.horizontal, Space.m)
        .frame(height: 44)
    }

    private func paneToggle(_ symbol: String, on: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button { withAnimation(reduceMotion ? nil : Motion.sidebar, action) } label: {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium))
                .foregroundStyle(on ? AppPalette.blue : AppPalette.inkMuted)
                .frame(width: 30, height: 30)
                .gitRow(selected: on)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label).accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func gitActions(compact: Bool) -> some View {
            // Primary Git Action Group (SourceTree Style)
            let stagedCount = model.snapshot?.changes.filter { $0.staged }.count ?? 0
            let behindCount = model.snapshot?.repository.behind ?? 0
            let aheadCount = model.snapshot?.repository.ahead ?? 0

            return Group {
                HStack(spacing: Space.xxs) {
                    // Commit
                    Button {
                        mode = 0
                    } label: {
                        GitToolLabel(label: "Commit", icon: "plus.circle", count: stagedCount, compact: compact)
                    }
                    .buttonStyle(RowButtonStyle(radius: Radius.control))
                    .disabled(model.selectedPath == nil)
                    .help("Xem và commit các thay đổi đã stage")

                    // Pull - opens SourceTree Pull Dialog
                    Button {
                        pullBranch = model.snapshot?.repository.branch ?? "main"
                        pullRemote = model.snapshot?.remotes.first ?? "origin"
                        activeSheet = .pull
                    } label: {
                        GitToolLabel(label: "Pull", icon: "arrow.down.circle", count: behindCount, danger: true, compact: compact)
                    }
                    .buttonStyle(RowButtonStyle(radius: Radius.control))
                    .disabled(model.selectedPath == nil)
                    .help("Pull commit từ remote")

                    // Push - opens SourceTree Push Dialog
                    Button {
                        pushRemote = model.snapshot?.remotes.first ?? "origin"
                        activeSheet = .push
                    } label: {
                        GitToolLabel(label: "Push", icon: "arrow.up.circle", count: aheadCount, compact: compact)
                    }
                    .buttonStyle(RowButtonStyle(radius: Radius.control))
                    .disabled(model.selectedPath == nil)
                    .help("Push commit local lên remote")

                    // Fetch - opens SourceTree Fetch Dialog
                    Button {
                        activeSheet = .fetch
                    } label: {
                        GitToolLabel(label: "Fetch", icon: "arrow.down.circle.dotted", compact: compact)
                    }
                    .buttonStyle(RowButtonStyle(radius: Radius.control))
                    .disabled(model.selectedPath == nil)
                    .help("Fetch thay đổi từ remote")

                    // Branch - opens SourceTree Branch Dialog
                    Button {
                        branchNameInput = ""
                        let current = model.snapshot?.repository.branch ?? ""
                        checkoutTargetBranch = (model.snapshot?.branches ?? []).first(where: { $0 != current }) ?? current
                        activeSheet = .branch
                    } label: {
                        GitToolLabel(label: "Branch", icon: "arrow.triangle.branch", compact: compact)
                    }
                    .buttonStyle(RowButtonStyle(radius: Radius.control))
                    .disabled(model.selectedPath == nil)
                    .help("Tạo và checkout nhánh")

                    // Merge - opens SourceTree Merge Dialog
                    Button {
                        let current = model.snapshot?.repository.branch ?? ""
                        mergeTargetBranch = (model.snapshot?.branches ?? []).first(where: { $0 != current }) ?? ""
                        activeSheet = .merge
                    } label: {
                        GitToolLabel(label: "Merge", icon: "arrow.triangle.merge", compact: compact)
                    }
                    .buttonStyle(RowButtonStyle(radius: Radius.control))
                    .disabled(model.selectedPath == nil)
                    .help("Merge nhánh khác vào nhánh hiện tại")

                    // Stash - opens SourceTree Stash Dialog
                    Button {
                        stashMessageInput = ""
                        activeSheet = .stash
                    } label: {
                        GitToolLabel(label: "Stash", icon: "archivebox", compact: compact)
                    }
                    .buttonStyle(RowButtonStyle(radius: Radius.control))
                    .disabled(model.selectedPath == nil)
                    .help("Quản lý stash")

                    // Tạo PR (Create Pull Request to dev, qc, uat directly via Bitbucket API)
                    Menu {
                        Section("Tạo PR trực tiếp vào:") {
                            Button {
                                executeCreatePR(targetBranch: "dev")
                            } label: {
                                Label("Tạo PR vào 'dev' (Development)", systemImage: "plus.circle.fill")
                            }
                            Button {
                                executeCreatePR(targetBranch: "qc")
                            } label: {
                                Label("Tạo PR vào 'qc' (Testing/QA)", systemImage: "plus.circle.fill")
                            }
                            Button {
                                executeCreatePR(targetBranch: "uat")
                            } label: {
                                Label("Tạo PR vào 'uat' (Staging/UAT)", systemImage: "plus.circle.fill")
                            }
                        }
                        Divider()
                        Button {
                            openCreatePRDialog(defaultTarget: "dev")
                        } label: {
                            Label("Tùy chỉnh tiêu đề & nhánh khác…", systemImage: "slider.horizontal.3")
                        }
                    } label: {
                        GitToolLabel(label: isCreatingPR ? "Đang tạo…" : "Tạo PR", icon: isCreatingPR ? "arrow.triangle.2.circlepath" : "arrow.triangle.pull", compact: compact)
                    } primaryAction: {
                        openCreatePRDialog(defaultTarget: "dev")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .disabled(model.selectedPath == nil || isCreatingPR)
                    .help("Tạo Pull Request trực tiếp qua Bitbucket API vào dev, qc hoặc uat")
                }
                .padding(.vertical, 2)
            }

    }

    // MARK: - SourceTree Dialog Sheets

    private var pullSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            GitSheetHeader(symbol: "arrow.down.circle", title: "Pull từ remote", detail: "Lấy và gộp commit vào nhánh hiện tại '\(model.snapshot?.repository.branch ?? "")'")

            Hairline()

            VStack(alignment: .leading, spacing: 10) {
                Text("Remote")
                    .font(.system(size: 12, weight: .semibold))
                Picker("", selection: $pullRemote) {
                    if let remotes = model.snapshot?.remotes, !remotes.isEmpty {
                        ForEach(remotes, id: \.self) { r in Text(r).tag(r) }
                    } else {
                        Text("origin").tag("origin")
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)

                Text("Nhánh remote")
                    .font(.system(size: 12, weight: .semibold))

                let current = model.snapshot?.repository.branch ?? "main"
                let candidates: [String] = (model.snapshot?.remoteBranches ?? []).compactMap { rb in
                    let prefix = "\(pullRemote)/"
                    let clean = rb.hasPrefix(prefix) ? String(rb.dropFirst(prefix.count)) : rb
                    return clean.isEmpty ? nil : clean
                }

                Picker("", selection: $pullBranch) {
                    Text("\(current) (nhánh hiện tại)").tag(current)
                    ForEach(candidates.filter { $0 != current }, id: \.self) { b in
                        Text(b).tag(b)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)

                Toggle("Rebase thay vì merge (--rebase)", isOn: $pullRebase)
                    .font(GPType.meta)
            }

            Hairline()

            HStack {
                Spacer()
                Button("Hủy") { activeSheet = nil }
                    .keyboardShortcut(.cancelAction)

                Button("Pull") {
                    let remote = pullRemote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "origin" : pullRemote
                    let branch = pullBranch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? (model.snapshot?.repository.branch ?? "main") : pullBranch
                    var args = ["pull", remote, branch]
                    if pullRebase { args.append("--rebase") }
                    model.perform(args)
                    activeSheet = nil
                }
                .buttonStyle(.primaryAction)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(minWidth: 420, minHeight: 270)
        .onAppear {
            if let cur = model.snapshot?.repository.branch {
                pullBranch = cur
            }
            if let firstRemote = model.snapshot?.remotes.first {
                pullRemote = firstRemote
            }
        }
    }

    private func gitAuthSheet(_ auth: GitAuthError) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(AppPalette.warningWash).frame(width: 44, height: 44)
                    Image(systemName: "key.fill").font(.system(size: 22)).foregroundStyle(AppPalette.amber)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Xác thực Git Bitbucket").font(GPType.inspector)
                    Text("Git cần App Password để push / pull với \(auth.host)")
                        .font(GPType.meta).foregroundStyle(AppPalette.inkMuted)
                }
                Spacer()
            }

            Hairline()

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Tài khoản Bitbucket:")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 140, alignment: .leading)
                    Text(auth.username)
                        .font(GPType.mono.weight(.semibold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(AppPalette.subtleFill, in: RoundedRectangle(cornerRadius: Radius.control))
                }

                HStack {
                    Text("App Password:")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 140, alignment: .leading)
                    TextInput(label: "App Password", prompt: "Nhập Bitbucket App Password...", secure: true, text: $inputAuthPassword)
                }

                Toggle("Lưu mật khẩu vào macOS Keychain (Tự động đăng nhập lần sau)", isOn: $rememberAuthInKeychain)
                    .font(GPType.meta)
                    .toggleStyle(.checkbox)
                    .padding(.top, 4)
            }
            .padding(14)
            .background(AppPalette.surface, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(AppPalette.hairline, lineWidth: 1))

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Image(systemName: "info.circle.fill").foregroundStyle(AppPalette.blue)
                    Text("Lưu ý về mật khẩu Bitbucket Git:").font(.system(size: 12, weight: .semibold))
                }
                Text("Bitbucket Cloud yêu cầu sử dụng **App Password** thay cho mật khẩu đăng nhập thông thường khi làm việc với Git qua HTTPS.")
                    .font(GPType.meta).foregroundStyle(AppPalette.inkMuted)

                if let url = URL(string: "https://bitbucket.org/account/settings/app-passwords/") {
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        HStack(spacing: 4) {
                            Text("Tạo App Password trên Bitbucket (Quyền Repositories Read/Write)")
                            Image(systemName: "arrow.up.right.square")
                        }
                        .font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(AppPalette.blue)
                    .padding(.top, 2)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppPalette.subtleFill, in: RoundedRectangle(cornerRadius: Radius.control))

            Hairline()

            HStack {
                Button("Hủy") {
                    model.authErrorDetails = nil
                    inputAuthPassword = ""
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button {
                    let pwd = inputAuthPassword.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !pwd.isEmpty else { return }
                    model.saveAndRetryWithCredentials(authError: auth, password: pwd, saveToKeychain: rememberAuthInKeychain)
                    inputAuthPassword = ""
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up.circle.fill")
                        Text("Lưu & Push ngay")
                            .fontWeight(.semibold)
                    }
                }
                .buttonStyle(.primaryAction)
                .keyboardShortcut(.defaultAction)
                .disabled(inputAuthPassword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 500)
    }

    private var pushSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            GitSheetHeader(symbol: "arrow.up.circle", title: "Push lên remote", detail: "Đẩy commit local lên nhánh tracking trên remote")

            Hairline()

            VStack(alignment: .leading, spacing: 10) {
                Text("Remote")
                    .font(.system(size: 12, weight: .semibold))
                Picker("", selection: $pushRemote) {
                    if let remotes = model.snapshot?.remotes, !remotes.isEmpty {
                        ForEach(remotes, id: \.self) { r in Text(r).tag(r) }
                    } else {
                        Text("origin").tag("origin")
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)

                Text("Nhánh local và remote")
                    .font(.system(size: 12, weight: .semibold))
                let current = model.snapshot?.repository.branch ?? "main"
                HStack {
                    Text(current)
                        .font(GPType.mono)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(AppPalette.subtleFill, in: RoundedRectangle(cornerRadius: Radius.control))
                    Image(systemName: "arrow.right")
                        .font(GPType.meta)
                        .foregroundStyle(AppPalette.inkMuted)
                    Text("\(pushRemote)/\(current)")
                        .font(GPType.mono)
                        .foregroundStyle(AppPalette.inkMuted)
                }

                Toggle("Force push (--force-with-lease)", isOn: $pushForce)
                    .font(GPType.meta)
                Toggle("Push mọi tag (--tags)", isOn: $pushTags)
                    .font(GPType.meta)
            }

            Hairline()

            HStack {
                Spacer()
                Button("Hủy") { activeSheet = nil }
                    .keyboardShortcut(.cancelAction)

                Button("Push") {
                    let remote = pushRemote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "origin" : pushRemote
                    let branch = model.snapshot?.repository.branch ?? "main"
                    var args = ["push", remote, branch]
                    if pushForce { args.append("--force-with-lease") }
                    if pushTags { args.append("--tags") }
                    model.perform(args)
                    activeSheet = nil
                }
                .buttonStyle(.primaryAction)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(minWidth: 420, minHeight: 270)
        .onAppear {
            if let firstRemote = model.snapshot?.remotes.first {
                pushRemote = firstRemote
            }
        }
    }

    private var fetchSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            GitSheetHeader(symbol: "arrow.down.circle.dotted", title: "Fetch từ remote", detail: "Tải tham chiếu và commit từ remote, chưa merge")

            Hairline()

            VStack(alignment: .leading, spacing: 10) {
                Toggle("Fetch từ mọi remote", isOn: $fetchAllRemotes)
                    .font(.system(size: 12, weight: .semibold))

                if !fetchAllRemotes {
                    Text("Chọn remote")
                        .font(.system(size: 12, weight: .semibold))
                    Picker("", selection: $fetchRemote) {
                        if let remotes = model.snapshot?.remotes, !remotes.isEmpty {
                            ForEach(remotes, id: \.self) { r in Text(r).tag(r) }
                        } else {
                            Text("origin").tag("origin")
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                }

                Toggle("Bỏ nhánh tracking không còn trên remote (--prune)", isOn: $fetchPrune)
                    .font(GPType.meta)
                Toggle("Fetch mọi tag (--tags)", isOn: $fetchTags)
                    .font(GPType.meta)
            }

            Hairline()

            HStack {
                Spacer()
                Button("Hủy") { activeSheet = nil }
                    .keyboardShortcut(.cancelAction)

                Button("Fetch") {
                    var args = ["fetch"]
                    if fetchAllRemotes {
                        args.append("--all")
                    } else {
                        args.append(fetchRemote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "origin" : fetchRemote)
                    }
                    if fetchPrune { args.append("--prune") }
                    if fetchTags { args.append("--tags") }
                    model.perform(args)
                    activeSheet = nil
                }
                .buttonStyle(.primaryAction)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(minWidth: 420, minHeight: 260)
    }

    private var branchSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            GitSheetHeader(symbol: "arrow.triangle.branch", title: "Nhánh", detail: "Nhánh hiện tại: '\(model.snapshot?.repository.branch ?? "")'")

            Picker("", selection: $branchTab) {
                Text("Tạo nhánh").tag(0)
                Text("Checkout nhánh").tag(1)
            }
            .pickerStyle(.segmented)

            Hairline()

            if branchTab == 0 {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Tên nhánh mới")
                        .font(.system(size: 12, weight: .semibold))
                    TextInput(label: "Tên nhánh mới", prompt: "feature/ten-moi", text: $branchNameInput)

                    Toggle("Checkout ngay nhánh mới", isOn: $checkoutNewImmediately)
                        .font(GPType.meta)
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Nhánh cần checkout")
                        .font(.system(size: 12, weight: .semibold))
                    let allBranches = model.snapshot?.branches ?? []
                    Picker("", selection: $checkoutTargetBranch) {
                        ForEach(allBranches, id: \.self) { b in
                            Text(b).tag(b)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                }
            }

            Hairline()

            HStack {
                Spacer()
                Button("Hủy") { activeSheet = nil }
                    .keyboardShortcut(.cancelAction)

                if branchTab == 0 {
                    Button("Tạo nhánh") {
                        let trimmed = branchNameInput.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty && !trimmed.hasPrefix("-") else { return }
                        var args = ["branch", trimmed]
                        if checkoutNewImmediately {
                            args = ["checkout", "-b", trimmed]
                        }
                        model.perform(args)
                        branchNameInput = ""
                        activeSheet = nil
                    }
                    .buttonStyle(.primaryAction)
                    .disabled(branchNameInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .keyboardShortcut(.defaultAction)
                } else {
                    Button("Checkout") {
                        guard !checkoutTargetBranch.isEmpty else { return }
                        model.perform(["checkout", checkoutTargetBranch])
                        activeSheet = nil
                    }
                    .buttonStyle(.primaryAction)
                    .disabled(checkoutTargetBranch.isEmpty || checkoutTargetBranch == model.snapshot?.repository.branch)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(20)
        .frame(minWidth: 420, minHeight: 270)
        .onAppear {
            let current = model.snapshot?.repository.branch ?? ""
            if let firstOther = (model.snapshot?.branches ?? []).first(where: { $0 != current }) {
                checkoutTargetBranch = firstOther
            }
        }
    }

    private var mergeSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            GitSheetHeader(symbol: "arrow.triangle.merge", title: "Merge nhánh", detail: "Gộp commit vào nhánh hiện tại '\(model.snapshot?.repository.branch ?? "")'")

            Hairline()

            VStack(alignment: .leading, spacing: 10) {
                let current = model.snapshot?.repository.branch ?? ""
                let otherBranches = (model.snapshot?.branches ?? []).filter { $0 != current }

                Text("Nhánh cần merge")
                    .font(.system(size: 12, weight: .semibold))

                if otherBranches.isEmpty {
                    Text("Không có nhánh nào khác để merge.")
                        .font(GPType.meta)
                        .foregroundStyle(AppPalette.inkMuted)
                } else {
                    Picker("", selection: $mergeTargetBranch) {
                        ForEach(otherBranches, id: \.self) { b in
                            Text(b).tag(b)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                }

                Toggle("Luôn tạo merge commit (--no-ff)", isOn: $mergeNoFf)
                    .font(GPType.meta)
            }

            Hairline()

            HStack {
                Spacer()
                Button("Hủy") { activeSheet = nil }
                    .keyboardShortcut(.cancelAction)

                Button("Merge") {
                    guard !mergeTargetBranch.isEmpty else { return }
                    var args = ["merge", mergeTargetBranch]
                    if mergeNoFf { args.append("--no-ff") }
                    model.perform(args)
                    activeSheet = nil
                }
                .buttonStyle(.primaryAction)
                .disabled(mergeTargetBranch.isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(minWidth: 420, minHeight: 250)
        .onAppear {
            let current = model.snapshot?.repository.branch ?? ""
            if let firstOther = (model.snapshot?.branches ?? []).first(where: { $0 != current }) {
                mergeTargetBranch = firstOther
            }
        }
    }

    private var stashSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            GitSheetHeader(symbol: "archivebox", title: "Stash", detail: "Cất tạm các thay đổi trong working copy")

            Hairline()

            VStack(alignment: .leading, spacing: 10) {
                Text("Mô tả stash (tùy chọn)")
                    .font(.system(size: 12, weight: .semibold))
                TextInput(label: "Mô tả stash", prompt: "WIP trước khi pull main", text: $stashMessageInput)

                Button {
                    let msg = stashMessageInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    model.perform(["stash", "push", "-u", "-m", msg.isEmpty ? "Git Manager stash" : msg])
                    stashMessageInput = ""
                    activeSheet = nil
                } label: {
                    Label("Stash thay đổi", systemImage: "archivebox")
                }
                .buttonStyle(.primaryAction)
                .disabled(model.snapshot?.changes.isEmpty == true)

                Hairline()

                Text("Stash đã lưu")
                    .font(.system(size: 12, weight: .semibold))
                if let stashes = model.snapshot?.stashes, !stashes.isEmpty {
                    ScrollView {
                        VStack(spacing: 6) {
                            ForEach(stashes, id: \.self) { s in
                                HStack(spacing: 8) {
                                    Text(s)
                                        .font(GPType.mono)
                                        .lineLimit(1)
                                    Spacer()
                                    Button("Apply") {
                                        let idx = String(s.prefix(while: { $0 != ":" }))
                                        model.perform(["stash", "apply", idx])
                                        activeSheet = nil
                                    }
                                    .buttonStyle(.quiet)
                                    .controlSize(.small)
                                    .help("Áp dụng thay đổi, giữ stash trong danh sách")

                                    Button("Pop") {
                                        let idx = String(s.prefix(while: { $0 != ":" }))
                                        model.perform(["stash", "pop", idx])
                                        activeSheet = nil
                                    }
                                    .buttonStyle(.primaryAction)
                                    .controlSize(.small)
                                    .help("Áp dụng thay đổi rồi xóa stash này")

                                    Button {
                                        let idx = String(s.prefix(while: { $0 != ":" }))
                                        model.perform(["stash", "drop", idx])
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(GPType.meta)
                                            .foregroundStyle(AppPalette.inkMuted)
                                    }
                                    .buttonStyle(.plain)
                                    .help("Xóa stash này")
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(AppPalette.subtleFill, in: RoundedRectangle(cornerRadius: Radius.control))
                            }
                        }
                    }
                    .frame(maxHeight: 120)
                } else {
                    Text("Chưa có stash nào.")
                        .font(GPType.meta)
                        .foregroundStyle(AppPalette.inkMuted)
                }
            }

            Hairline()

            HStack {
                Spacer()
                Button("Đóng") { activeSheet = nil }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(minWidth: 440, minHeight: 310)
    }

    private func checkoutRemoteSheet(_ remoteBranch: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            GitSheetHeader(symbol: "arrow.triangle.branch", title: "Checkout nhánh remote", detail: "Tạo nhánh local theo dõi '\(remoteBranch)' rồi pull code mới nhất")

            Hairline()

            VStack(alignment: .leading, spacing: 10) {
                Text("Nhánh remote cần checkout")
                    .font(.system(size: 12, weight: .semibold))
                Text(remoteBranch)
                    .font(.system(size: 12, design: .monospaced))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppPalette.subtleFill, in: RoundedRectangle(cornerRadius: Radius.control))

                Text("Tên nhánh local")
                    .font(.system(size: 12, weight: .semibold))
                TextInput(label: "Tên nhánh local", text: $checkoutRemoteLocalName)
                    .font(.system(size: 12, design: .monospaced))

                Toggle("Theo dõi nhánh remote (--track)", isOn: $checkoutRemoteTrack)
                    .font(GPType.meta)

                Toggle("Pull thay đổi mới nhất sau khi checkout", isOn: $checkoutRemotePull)
                    .font(GPType.meta)
            }

            Hairline()

            HStack {
                Spacer()
                Button("Hủy") { activeSheet = nil }
                    .keyboardShortcut(.cancelAction)

                Button("Checkout & Pull") {
                    executeCheckoutAndPull(remoteBranch: remoteBranch)
                    activeSheet = nil
                }
                .buttonStyle(.primaryAction)
                .keyboardShortcut(.defaultAction)
                .disabled(checkoutRemoteLocalName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || checkoutRemoteLocalName.hasPrefix("-"))
            }
        }
        .padding(20)
        .frame(minWidth: 440, minHeight: 310)
    }

    private var createPRSheet: some View {
        let currentBranch = model.snapshot?.repository.branch ?? "main"
        let repoName = model.snapshot.map { URL(fileURLWithPath: $0.repository.path).lastPathComponent } ?? "Repository"

        return VStack(spacing: 0) {
            // Header
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(AppPalette.blue.opacity(0.15)).frame(width: 36, height: 36)
                    Image(systemName: "arrow.triangle.pull")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(AppPalette.blue)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tạo Pull Request")
                        .font(.system(size: 14, weight: .bold))
                    Text("Tạo PR trực tiếp từ nhánh '\(currentBranch)' vào dev, qc hoặc uat")
                        .font(.system(size: 12))
                        .foregroundStyle(AppPalette.inkMuted)
                }
                Spacer()
                Button {
                    activeSheet = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(AppPalette.inkMuted)
                }
                .buttonStyle(.plain)
                .disabled(isCreatingPR)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(AppPalette.surface)

            Hairline()

            // Form Body
            VStack(alignment: .leading, spacing: 14) {
                // Error banner if any
                if !prErrorMessage.isEmpty {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(AppPalette.red)
                            .padding(.top, 2)
                        Text(prErrorMessage)
                            .font(.system(size: 12))
                            .foregroundStyle(AppPalette.red)
                        Spacer()
                    }
                    .padding(10)
                    .background(AppPalette.errorWash, in: RoundedRectangle(cornerRadius: Radius.control))
                }

                // Repository & Source Branch
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Kho mã")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(AppPalette.inkMuted)
                        Text(repoName)
                            .font(.system(size: 12, weight: .bold))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Nhánh nguồn")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(AppPalette.inkMuted)
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.triangle.branch")
                                .font(.system(size: 12))
                                .foregroundStyle(AppPalette.blue)
                            Text(currentBranch)
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundStyle(AppPalette.blue)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(10)
                .background(AppPalette.subtleFill, in: RoundedRectangle(cornerRadius: Radius.control))

                // Target Branch Selection
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Nhánh đích")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(AppPalette.inkMuted)
                        Spacer()
                        Text("Chọn nhanh:")
                            .font(.system(size: 12))
                            .foregroundStyle(AppPalette.inkMuted)
                    }

                    // 3 Quick Pill Buttons
                    HStack(spacing: 8) {
                        prTargetPill(label: "dev", subtitle: "Development", target: "dev")
                        prTargetPill(label: "qc", subtitle: "Testing / QA", target: "qc")
                        prTargetPill(label: "uat", subtitle: "Staging / UAT", target: "uat")
                    }

                    // Custom Branch Input
                    HStack(spacing: 8) {
                        Text("Hoặc nhánh khác:")
                            .font(.system(size: 12))
                            .foregroundStyle(AppPalette.inkMuted)
                        TextInput(label: "Nhánh đích khác", prompt: "dev, qc, uat, main…", text: $prTargetBranch)
                            .font(.system(size: 12, design: .monospaced))
                            .disabled(isCreatingPR)
                    }
                }

                // Title Input
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tiêu đề PR")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppPalette.inkMuted)
                    TextInput(label: "Tiêu đề PR", prompt: "Tiêu đề Pull Request…", text: $prTitle)
                        .font(.system(size: 12))
                        .disabled(isCreatingPR)
                }

                // Description Input
                VStack(alignment: .leading, spacing: 4) {
                    Text("Mô tả PR (tùy chọn)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppPalette.inkMuted)
                    TextInput(label: "Mô tả PR", prompt: "Mô tả tóm tắt nội dung thay đổi…", text: $prDescription)
                        .font(.system(size: 12))
                        .disabled(isCreatingPR)
                }

                // Reviewers Section
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: "person.2.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(AppPalette.blue)
                        Text("Người review")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(AppPalette.inkMuted)

                        if isLoadingReviewers {
                            ProgressView().controlSize(.mini)
                            Text("Đang tải đề xuất...")
                                .font(.system(size: 12))
                                .foregroundStyle(AppPalette.inkMuted)
                        } else if !availableReviewers.isEmpty {
                            Text("(\(selectedReviewerUUIDs.count)/\(availableReviewers.count) đã chọn)")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(selectedReviewerUUIDs.isEmpty ? AppPalette.inkMuted : AppPalette.blue)
                        }

                        Spacer()

                        if !availableReviewers.isEmpty {
                            Button("Chọn tất cả") {
                                selectedReviewerUUIDs = Set(availableReviewers.map { $0.uuid })
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(AppPalette.blue)

                            Text("·").font(GPType.meta).foregroundStyle(AppPalette.inkMuted)

                            Button("Bỏ chọn") {
                                selectedReviewerUUIDs.removeAll()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(AppPalette.inkMuted)
                        }
                    }

                    if availableReviewers.isEmpty && !isLoadingReviewers {
                        Text("Chưa có danh sách reviewer đề xuất từ Bitbucket.")
                            .font(.system(size: 12))
                            .foregroundStyle(AppPalette.inkMuted)
                            .padding(.vertical, 4)
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(availableReviewers) { r in
                                    let isSelected = selectedReviewerUUIDs.contains(r.uuid)
                                    Button {
                                        if isSelected {
                                            selectedReviewerUUIDs.remove(r.uuid)
                                        } else {
                                            selectedReviewerUUIDs.insert(r.uuid)
                                        }
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                                .font(.system(size: 12))
                                                .foregroundStyle(isSelected ? AppPalette.mint : AppPalette.inkMuted)

                                            Text(r.displayName.isEmpty ? r.nickname : r.displayName)
                                                .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                                                .foregroundStyle(isSelected ? AppPalette.ink : AppPalette.inkMuted)
                                        }
                                        .padding(.horizontal, 10).padding(.vertical, 6)
                                        .background(isSelected ? AppPalette.selected : AppPalette.surface, in: RoundedRectangle(cornerRadius: Radius.control))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: Radius.control)
                                                .stroke(isSelected ? AppPalette.blue.opacity(0.4) : AppPalette.hairline, lineWidth: 1)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
                .padding(10)
                .background(AppPalette.surface, in: RoundedRectangle(cornerRadius: Radius.control))
                .overlay(RoundedRectangle(cornerRadius: Radius.control).stroke(AppPalette.hairline, lineWidth: 1))

                // Status info or spinner
                if isCreatingPR {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(prStatusMessage)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(AppPalette.blue)
                        Spacer()
                    }
                    .padding(8)
                    .background(AppPalette.subtleFill, in: RoundedRectangle(cornerRadius: Radius.control))
                }
            }
            .padding(18)

            Spacer()

            Hairline()

            // Footer Actions
            HStack(spacing: 10) {
                Button("Đóng") {
                    activeSheet = nil
                }
                .keyboardShortcut(.cancelAction)
                .disabled(isCreatingPR)

                Button {
                    quickOpenPRWeb(target: prTargetBranch.trimmingCharacters(in: .whitespacesAndNewlines))
                } label: {
                    Label("Mở trang web", systemImage: "arrow.up.right.square")
                }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(AppPalette.blue)
                .disabled(isCreatingPR || prTargetBranch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Spacer()

                Button {
                    executeCreatePR(targetBranch: prTargetBranch, title: prTitle, description: prDescription, reviewerUUIDs: selectedReviewerUUIDs)
                } label: {
                    HStack(spacing: 6) {
                        if isCreatingPR {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "plus.circle.fill")
                        }
                        Text("Tạo PR vào '\(prTargetBranch)'")
                    }
                }
                .buttonStyle(.primaryAction)
                .keyboardShortcut(.defaultAction)
                .disabled(isCreatingPR || prTargetBranch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(AppPalette.surface)
        }
        .frame(minWidth: 500, minHeight: 520)
    }

    private func prTargetPill(label: String, subtitle: String, target: String) -> some View {
        let isSelected = prTargetBranch == target
        return Button {
            prTargetBranch = target
        } label: {
            VStack(spacing: 2) {
                Text(label)
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundStyle(isSelected ? AppPalette.onFill : AppPalette.ink)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(isSelected ? AppPalette.onFill : AppPalette.inkMuted)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(isSelected ? AppPalette.accentFill : AppPalette.subtleFill, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isCreatingPR)
    }

    private func parseWorkspaceAndSlug(remoteUrl: String) -> (String, String)? {
        var raw = remoteUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.hasSuffix(".git") {
            raw = String(raw.dropLast(4))
        }
        if raw.hasPrefix("git@") {
            if let colonIndex = raw.firstIndex(of: ":") {
                raw = String(raw[raw.index(after: colonIndex)...])
            }
        } else if let schemeIndex = raw.range(of: "://") {
            let afterScheme = String(raw[schemeIndex.upperBound...])
            if let firstSlash = afterScheme.firstIndex(of: "/") {
                raw = String(afterScheme[afterScheme.index(after: firstSlash)...])
            }
        }
        let parts = raw.split(separator: "/").map(String.init)
        if parts.count >= 2 {
            return (parts[parts.count - 2], parts[parts.count - 1])
        }
        return nil
    }

    private func applyPRAuth(to req: inout URLRequest, config: PipelineConfig, accounts: [Account], workspace: String, repoSlug: String, sourceBranch: String, destBranch: String) {
        appModel.applyAuth(to: &req, config: config, repo: "\(workspace)/\(repoSlug)")
        if appModel.usesBitbucketSession(config) {
            req.setValue("https://bitbucket.org/\(workspace)/\(repoSlug)/pull-requests/new?source=\(sourceBranch)&dest=\(destBranch)", forHTTPHeaderField: "referer")
        }
    }

    private func executeCreatePR(targetBranch: String, title: String? = nil, description: String? = nil, reviewerUUIDs: Set<String>? = nil) {
        guard !isCreatingPR else { return }
        isCreatingPR = true
        prErrorMessage = ""
        prStatusMessage = "Đang xác định tài khoản để lưu PR…"
        let config = appModel.pipelineConfig
        let originalPath = model.selectedPath
        let originalBranch = model.snapshot?.repository.branch
        Task { @MainActor in
            do {
                let identity = try await appModel.resolvePRIdentity(config: config)
                guard config == appModel.pipelineConfig, originalPath == model.selectedPath,
                      originalBranch == model.snapshot?.repository.branch else {
                    throw PRReadError(message: "Tài khoản, repository hoặc nhánh đã đổi; hãy tạo PR lại")
                }
                executeRegisteredCreatePR(targetBranch: targetBranch, title: title, description: description,
                                          reviewerUUIDs: reviewerUUIDs, config: config, identity: identity)
            } catch {
                isCreatingPR = false
                prErrorMessage = "Chưa tạo PR: không xác định được tài khoản Bitbucket. " + error.localizedDescription
            }
        }
    }

    private func executeRegisteredCreatePR(targetBranch: String, title: String?, description: String?, reviewerUUIDs: Set<String>?, config: PipelineConfig, identity: String) {
        guard let path = model.selectedPath else { isCreatingPR = false; return }
        let currentBranch = model.snapshot?.repository.branch ?? "main"
        let trimmedTarget = targetBranch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTarget.isEmpty else { isCreatingPR = false; return }

        let resolvedTitle: String
        if let t = title?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
            resolvedTitle = t
        } else if let lastCommit = model.snapshot?.commits.first?.message {
            resolvedTitle = lastCommit.components(separatedBy: "\n").first ?? currentBranch
        } else {
            resolvedTitle = currentBranch
        }

        let resolvedDescription = description?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        isCreatingPR = true
        prStatusMessage = "Đang kiểm tra remote origin…"
        prErrorMessage = ""
        createdPRUrl = nil
        createdPRNumber = nil

        let prConfig = config
        let prAPIBase = self.appModel.bitbucketAPIBase(prConfig)
        let prAccounts = self.appModel.accounts

        DispatchQueue.global(qos: .userInitiated).async {
            guard let rawRemote = try? GitProcessService.run(path, ["remote", "get-url", "origin"]).trimmingCharacters(in: .whitespacesAndNewlines),
                  !rawRemote.isEmpty else {
                DispatchQueue.main.async {
                    self.isCreatingPR = false
                    self.prErrorMessage = "Không tìm thấy remote 'origin' trong repository này."
                }
                return
            }

            guard let (workspace, repoSlug) = self.parseWorkspaceAndSlug(remoteUrl: rawRemote) else {
                DispatchQueue.main.async {
                    self.isCreatingPR = false
                    self.prErrorMessage = "Không phân tích được workspace và repository slug từ: \(rawRemote)"
                }
                return
            }

            DispatchQueue.main.async {
                self.prStatusMessage = "Đang push nhánh '\(currentBranch)' lên remote origin…"
            }
            _ = try? GitProcessService.run(path, ["push", "-u", "origin", currentBranch])

            DispatchQueue.main.async {
                self.prStatusMessage = "Đang chuẩn bị reviewers đề xuất…"
            }

            var reviewerUUIDsToAttach = reviewerUUIDs ?? self.selectedReviewerUUIDs
            if reviewerUUIDsToAttach.isEmpty {
                let sema = DispatchSemaphore(value: 0)
                Task {
                    let recommended = await self.fetchRecommendedReviewers(workspace: workspace, repoSlug: repoSlug)
                    reviewerUUIDsToAttach = Set(recommended.map { $0.uuid })
                    sema.signal()
                }
                _ = sema.wait(timeout: .now() + 2.5)
            }

            DispatchQueue.main.async {
                self.prStatusMessage = "Đang gọi Bitbucket API tạo Pull Request vào '\(trimmedTarget)'…"
            }

            let endpoint = "\(prAPIBase)/repositories/\(workspace)/\(repoSlug)/pullrequests/?fields=id,links.html.href"
            guard let url = URL(string: endpoint) else {
                DispatchQueue.main.async {
                    self.isCreatingPR = false
                    self.prErrorMessage = "URL endpoint không hợp lệ: \(endpoint)"
                }
                return
            }

            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json", forHTTPHeaderField: "Accept")

            self.applyPRAuth(to: &req, config: prConfig, accounts: prAccounts, workspace: workspace, repoSlug: repoSlug, sourceBranch: currentBranch, destBranch: trimmedTarget)

            var bodyJson: [String: Any] = [
                "title": resolvedTitle,
                "description": resolvedDescription,
                "source": ["branch": ["name": currentBranch]],
                "destination": ["branch": ["name": trimmedTarget]],
                "close_source_branch": false
            ]

            if !reviewerUUIDsToAttach.isEmpty {
                bodyJson["reviewers"] = reviewerUUIDsToAttach.map { ["uuid": $0] }
            }

            guard let bodyData = try? JSONSerialization.data(withJSONObject: bodyJson) else {
                DispatchQueue.main.async {
                    self.isCreatingPR = false
                    self.prErrorMessage = "Không thể mã hóa dữ liệu JSON cho PR."
                }
                return
            }
            req.httpBody = bodyData

            let session = URLSession(configuration: .ephemeral, delegate: SameOriginRedirects(), delegateQueue: nil)
            let task = session.dataTask(with: req) { data, response, error in
                DispatchQueue.main.async {
                    self.isCreatingPR = false
                    if let error = error {
                        self.prErrorMessage = "Lỗi kết nối: \(error.localizedDescription)"
                        return
                    }
                    guard let httpRes = response as? HTTPURLResponse else {
                        self.prErrorMessage = "Không nhận được phản hồi từ Bitbucket."
                        return
                    }

                    if httpRes.statusCode == 201 || httpRes.statusCode == 200 {
                        self.appModel.recordAppCreatedPR(repository: "\(workspace)/\(repoSlug)", config: prConfig, identity: identity, status: httpRes.statusCode, data: data ?? Data(), location: httpRes.value(forHTTPHeaderField: "Location"))
                        var prHref = ""
                        if let data = data,
                           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                           let links = json["links"] as? [String: Any],
                           let html = links["html"] as? [String: Any],
                           let href = html["href"] as? String {
                            prHref = href
                        } else if let loc = httpRes.allHeaderFields["Location"] as? String ?? httpRes.allHeaderFields["location"] as? String {
                            prHref = loc.replacingOccurrences(of: "/!api/2.0/", with: "/").replacingOccurrences(of: "/pullrequests/", with: "/pull-requests/")
                        }

                        if prHref.isEmpty {
                            prHref = "https://bitbucket.org/\(workspace)/\(repoSlug)/pull-requests"
                        }

                        let prNum = prHref.components(separatedBy: "/").last ?? ""
                        let formattedNum = prNum.isEmpty ? "" : "#\(prNum)"

                        self.createdPRUrl = prHref
                        self.createdPRNumber = formattedNum
                        self.showingPRSuccessAlert = true
                        self.activeSheet = nil

                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(prHref, forType: .string)

                        self.appModel.logConsole("🎉 Đã tạo thành công Pull Request \(formattedNum) vào '\(trimmedTarget)' (với \(reviewerUUIDsToAttach.count) reviewers): \(prHref)")
                    } else {
                        let resData = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                        var errDetail = ""
                        if let data = data,
                           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                           let errObj = json["error"] as? [String: Any] {
                            let m = errObj["message"] as? String ?? ""
                            let d = errObj["detail"] as? String ?? ""
                            errDetail = d.isEmpty ? m : "\(m): \(d)"
                        }
                        if errDetail.isEmpty {
                            errDetail = resData.prefix(180).description
                        }
                        self.prErrorMessage = "Bitbucket báo lỗi (HTTP \(httpRes.statusCode)): \(errDetail)"
                        self.appModel.logConsole("❌ Lỗi tạo PR (HTTP \(httpRes.statusCode)): \(errDetail)")
                    }
                }
            }
            task.resume()
        }
    }

    private func fetchRecommendedReviewers(workspace: String, repoSlug: String) async -> [BitbucketReviewer] {
        let prConfig = self.appModel.pipelineConfig
        let prAccounts = self.appModel.accounts

        // 1. Try internal recommended-reviewers endpoint first
        let internalUrlStr = "https://bitbucket.org/!api/internal/repositories/\(workspace)/\(repoSlug)/recommended-reviewers"
        if let url = URL(string: internalUrlStr) {
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            self.applyPRAuth(to: &req, config: prConfig, accounts: prAccounts, workspace: workspace, repoSlug: repoSlug, sourceBranch: "", destBranch: "")
            if let (data, response) = try? await URLSession.shared.data(for: req),
               let http = response as? HTTPURLResponse, http.statusCode >= 200 && http.statusCode < 300,
               let jsonList = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                let reviewers = BitbucketReviewer.parseArray(jsonList)
                if !reviewers.isEmpty {
                    Task { @MainActor in
                        self.appModel.logConsole("👥 [Bitbucket] Đã tải \(reviewers.count) reviewer đề xuất từ recommended-reviewers")
                    }
                    return reviewers
                }
            }
        }

        // 2. Fallback to 2.0 default-reviewers endpoint
        let defaultUrlStr = "https://bitbucket.org/!api/2.0/repositories/\(workspace)/\(repoSlug)/default-reviewers"
        if let url = URL(string: defaultUrlStr) {
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            self.applyPRAuth(to: &req, config: prConfig, accounts: prAccounts, workspace: workspace, repoSlug: repoSlug, sourceBranch: "", destBranch: "")
            if let (data, response) = try? await URLSession.shared.data(for: req),
               let http = response as? HTTPURLResponse, http.statusCode >= 200 && http.statusCode < 300 {
                if let jsonList = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                    let reviewers = BitbucketReviewer.parseArray(jsonList)
                    if !reviewers.isEmpty { return reviewers }
                } else if let jsonDict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let values = jsonDict["values"] as? [[String: Any]] {
                    let reviewers = BitbucketReviewer.parseArray(values)
                    if !reviewers.isEmpty { return reviewers }
                }
            }
        }

        return []
    }

    private func loadRecommendedReviewersForCurrentRepo() {
        guard let path = model.selectedPath,
              let rawRemote = try? GitProcessService.run(path, ["remote", "get-url", "origin"]).trimmingCharacters(in: .whitespacesAndNewlines),
              let (workspace, repoSlug) = parseWorkspaceAndSlug(remoteUrl: rawRemote) else { return }

        isLoadingReviewers = true
        Task {
            let reviewers = await fetchRecommendedReviewers(workspace: workspace, repoSlug: repoSlug)
            await MainActor.run {
                self.availableReviewers = reviewers
                self.selectedReviewerUUIDs = Set(reviewers.map { $0.uuid })
                self.isLoadingReviewers = false
            }
        }
    }

    private func openCreatePRDialog(defaultTarget: String = "dev") {
        prTargetBranch = defaultTarget
        prErrorMessage = ""
        isCreatingPR = false
        if let lastCommit = model.snapshot?.commits.first?.message {
            let firstLine = lastCommit.components(separatedBy: "\n").first ?? ""
            prTitle = firstLine
        } else {
            prTitle = model.snapshot?.repository.branch ?? ""
        }
        activeSheet = .createPR

        loadRecommendedReviewersForCurrentRepo()
    }

    private func quickOpenPRWeb(target: String) {
        if let url = getBitbucketPRUrl(targetBranch: target) {
            NSWorkspace.shared.open(url)
        }
    }

    private func getBitbucketPRUrl(targetBranch: String) -> URL? {
        guard let path = model.selectedPath,
              let currentBranch = model.snapshot?.repository.branch,
              let raw = try? GitProcessService.run(path, ["remote", "get-url", "origin"]).trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }

        var web = raw
        if web.hasPrefix("git@") {
            web = web.replacingOccurrences(of: ":", with: "/")
            web = web.replacingOccurrences(of: "git@", with: "https://")
        }
        if web.hasSuffix(".git") {
            web = String(web.dropLast(4))
        }
        if let atIndex = web.range(of: "@"), let schemeIndex = web.range(of: "://") {
            if atIndex.lowerBound > schemeIndex.upperBound {
                web = "https://" + String(web[atIndex.upperBound...])
            }
        }

        guard let encodedSource = currentBranch.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let encodedDest = targetBranch.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return nil }

        if web.contains("bitbucket.org") {
            return URL(string: "\(web)/pull-requests/new?source=\(encodedSource)&dest=\(encodedDest)")
        } else if web.contains("github.com") {
            return URL(string: "\(web)/compare/\(encodedDest)...\(encodedSource)?expand=1")
        } else {
            return URL(string: "\(web)/pull-requests?create&sourceBranch=\(encodedSource)&targetBranch=\(encodedDest)")
        }
    }

    private func startCheckoutRemote(_ remoteBranch: String, snapshot: GitSnapshot) {
        let localCandidate: String
        if let slashIndex = remoteBranch.firstIndex(of: "/") {
            localCandidate = String(remoteBranch[remoteBranch.index(after: slashIndex)...])
        } else {
            localCandidate = remoteBranch
        }
        checkoutRemoteTarget = remoteBranch
        checkoutRemoteLocalName = localCandidate
        checkoutRemoteTrack = true
        checkoutRemotePull = true
        activeSheet = .checkoutRemote(remoteBranch)
    }

    private func quickCheckoutAndPull(_ remoteBranch: String, snapshot: GitSnapshot) {
        let localCandidate: String
        if let slashIndex = remoteBranch.firstIndex(of: "/") {
            localCandidate = String(remoteBranch[remoteBranch.index(after: slashIndex)...])
        } else {
            localCandidate = remoteBranch
        }
        checkoutRemoteTarget = remoteBranch
        checkoutRemoteLocalName = localCandidate
        checkoutRemoteTrack = true
        checkoutRemotePull = true
        executeCheckoutAndPull(remoteBranch: remoteBranch)
    }

    private func executeCheckoutAndPull(remoteBranch: String) {
        let localName = checkoutRemoteLocalName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !localName.isEmpty, let snapshot = model.snapshot else { return }

        var commands: [[String]] = []
        let exists = snapshot.branches.contains(localName)

        if exists {
            // Local branch already exists, switch to it
            commands.append(["checkout", localName])
        } else {
            // Create local branch tracking remote branch
            if checkoutRemoteTrack {
                commands.append(["checkout", "-b", localName, "--track", remoteBranch])
            } else {
                commands.append(["checkout", "-b", localName, remoteBranch])
            }
        }

        if checkoutRemotePull {
            if let slashIndex = remoteBranch.firstIndex(of: "/") {
                let remoteName = String(remoteBranch[..<slashIndex])
                let remoteBranchName = String(remoteBranch[remoteBranch.index(after: slashIndex)...])
                commands.append(["pull", remoteName, remoteBranchName])
            } else {
                commands.append(["pull"])
            }
        }

        model.performSequence(commands)
    }

    private func checkoutRemoteBranch(_ remoteBranch: String, snapshot: GitSnapshot) {
        let localName: String
        if let slashIndex = remoteBranch.firstIndex(of: "/") {
            localName = String(remoteBranch[remoteBranch.index(after: slashIndex)...])
        } else {
            localName = remoteBranch
        }

        if snapshot.branches.contains(localName) {
            model.perform(["checkout", localName])
        } else {
            model.perform(["checkout", "--track", remoteBranch])
        }
    }

    private func repositoryBranchMenu(_ snapshot: GitSnapshot) -> some View {
        let repoName = URL(fileURLWithPath: snapshot.repository.path).lastPathComponent
        let remoteBranches = snapshot.remoteBranches.filter { !$0.hasSuffix("/HEAD") }

        return Menu {
            Text("Kho mã: \(repoName)")
                .font(.system(size: 12, weight: .semibold))
            Text("Nhánh hiện tại: \(snapshot.repository.branch)")
                .font(GPType.meta)

            Divider()

            Menu("Nhánh local (\(snapshot.branches.count))") {
                ForEach(snapshot.branches, id: \.self) { branch in
                    let isCurrent = branch == snapshot.repository.branch
                    Button {
                        if !isCurrent { model.perform(["checkout", branch]) }
                    } label: {
                        if isCurrent {
                            Label(branch, systemImage: "checkmark")
                        } else {
                            Text(branch)
                        }
                    }
                    .disabled(isCurrent)
                }
            }

            Menu("Nhánh remote (\(remoteBranches.count))") {
                if remoteBranches.isEmpty {
                    Text("Không có nhánh remote")
                } else {
                    ForEach(remoteBranches, id: \.self) { rb in
                        Button {
                            startCheckoutRemote(rb, snapshot: snapshot)
                        } label: {
                            Label(rb, systemImage: "cloud")
                        }
                    }
                }
            }

            Divider()

            Button {
                model.perform(["fetch", "--all", "--prune"])
            } label: {
                Label("Fetch mọi remote", systemImage: "arrow.down.circle")
            }

            Menu("Nhánh mới…") {
                TextField("Tên nhánh mới", text: $branchName)
                Button("Tạo và checkout") {
                    let trimmed = branchName.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty && !trimmed.hasPrefix("-") {
                        model.perform(["checkout", "-b", trimmed])
                        branchName = ""
                    }
                }
                .disabled(branchName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || branchName.hasPrefix("-"))
            }

            Divider()

            Menu("Tạo PR trực tiếp (Bitbucket)…") {
                Button {
                    executeCreatePR(targetBranch: "dev")
                } label: {
                    Label("Tạo PR vào 'dev'", systemImage: "plus.circle.fill")
                }
                Button {
                    executeCreatePR(targetBranch: "qc")
                } label: {
                    Label("Tạo PR vào 'qc'", systemImage: "plus.circle.fill")
                }
                Button {
                    executeCreatePR(targetBranch: "uat")
                } label: {
                    Label("Tạo PR vào 'uat'", systemImage: "plus.circle.fill")
                }
                Divider()
                Button {
                    openCreatePRDialog(defaultTarget: "dev")
                } label: {
                    Label("Tùy chỉnh PR (Mở Dialog)…", systemImage: "slider.horizontal.3")
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.triangle.branch").foregroundStyle(AppPalette.blue)
                Text(snapshot.repository.branch).lineLimit(1).truncationMode(.middle).frame(maxWidth: 180)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(AppPalette.inkMuted)
            }
        }
        .menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden).controlSize(.small).fixedSize()
        .help("Kho mã: \(repoName) | Nhánh: \(snapshot.repository.branch)")
    }

    private func branchMenu(_ snapshot: GitSnapshot) -> some View {
        let remoteBranches = snapshot.remoteBranches.filter { !$0.hasSuffix("/HEAD") }

        return Menu {
            Menu("Nhánh local (\(snapshot.branches.count))") {
                ForEach(snapshot.branches, id: \.self) { branch in
                    let isCurrent = branch == snapshot.repository.branch
                    Button {
                        if !isCurrent { model.perform(["checkout", branch]) }
                    } label: {
                        if isCurrent {
                            Label(branch, systemImage: "checkmark")
                        } else {
                            Text(branch)
                        }
                    }
                    .disabled(isCurrent)
                }
            }

            Menu("Nhánh remote (\(remoteBranches.count))") {
                if remoteBranches.isEmpty {
                    Text("Không có nhánh remote")
                } else {
                    ForEach(remoteBranches, id: \.self) { rb in
                        Button {
                            startCheckoutRemote(rb, snapshot: snapshot)
                        } label: {
                            Label(rb, systemImage: "cloud")
                        }
                    }
                }
            }

            Divider()

            TextField("Tên nhánh mới", text: $branchName)
            Button("Tạo và checkout") {
                let trimmed = branchName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty && !trimmed.hasPrefix("-") {
                    model.perform(["checkout", "-b", trimmed])
                    branchName = ""
                }
            }
            .disabled(branchName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || branchName.hasPrefix("-"))
        } label: {
            GitToolLabel(label: "Branch", icon: "arrow.triangle.branch")
        }
        .menuStyle(.borderlessButton)
        .help("Branch management")
    }

    private func mergeMenu(_ snapshot: GitSnapshot) -> some View {
        Menu {
            let otherBranches = snapshot.branches.filter { $0 != snapshot.repository.branch }
            if otherBranches.isEmpty {
                Text("No other branches to merge")
            } else {
                ForEach(otherBranches, id: \.self) { branch in
                    Button("Merge '\(branch)' into \(snapshot.repository.branch)") {
                        model.perform(["merge", branch])
                    }
                }
            }
        } label: {
            GitToolLabel(label: "Merge", icon: "arrow.triangle.merge")
        }
        .menuStyle(.borderlessButton)
        .help("Merge another branch into current branch")
    }

    private func stashMenu(_ snapshot: GitSnapshot) -> some View {
        Menu {
            TextField("Stash message", text: $stashMessage)
            Button("Stash Changes (include untracked)") {
                let msg = stashMessage.trimmingCharacters(in: .whitespacesAndNewlines)
                model.perform(["stash", "push", "-u", "-m", msg.isEmpty ? "Git Manager stash" : msg])
                stashMessage = ""
            }
            .disabled(snapshot.changes.isEmpty || snapshot.changes.contains(where: { $0.conflicted }))
            Divider()
            if snapshot.stashes.isEmpty {
                Text("No stashes saved")
            } else {
                ForEach(snapshot.stashes, id: \.self) { stash in
                    let idx = String(stash.prefix(while: { $0 != ":" }))
                    Menu("\(stash)") {
                        Button("Apply Stash (keep in list)") {
                            model.perform(["stash", "apply", idx])
                        }
                        Button("Pop Stash (apply and delete)") {
                            model.perform(["stash", "pop", idx])
                        }
                        Divider()
                        Button("Drop Stash") {
                            model.perform(["stash", "drop", idx])
                        }
                    }
                }
            }
        } label: {
            GitToolLabel(label: "Stash", icon: "archivebox")
        }
        .menuStyle(.borderlessButton)
        .help("Stash management")
    }

    private func viewRemote() {
        guard let path = model.selectedPath else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            if let raw = try? GitProcessService.run(path, ["remote", "get-url", "origin"]).trimmingCharacters(in: .whitespacesAndNewlines),
               !raw.isEmpty {
                var web = raw
                if web.hasPrefix("git@") {
                    web = web.replacingOccurrences(of: ":", with: "/")
                    web = web.replacingOccurrences(of: "git@", with: "https://")
                }
                if web.hasSuffix(".git") {
                    web = String(web.dropLast(4))
                }
                if let url = URL(string: web) {
                    DispatchQueue.main.async {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
        }
    }

    private func showInFinder() {
        guard let path = model.selectedPath else { return }
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: path)
    }

    private func openTerminal() {
        guard let path = model.selectedPath else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-a", "Terminal", path]
        try? process.run()
    }

    private var repositoryList: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let snapshot = model.snapshot {
                Text(URL(fileURLWithPath: snapshot.repository.path).lastPathComponent)
                    .font(GPType.section).lineLimit(1).help(snapshot.repository.path)
                    .padding(.horizontal, Space.s).padding(.top, Space.xs)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            modeRow("Working copy", symbol: "doc.text", count: snapshot.changes.count, value: 0)
                            modeRow("Lịch sử", symbol: "clock", count: 0, value: 1)
                        }

                        // STAGED LIST IN SIDEBAR
                        let stagedFilesInSidebar = snapshot.changes.filter { $0.staged }
                        if !stagedFilesInSidebar.isEmpty {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Button {
                                        withAnimation(reduceMotion ? nil : Motion.sidebar) {
                                            isStagedListCollapsed.toggle()
                                        }
                                    } label: {
                                        GitSectionTitle(title: "Đã stage", count: stagedFilesInSidebar.count, collapsed: isStagedListCollapsed)
                                    }
                                    .buttonStyle(.plain)

                                    Spacer()

                                    Button("Unstage tất cả") {
                                        model.unstage(nil)
                                    }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 12))
                                    .foregroundStyle(AppPalette.inkMuted)
                                }
                                .padding(.horizontal, 4)
                                .padding(.vertical, 2)

                                if !isStagedListCollapsed {
                                    ForEach(stagedFilesInSidebar) { file in
                                        let isSelected = model.selectedFile?.path == file.path && model.fileIsStaged
                                        Button {
                                            mode = 0
                                            model.inspect(file: file, staged: true)
                                        } label: {
                                            HStack(spacing: 5) {
                                                GitStatusBadge(status: file.statusType(staged: true))
                                                Text(file.filename)
                                                    .font(.system(size: 12))
                                                    .lineLimit(1)
                                                Spacer()
                                            }
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 3)
                                            .background(isSelected ? AppPalette.mint.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: Radius.key))
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .contextMenu {
                                            Button {
                                                model.unstage(file)
                                            } label: {
                                                Label("Unstage '\(file.filename)'", systemImage: "minus.circle")
                                            }
                                            Divider()
                                            Button {
                                                let repoPath = snapshot.repository.path
                                                let fullPath = "\(repoPath)/\(file.path)"
                                                NSWorkspace.shared.selectFile(fullPath, inFileViewerRootedAtPath: repoPath)
                                            } label: {
                                                Label("Hiện trong Finder", systemImage: "folder")
                                            }
                                            Button {
                                                let repoPath = snapshot.repository.path
                                                let fullPath = "\(repoPath)/\(file.path)"
                                                NSWorkspace.shared.open(URL(fileURLWithPath: fullPath))
                                            } label: {
                                                Label("Mở bằng app mặc định", systemImage: "arrow.up.forward.app")
                                            }
                                            Divider()
                                            Button {
                                                NSPasteboard.general.clearContents()
                                                NSPasteboard.general.setString(file.path, forType: .string)
                                            } label: {
                                                Label("Sao chép đường dẫn", systemImage: "doc.on.doc")
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // BRANCHES
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Button {
                                    withAnimation(reduceMotion ? nil : Motion.sidebar) {
                                        isBranchesCollapsed.toggle()
                                    }
                                } label: {
                                    GitSectionTitle(title: "Nhánh", count: snapshot.branches.count, collapsed: isBranchesCollapsed)
                                }
                                .buttonStyle(.plain)

                                Spacer()

                                Button {
                                    activeSheet = .branch
                                } label: {
                                    Image(systemName: "plus")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(AppPalette.inkMuted)
                                }
                                .buttonStyle(.plain)
                                .help("Tạo nhánh mới")
                            }
                            .padding(.horizontal, 4)

                            if !isBranchesCollapsed {
                                ForEach(snapshot.branches.filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }, id: \.self) { branch in
                                    let isCurrent = branch == snapshot.repository.branch
                                    Button {
                                        if !isCurrent {
                                            model.perform(["checkout", branch])
                                        }
                                    } label: {
                                        HStack(spacing: 6) {
                                            if isCurrent {
                                                Circle()
                                                    .fill(AppPalette.blue)
                                                    .frame(width: 7, height: 7)
                                            } else {
                                                Circle()
                                                    .fill(Color.clear)
                                                    .frame(width: 7, height: 7)
                                            }
                                            Text(branch)
                                                .font(GPType.meta)
                                                .fontWeight(isCurrent ? .bold : .regular)
                                                .lineLimit(1)
                                            Spacer()
                                            if isCurrent {
                                                Image(systemName: "checkmark")
                                                    .font(.system(size: 12, weight: .bold))
                                                    .foregroundStyle(AppPalette.blue)
                                            }
                                        }
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 4)
                                        .background(isCurrent ? AppPalette.subtleFill : Color.clear, in: RoundedRectangle(cornerRadius: Radius.control))
                                        .foregroundStyle(isCurrent ? AppPalette.blue : AppPalette.ink)
                                    }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        if !isCurrent {
                                            Button {
                                                model.perform(["checkout", branch])
                                            } label: {
                                                Label("Checkout '\(branch)'", systemImage: "arrow.triangle.branch")
                                            }
                                        }
                                        Button {
                                            model.perform(["pull"])
                                        } label: {
                                            Label("Pull vào nhánh hiện tại", systemImage: "arrow.down.circle")
                                        }
                                    }
                                    .help(isCurrent ? "Nhánh hiện tại: \(branch)" : "Bấm để checkout \(branch)")
                                }
                            }
                        }

                        // REMOTES
                        if !snapshot.remotes.isEmpty {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Button {
                                        withAnimation(reduceMotion ? nil : Motion.sidebar) {
                                            isRemotesCollapsed.toggle()
                                        }
                                    } label: {
                                        GitSectionTitle(title: "Remote", count: snapshot.remotes.count, collapsed: isRemotesCollapsed)
                                    }
                                    .buttonStyle(.plain)

                                    Spacer()
                                }
                                .padding(.horizontal, 4)

                                if !isRemotesCollapsed {
                                    ForEach(snapshot.remotes, id: \.self) { remote in
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 6) {
                                                Image(systemName: "cloud")
                                                    .font(GPType.meta)
                                                    .foregroundStyle(AppPalette.blue)
                                                Text(remote)
                                                    .font(.system(size: 12, weight: .semibold))
                                                Spacer()
                                                Button {
                                                    model.perform(["fetch", remote])
                                                } label: {
                                                    Image(systemName: "arrow.clockwise")
                                                        .font(.system(size: 12))
                                                }
                                                .buttonStyle(.plain)
                                                .help("Fetch \(remote)")
                                            }
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 3)

                                            let remotePrefix = "\(remote)/"
                                            let matched = snapshot.remoteBranches.filter { $0.hasPrefix(remotePrefix) && !$0.hasSuffix("/HEAD") }
                                            ForEach(matched, id: \.self) { rb in
                                                let short = String(rb.dropFirst(remotePrefix.count))
                                                let isCheckedOut = snapshot.branches.contains(short) && snapshot.repository.branch == short
                                                HStack(spacing: 4) {
                                                    Image(systemName: "arrow.triangle.branch")
                                                        .font(.system(size: 12))
                                                        .foregroundStyle(isCheckedOut ? AppPalette.mint : AppPalette.inkMuted)
                                                    Text(short)
                                                        .font(GPType.meta)
                                                        .fontWeight(isCheckedOut ? .bold : .regular)
                                                        .foregroundStyle(isCheckedOut ? AppPalette.mint : AppPalette.inkMuted)
                                                    .lineLimit(1)
                                                    Spacer()
                                                    if isCheckedOut {
                                                        Image(systemName: "checkmark")
                                                            .font(.system(size: 12, weight: .bold))
                                                            .foregroundStyle(AppPalette.mint)
                                                    }
                                                }
                                                .padding(.leading, 18)
                                                .padding(.trailing, 6)
                                                .padding(.vertical, 3)
                                                .background(isCheckedOut ? AppPalette.mint.opacity(0.08) : Color.clear, in: RoundedRectangle(cornerRadius: Radius.key))
                                                .contentShape(Rectangle())
                                                .onTapGesture(count: 2) {
                                                    startCheckoutRemote(rb, snapshot: snapshot)
                                                }
                                                .contextMenu {
                                                    Button {
                                                        startCheckoutRemote(rb, snapshot: snapshot)
                                                    } label: {
                                                        Label("Checkout & Pull '\(short)'…", systemImage: "arrow.triangle.branch")
                                                    }
                                                    Button {
                                                        quickCheckoutAndPull(rb, snapshot: snapshot)
                                                    } label: {
                                                        Label("Quick Checkout & Pull", systemImage: "arrow.down.circle")
                                                    }
                                                    Divider()
                                                    Button {
                                                        checkoutRemoteBranch(rb, snapshot: snapshot)
                                                    } label: {
                                                        Label("Checkout Only", systemImage: "arrow.right.circle")
                                                    }
                                                }
                                                .help(isCheckedOut ? "Nhánh hiện tại (\(short))" : "Bấm đúp để checkout và pull '\(short)' về local")
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // STASHES IN SIDEBAR
                        if !snapshot.stashes.isEmpty {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Button {
                                        withAnimation(reduceMotion ? nil : Motion.sidebar) {
                                            isStashesCollapsed.toggle()
                                        }
                                    } label: {
                                        GitSectionTitle(title: "Stash", count: snapshot.stashes.count, collapsed: isStashesCollapsed)
                                    }
                                    .buttonStyle(.plain)

                                    Spacer()
                                }
                                .padding(.horizontal, 4)

                                if !isStashesCollapsed {
                                    ForEach(snapshot.stashes, id: \.self) { s in
                                        let idx = String(s.prefix(while: { $0 != ":" }))
                                        let msg = String(s.drop(while: { $0 != ":" }).dropFirst(2))
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 4) {
                                                Image(systemName: "tray")
                                                    .font(GPType.meta)
                                                    .foregroundStyle(AppPalette.amber)
                                                Text(idx)
                                                    .font(GPType.mono)
                                                    .foregroundStyle(AppPalette.amber)
                                                Text(msg)
                                                    .font(GPType.meta)
                                                    .lineLimit(1)
                                                    .truncationMode(.tail)
                                                Spacer()
                                            }

                                            HStack(spacing: 4) {
                                                Button {
                                                    model.perform(["stash", "apply", idx])
                                                } label: {
                                                    Text("Apply")
                                                        .font(.system(size: 12, weight: .semibold))
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 2)
                                                        .background(AppPalette.selected, in: RoundedRectangle(cornerRadius: 3))
                                                }
                                                .buttonStyle(.plain)
                                                .foregroundStyle(AppPalette.blue)
                                                .help("Áp dụng thay đổi, giữ stash trong danh sách")

                                                Button {
                                                    model.perform(["stash", "pop", idx])
                                                } label: {
                                                    Text("Pop")
                                                        .font(.system(size: 12, weight: .semibold))
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 2)
                                                        .background(AppPalette.amber.opacity(0.18), in: RoundedRectangle(cornerRadius: 3))
                                                }
                                                .buttonStyle(.plain)
                                                .foregroundStyle(AppPalette.amber)
                                                .help("Áp dụng thay đổi rồi xóa stash này")

                                                Button {
                                                    model.perform(["stash", "drop", idx])
                                                } label: {
                                                    Image(systemName: "trash")
                                                        .font(.system(size: 12))
                                                        .foregroundStyle(AppPalette.inkMuted)
                                                }
                                                .buttonStyle(.plain)
                                                .help("Xóa stash này")
                                            }
                                            .padding(.leading, 14)
                                        }
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 3)
                                        .background(AppPalette.subtleFill, in: RoundedRectangle(cornerRadius: Radius.key))
                                        .contextMenu {
                                            Button {
                                                model.perform(["stash", "apply", idx])
                                            } label: {
                                                Label("Apply Stash (keep in list)", systemImage: "arrow.uturn.down")
                                            }
                                            Button {
                                                model.perform(["stash", "pop", idx])
                                            } label: {
                                                Label("Pop Stash (apply and delete)", systemImage: "tray.and.arrow.up")
                                            }
                                            Divider()
                                            Button(role: .destructive) {
                                                model.perform(["stash", "drop", idx])
                                            } label: {
                                                Label("Drop Stash", systemImage: "trash")
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // TAGS
                        if !snapshot.tags.isEmpty {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Button {
                                        withAnimation(reduceMotion ? nil : Motion.sidebar) {
                                            isTagsCollapsed.toggle()
                                        }
                                    } label: {
                                        GitSectionTitle(title: "Tag", count: snapshot.tags.count, collapsed: isTagsCollapsed)
                                    }
                                    .buttonStyle(.plain)

                                    Spacer()
                                }
                                .padding(.horizontal, 4)

                                if !isTagsCollapsed {
                                    ForEach(snapshot.tags, id: \.self) { tag in
                                        HStack(spacing: 6) {
                                            Image(systemName: "tag")
                                                .font(GPType.meta)
                                                .foregroundStyle(AppPalette.inkMuted)
                                            Text(tag)
                                                .font(GPType.meta)
                                                .lineLimit(1)
                                        }
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.top, 4)
                }

                SearchInput(label: "Lọc nhánh", prompt: "Lọc nhánh", text: $search)
            } else {
                HStack(spacing: 6) {
                    Text("Kho mã").font(GPType.section)
                    Text("\(model.repositories.count)").font(GPType.meta).monospacedDigit().foregroundStyle(AppPalette.inkMuted)
                    Spacer()
                    IconButton(label: "Ẩn cột kho mã (⌘1)", symbol: "sidebar.left") {
                        withAnimation(reduceMotion ? nil : Motion.sidebar) { isRepoListCollapsed = true }
                    }
                }

                SearchInput(label: "Lọc kho mã", prompt: "Lọc kho mã", text: $search)

                if let root = model.root {
                    HStack(spacing: 4) {
                        Image(systemName: "folder")
                            .font(GPType.meta)
                        Text(root.path)
                            .font(GPType.meta)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .foregroundStyle(AppPalette.inkMuted)
                    .textSelection(.enabled)
                }

                if !model.excludedPaths.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "eye.slash")
                            .font(GPType.meta)
                            .foregroundStyle(AppPalette.inkMuted)
                        Text("\(model.excludedPaths.count) kho đã ẩn")
                            .font(GPType.meta)
                            .foregroundStyle(AppPalette.inkMuted)
                        Spacer()
                        Button("Khôi phục") {
                            model.restoreExcludedRepositories()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppPalette.blue)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(AppPalette.subtleFill, in: RoundedRectangle(cornerRadius: Radius.control))
                }

                ScrollView {
                    let filtered = model.repositories.filter {
                        search.isEmpty ||
                        $0.path.localizedCaseInsensitiveContains(search) ||
                        $0.branch.localizedCaseInsensitiveContains(search)
                    }
                    if filtered.isEmpty {
                        VStack(spacing: 6) {
                            Spacer().frame(height: 20)
                            Image(systemName: search.isEmpty ? "folder.badge.minus" : "magnifyingglass")
                                .font(.system(size: 18))
                                .foregroundStyle(AppPalette.inkMuted)
                            Text(search.isEmpty ? "Chưa có kho mã" : "Không có kho nào khớp")
                                .font(GPType.meta)
                                .foregroundStyle(AppPalette.inkMuted)
                        }
                        .frame(maxWidth: .infinity)
                    } else {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            ForEach(filtered) { repo in
                                repoRow(repo)
                            }
                        }
                    }
                }
            }
        }
        .padding(10)
    }

    private func repoRow(_ repo: GitRepository) -> some View {
        let isSelected = model.selectedPath == repo.path
        let repoName = URL(fileURLWithPath: repo.path).lastPathComponent

        return HStack(spacing: 6) {
            Button {
                model.select(repo.path)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        Image(systemName: "folder.fill")
                            .font(GPType.body)
                            .foregroundStyle(isSelected ? AppPalette.blue : .secondary)
                        Text(repoName)
                            .font(GPType.control)
                            .foregroundStyle(isSelected ? AppPalette.blue : .primary)
                            .lineLimit(1)
                        Spacer()
                    }

                    Text(relative(repo.path))
                        .font(GPType.meta)
                        .foregroundStyle(AppPalette.inkMuted)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    HStack(spacing: 6) {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.triangle.branch")
                                .font(.system(size: 12))
                            Text(repo.branch)
                                .font(.system(size: 12, weight: .semibold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(AppPalette.blue)

                        Text("·").font(GPType.meta).foregroundStyle(AppPalette.inkMuted)

                        HStack(spacing: 3) {
                            Circle()
                                .fill(repo.dirty ? AppPalette.amber : AppPalette.mint)
                                .frame(width: 5, height: 5)
                            Text(repo.dirty ? "Có thay đổi" : "Sạch")
                                .font(GPType.meta)
                        }
                        .foregroundStyle(repo.dirty ? AppPalette.amber : AppPalette.mint)

                        if repo.ahead > 0 || repo.behind > 0 {
                            Spacer()
                            HStack(spacing: 4) {
                                if repo.ahead > 0 {
                                    Text("↑\(repo.ahead)")
                                        .font(GPType.meta.monospacedDigit())
                                        .foregroundStyle(AppPalette.mint)
                                }
                                if repo.behind > 0 {
                                    Text("↓\(repo.behind)")
                                        .font(GPType.meta.monospacedDigit())
                                        .foregroundStyle(AppPalette.amber)
                                }
                            }
                        }
                    }

                    if !repo.summary.isEmpty {
                        Text(repo.summary)
                            .font(GPType.meta)
                            .foregroundStyle(AppPalette.inkMuted)
                            .lineLimit(1)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                repoToExclude = repo
                confirmExclude = true
            } label: {
                Image(systemName: "minus.circle")
                    .font(GPType.meta)
                    .foregroundStyle(AppPalette.inkMuted)
            }
            .buttonStyle(.plain)
            .help("Ẩn '\(repoName)' khỏi danh sách")
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .gitRow(selected: isSelected, radius: Radius.selection)
        .contextMenu {
            Button(role: .destructive) {
                repoToExclude = repo
                confirmExclude = true
            } label: {
                Label("Ẩn khỏi danh sách", systemImage: "minus.circle")
            }

            Divider()

            Button {
                NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: repo.path)
            } label: {
                Label("Hiện trong Finder", systemImage: "folder")
            }

            Button {
                let url = URL(fileURLWithPath: repo.path)
                NSWorkspace.shared.open(url)
            } label: {
                Label("Mở trong Terminal", systemImage: "terminal")
            }

            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(repo.path, forType: .string)
            } label: {
                Label("Sao chép đường dẫn", systemImage: "doc.on.doc")
            }
        }
    }

    private func modeRow(_ title: String, symbol: String, count: Int, value: Int) -> some View {
        Button { mode = value } label: {
            HStack(spacing: Space.s) {
                Image(systemName: symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(mode == value ? AppPalette.blue : AppPalette.inkMuted).frame(width: 16)
                Text(title).font(.system(size: 13, weight: mode == value ? .semibold : .medium))
                Spacer()
                if count > 0 { Text("\(count)").font(GPType.meta).monospacedDigit().foregroundStyle(AppPalette.inkMuted) }
            }
            .padding(.horizontal, Space.s).frame(height: 30)
            .gitRow(selected: mode == value)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(mode == value ? .isSelected : [])
    }

    private func relative(_ path: String) -> String {
        guard let root = model.root?.path, path.hasPrefix(root + "/") else { return path }
        return String(path.dropFirst(root.count + 1))
    }

    private var centerPanel: some View {
        VStack(spacing: 0) {
            let changeCount = model.snapshot?.changes.count ?? 0
            Picker("Khung kho mã", selection: $mode) {
                Text(changeCount > 0 ? "Working copy (\(changeCount))" : "Working copy").tag(0)
                Text("Lịch sử").tag(1)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 10)
            .padding(.vertical, 8)

            if model.snapshot == nil {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "folder.badge.questionmark")
                        .font(.system(size: 32))
                        .foregroundStyle(AppPalette.inkMuted)
                    Text(model.busy ? "Đang mở kho mã…" : "Chọn một kho mã để xem")
                        .font(GPType.body)
                        .foregroundStyle(AppPalette.inkMuted)
                }
                Spacer()
            } else if mode == 0 {
                workingCopy
            } else {
                history
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var workingCopy: some View {
        VStack(spacing: 0) {
            fileSection(staged: true)
                .frame(maxHeight: .infinity)
            Hairline()
            fileSection(staged: false)
                .frame(maxHeight: .infinity)
            Hairline()
            commitBox
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var commitBox: some View {
        let allChanges = model.snapshot?.changes ?? []
        let stagedCount = allChanges.filter { $0.staged }.count
        let validSelectedUnstaged = allChanges.filter { $0.unstaged && selectedUnstagedPaths.contains($0.path) }
        let selectedCount = validSelectedUnstaged.count
        let totalCountToCommit = stashOnCommit ? allChanges.count : (stagedCount + selectedCount)
        let hasConflicts = allChanges.contains(where: { $0.conflicted })

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Nội dung commit")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppPalette.inkMuted)
                Spacer()
                if amend {
                    Text("Đang amend commit mới nhất")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppPalette.amber)
                }
                if totalCountToCommit > 0 {
                    HStack(spacing: 4) {
                        if stashOnCommit {
                            Text("\(allChanges.count) file (tất cả)")
                                .font(GPType.meta.monospacedDigit())
                                .foregroundStyle(AppPalette.amber)
                        } else {
                            if stagedCount > 0 {
                                Text("\(stagedCount) đã stage")
                                    .font(GPType.meta.monospacedDigit())
                                    .foregroundStyle(AppPalette.mint)
                            }
                            if stagedCount > 0 && selectedCount > 0 {
                                Text("+")
                                    .font(GPType.meta)
                                    .foregroundStyle(AppPalette.inkMuted)
                            }
                            if selectedCount > 0 {
                                Text("\(selectedCount) chưa stage, đã chọn")
                                    .font(GPType.meta.monospacedDigit())
                                    .foregroundStyle(AppPalette.blue)
                            }
                        }
                    }
                }
            }

            TextEditor(text: $commitMessage)
                .font(GPType.body)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 65, maxHeight: 110)
                .accessibilityLabel("Nội dung commit")
                .padding(6)
                .background(AppPalette.raised, in: RoundedRectangle(cornerRadius: Radius.control))
                .overlay(RoundedRectangle(cornerRadius: Radius.control).stroke(AppPalette.controlEdge, lineWidth: 1))

            VStack(alignment: .leading, spacing: 6) {
                Toggle(isOn: $pushImmediately) {
                    HStack(spacing: 4) {
                        Text("Push ngay lên")
                            .font(GPType.meta)
                        Text(model.snapshot?.repository.branch ?? "nhánh hiện tại")
                            .font(GPType.mono)
                            .foregroundStyle(AppPalette.blue)
                    }
                }
                .toggleStyle(.checkbox)
                .help("Tự động push commit lên remote branch sau khi commit thành công")

                Toggle(isOn: $stashOnCommit) {
                    Text("Stash một bản trước khi commit").font(GPType.meta)
                }
                .toggleStyle(.checkbox)
                .help("Tự động stash toàn bộ code làm backup trước khi commit, bao gồm tất cả file unstage và stage")

                HStack {
                    Toggle("Amend commit cuối", isOn: $amend)
                        .lineLimit(1)
                        .font(GPType.meta)
                        .disabled(model.snapshot?.commits.isEmpty != false)

                    Spacer()

                    Button {
                        if amend { confirmAmend = true } else { commit() }
                    } label: {
                        HStack(spacing: 4) {
                            Text(amend ? (pushImmediately ? "Amend & Push" : "Amend Commit") : (pushImmediately ? "Commit & Push" : "Commit"))
                                .fontWeight(.semibold)
                            if totalCountToCommit > 0 {
                                Text("(\(totalCountToCommit))")
                                    .font(GPType.meta.monospacedDigit())
                            }
                        }
                    }
                    .buttonStyle(.primaryAction)
                    .fixedSize()
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(
                        commitMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                        (!amend && totalCountToCommit == 0) ||
                        hasConflicts
                    )
                    .help("Commit phần đã stage và các file chưa stage đã chọn (⌘⏎)")
                }
            }
        }
        .padding(10)
        .background(AppPalette.surface.opacity(0.5))
    }

    private func commit() {
        let msg = commitMessage
        commitMessage = "" // Xoá comment/commit message ngay khi bấm OK/Commit
        let branch = model.snapshot?.repository.branch ?? "main"
        let remote = model.snapshot?.remotes.first ?? "origin"

        let validSelectedUnstaged = (model.snapshot?.changes ?? [])
            .filter { $0.unstaged && selectedUnstagedPaths.contains($0.path) }
            .map { $0.path }
        selectedUnstagedPaths.removeAll()

        var sequence: [[String]] = []
        if stashOnCommit && !(model.snapshot?.changes ?? []).isEmpty {
            let stashMsg = "Stash before commit: \(msg)"
            sequence.append(["stash", "push", "-u", "-m", stashMsg])
            sequence.append(["stash", "apply"])
            sequence.append(["add", "-A"])
        } else if !validSelectedUnstaged.isEmpty {
            sequence.append(["add", "--"] + validSelectedUnstaged)
        }
        let commitArgs = ["commit"] + (amend ? ["--amend"] : []) + ["-m", msg]
        sequence.append(commitArgs)

        if pushImmediately {
            var pushArgs = ["push", remote, branch]
            if amend { pushArgs.append("--force-with-lease") }
            sequence.append(pushArgs)
        }

        if sequence.count == 1 {
            model.perform(sequence[0])
        } else {
            model.performSequence(sequence)
        }
    }

    private func fileSection(staged: Bool) -> some View {
        let files = (model.snapshot?.changes ?? []).filter { staged ? $0.staged : $0.unstaged }

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(staged ? "Đã stage" : "Chưa stage").font(GPType.control)
                Text("\(files.count)").font(GPType.meta).monospacedDigit().foregroundStyle(AppPalette.inkMuted)

                Spacer()

                if staged {
                    Button {
                        model.unstage(nil)
                    } label: {
                        Text("Unstage tất cả").font(GPType.meta)
                    }
                    .buttonStyle(.quiet)
                    .fixedSize()
                    .disabled(files.isEmpty)
                } else {
                    let allChecked = !files.isEmpty && files.allSatisfy { selectedUnstagedPaths.contains($0.path) }
                    let someChecked = files.contains { selectedUnstagedPaths.contains($0.path) }

                    HStack(spacing: 6) {
                        Button {
                            if allChecked {
                                for f in files { selectedUnstagedPaths.remove(f.path) }
                            } else {
                                for f in files { selectedUnstagedPaths.insert(f.path) }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: allChecked ? "checkmark.square.fill" : (someChecked ? "minus.square.fill" : "square"))
                                    .foregroundStyle(allChecked || someChecked ? AppPalette.blue : AppPalette.inkMuted)
                                Text(allChecked ? "Bỏ chọn hết" : "Chọn hết")
                                    .font(GPType.meta)
                            }
                            .padding(.horizontal, 6).frame(height: 28)
                        }
                        .buttonStyle(RowButtonStyle(radius: Radius.control))
                        .fixedSize()
                        .disabled(files.isEmpty)
                        .help("Chọn hoặc bỏ chọn mọi file chưa stage để commit")

                        Button {
                            model.perform(["add", "--all"])
                        } label: {
                            Text("Stage tất cả").font(GPType.meta)
                        }
                        .buttonStyle(.quiet)
                        .fixedSize()
                        .disabled(files.isEmpty)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(AppPalette.subtleFill)

            if files.isEmpty {
                VStack(spacing: 4) {
                    Spacer().frame(height: 18)
                    Text(staged ? "Chưa stage thay đổi nào" : "Không có thay đổi")
                        .font(GPType.meta)
                        .foregroundStyle(AppPalette.inkMuted)
                    Spacer().frame(height: 18)
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(files) { file in
                            fileRow(file: file, staged: staged)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(minHeight: 80, maxHeight: .infinity)
            }
        }
    }

    private func fileRow(file: GitFileChange, staged: Bool) -> some View {
        let isSelected = model.selectedFile?.path == file.path && model.fileIsStaged == staged
        let isUnstagedChecked = !staged && selectedUnstagedPaths.contains(file.path)

        return HStack(spacing: 6) {
            if !staged {
                Button {
                    if isUnstagedChecked {
                        selectedUnstagedPaths.remove(file.path)
                    } else {
                        selectedUnstagedPaths.insert(file.path)
                    }
                } label: {
                    Image(systemName: isUnstagedChecked ? "checkmark.square.fill" : "square")
                        .font(.system(size: 13.5))
                        .foregroundStyle(isUnstagedChecked ? AppPalette.blue : AppPalette.inkMuted)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(isUnstagedChecked ? "Bỏ chọn file này" : "Chọn file này để commit (sẽ tự stage khi commit)")
                .accessibilityLabel(isUnstagedChecked ? "Bỏ chọn \(file.filename)" : "Chọn \(file.filename) để commit")
            }

            Button {
                if isDiffCollapsed {
                    withAnimation(reduceMotion ? nil : Motion.sidebar) {
                        isDiffCollapsed = false
                    }
                }
                model.inspect(file: file, staged: staged)
            } label: {
                HStack(spacing: 7) {
                    GitStatusBadge(status: file.statusType(staged: staged))

                    VStack(alignment: .leading, spacing: 1) {
                        Text(file.filename)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(isUnstagedChecked ? AppPalette.blue : .primary)
                            .lineLimit(1)
                        if !folder(of: file).isEmpty {
                            Text(folder(of: file))
                                .font(.system(size: 12))
                                .foregroundStyle(AppPalette.inkMuted)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    Spacer()
                }
                .padding(.vertical, 3)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Xem diff \(staged ? "đã stage" : "chưa stage") của \(file.path)")

            Button {
                if staged {
                    model.unstage(file)
                } else {
                    model.perform(["add", "--", file.path])
                }
            } label: {
                Image(systemName: staged ? "minus.circle" : "plus.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(staged ? AppPalette.inkMuted : AppPalette.mint)
            }
            .buttonStyle(.plain)
            .help(staged ? "Unstage \(file.filename)" : "Stage \(file.filename)")
            .accessibilityLabel("\(staged ? "Unstage" : "Stage") \(file.path)")

            if !staged && !file.untracked && !file.conflicted {
                Button {
                    discard = file
                    confirmDiscard = true
                } label: {
                    Image(systemName: "arrow.uturn.backward.circle")
                        .font(.system(size: 13))
                        .foregroundStyle(AppPalette.red.opacity(0.85))
                }
                .buttonStyle(.plain)
                .help("Bỏ thay đổi chưa stage của \(file.filename)")
                .accessibilityLabel("Bỏ thay đổi chưa stage của \(file.path)")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .gitRow(selected: isSelected)
        .padding(.horizontal, Space.xs)
        .contextMenu {
            if staged {
                Button {
                    model.unstage(file)
                } label: {
                    Label("Unstage '\(file.filename)'", systemImage: "minus.circle")
                }
            } else {
                let isChecked = selectedUnstagedPaths.contains(file.path)
                Button {
                    if isChecked {
                        selectedUnstagedPaths.remove(file.path)
                    } else {
                        selectedUnstagedPaths.insert(file.path)
                    }
                } label: {
                    Label(isChecked ? "Bỏ chọn khỏi commit" : "Chọn để commit", systemImage: isChecked ? "xmark.square" : "checkmark.square")
                }

                Button {
                    model.perform(["add", "--", file.path])
                } label: {
                    Label("Stage '\(file.filename)' (git add)", systemImage: "plus.circle.fill")
                }
            }

            Divider()

            if !staged && !file.untracked && !file.conflicted {
                Button(role: .destructive) {
                    discard = file
                    confirmDiscard = true
                } label: {
                    Label("Bỏ thay đổi…", systemImage: "arrow.uturn.backward.circle")
                }
            }

            Button {
                if isDiffCollapsed {
                    withAnimation(reduceMotion ? nil : Motion.sidebar) {
                        isDiffCollapsed = false
                    }
                }
                model.inspect(file: file, staged: staged)
            } label: {
                Label("Xem diff", systemImage: "doc.text.magnifyingglass")
            }

            Divider()

            Button {
                let repoPath = model.snapshot?.repository.path ?? ""
                let fullPath = repoPath.isEmpty ? file.path : "\(repoPath)/\(file.path)"
                NSWorkspace.shared.selectFile(fullPath, inFileViewerRootedAtPath: repoPath)
            } label: {
                Label("Hiện trong Finder", systemImage: "folder")
            }

            Button {
                let repoPath = model.snapshot?.repository.path ?? ""
                let fullPath = repoPath.isEmpty ? file.path : "\(repoPath)/\(file.path)"
                NSWorkspace.shared.open(URL(fileURLWithPath: fullPath))
            } label: {
                Label("Mở file", systemImage: "arrow.up.forward.app")
            }

            Divider()

            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(file.path, forType: .string)
            } label: {
                Label("Sao chép đường dẫn tương đối", systemImage: "doc.on.doc")
            }

            Button {
                let repoPath = model.snapshot?.repository.path ?? ""
                let fullPath = repoPath.isEmpty ? file.path : "\(repoPath)/\(file.path)"
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(fullPath, forType: .string)
            } label: {
                Label("Sao chép đường dẫn đầy đủ", systemImage: "doc.on.clipboard")
            }
        }
    }

    private var history: some View {
        let commits = model.snapshot?.commits ?? []
        let filteredCommits = commits.filter { commit in
            historySearch.isEmpty ||
            commit.message.localizedCaseInsensitiveContains(historySearch) ||
            commit.author.localizedCaseInsensitiveContains(historySearch) ||
            commit.id.localizedCaseInsensitiveContains(historySearch) ||
            commit.refs.localizedCaseInsensitiveContains(historySearch)
        }
        let rows = GitGraphLayout.rows(filteredCommits)

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("Commit").font(GPType.control)
                Text("\(commits.count)").font(GPType.meta).monospacedDigit().foregroundStyle(AppPalette.inkMuted)
                Spacer()
                SearchInput(label: "Lọc commit", prompt: "Lọc commit", text: $historySearch).frame(minWidth: 120, maxWidth: 220)
            }
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.s)

            Hairline()

            if filteredCommits.isEmpty {
                VStack(spacing: 6) {
                    Spacer().frame(height: 30)
                    Image(systemName: "clock")
                        .font(.system(size: 18))
                        .foregroundStyle(AppPalette.inkMuted)
                    Text("Không có commit nào")
                        .font(GPType.meta)
                        .foregroundStyle(AppPalette.inkMuted)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                // Rows fill the pane; many parallel branches make it scroll sideways.
                let lanes = rows.map { max($0.before.count, $0.after.count) }.max() ?? 1
                GeometryReader { pane in
                    ScrollView([.vertical, .horizontal]) {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(filteredCommits.enumerated()), id: \.element.id) { index, commit in
                                commitRow(commit: commit, row: rows[index])
                            }
                        }
                        .frame(width: max(pane.size.width, CGFloat(lanes) * 16 + 252))
                        .frame(minHeight: pane.size.height, alignment: .top)
                    }
                }
            }
        }
    }

    /// Path inside the repository. `GitFileChange.directory` resolves it against the app's own folder.
    private func folder(of file: GitFileChange) -> String { (file.path as NSString).deletingLastPathComponent }

    private func commitDate(_ value: String) -> String {
        guard let date = parsedDate(value) else { return value }
        return date.formatted(.dateTime.hour().minute().day().month(.twoDigits).year().locale(Locale(identifier: "vi_VN")))
    }

    private func refNames(_ commit: GitCommit) -> [String] {
        let names = commit.refs.components(separatedBy: ", ").filter { !$0.isEmpty }
        return names.count > 2 ? Array(names.prefix(2)) + ["+\(names.count - 2)"] : names
    }

    private func refChip(_ name: String) -> some View {
        let current = name.hasPrefix("HEAD"), tag = name.hasPrefix("tag: ")
        let text = name.replacingOccurrences(of: "HEAD -> ", with: "").replacingOccurrences(of: "tag: ", with: "")
        return HStack(spacing: 3) {
            if tag { Image(systemName: "tag").font(.system(size: 9, weight: .semibold)) }
            Text(text).font(.system(size: 11, weight: .semibold)).lineLimit(1).truncationMode(.middle)
        }
        .foregroundStyle(current ? AppPalette.onFill : tag ? AppPalette.amber : AppPalette.mint)
        .padding(.horizontal, 6).frame(height: 18)
        .background(current ? AppPalette.accentFill : tag ? AppPalette.warningWash : AppPalette.successWash,
                    in: RoundedRectangle(cornerRadius: Radius.key))
        .help(name)
    }

    /// The Git model reports in English; its fixed sentences are shown in the app's language.
    private var statusText: String {
        let text = model.message
        let known = [
            "Repository refreshed.": "Đã tải lại kho mã.",
            "Git operation completed.": "Thao tác Git đã xong.",
            "Git operations completed successfully.": "Các thao tác Git đã xong.",
            "Excluded repository filters reset.": "Đã hiện lại các kho mã bị ẩn.",
            "Choose a folder to discover Git repositories, including nested repositories.": "Chọn thư mục để tìm kho Git, gồm cả kho lồng nhau.",
            "No Git repositories found in the selected folders.": "Không có kho Git nào trong các thư mục đã chọn.",
            "No repositories found. Bare repositories are not working copies.": "Không tìm thấy kho mã nào. Kho bare không phải là working copy."
        ]
        if let translated = known[text] { return translated }
        guard text.hasPrefix("Found "), text.contains(" repositories") else { return text }
        let numbers = text.split(whereSeparator: { !$0.isNumber }).map(String.init)
        guard let found = numbers.first else { return text }
        return "Tìm thấy \(found) kho mã" + (numbers.count > 1 ? ", đang ẩn \(numbers[1])." : ".")
    }

    private func commitRow(commit: GitCommit, row: GitGraphRow) -> some View {
        let isSelected = model.selectedCommit?.id == commit.id

        return Button {
            if isDiffCollapsed {
                withAnimation(reduceMotion ? nil : Motion.sidebar) {
                    isDiffCollapsed = false
                }
            }
            model.inspect(commit: commit)
        } label: {
            HStack(spacing: 8) {
                GitGraphCell(row: row)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        ForEach(refNames(commit), id: \.self) { refChip($0) }
                        Text(commit.message).font(GPType.control).lineLimit(1).frame(minWidth: 90, alignment: .leading)
                    }
                    HStack(spacing: 6) {
                        Text(String(commit.id.prefix(7))).font(GPType.mono).foregroundStyle(AppPalette.blue)
                        Text("\(commit.author) · \(commitDate(commit.date))")
                            .font(GPType.meta).foregroundStyle(AppPalette.inkMuted)
                    }
                    .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 50)
            .padding(.horizontal, 6)
            .gitRow(selected: isSelected)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Commit \(commit.id.prefix(7)), \(commit.message), \(commit.author)")
    }

    private var diffView: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                if let file = model.selectedFile {
                    GitStatusBadge(status: file.statusType(staged: model.fileIsStaged))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(file.filename)
                            .font(.system(size: 12, weight: .bold))
                            .lineLimit(1)
                        if !folder(of: file).isEmpty {
                            Text(folder(of: file))
                                .font(.system(size: 12))
                                .foregroundStyle(AppPalette.inkMuted)
                                .lineLimit(1)
                        }
                    }
                } else if let commit = model.selectedCommit {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(AppPalette.blue)
                    Text("Commit \(commit.id.prefix(7))")
                        .font(.system(size: 12, weight: .bold))
                } else {
                    Image(systemName: "doc.text.magnifyingglass")
                        .foregroundStyle(AppPalette.inkMuted)
                    Text("Diff")
                        .font(.system(size: 12, weight: .bold))
                }

                Spacer()

                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(model.diff, forType: .string)
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(.plain)
                .help("Sao chép diff")

                Button {
                    withAnimation(reduceMotion ? nil : Motion.sidebar) {
                        isDiffMaximized.toggle()
                    }
                } label: {
                    Image(systemName: isDiffMaximized ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .foregroundStyle(isDiffMaximized ? AppPalette.mint : AppPalette.ink)
                }
                .buttonStyle(.plain)
                .help(isDiffMaximized ? "Về chế độ chia khung (⌘M)" : "Phóng to diff (⌘M)")

                Button {
                    withAnimation(reduceMotion ? nil : Motion.sidebar) {
                        if isDiffMaximized { isDiffMaximized = false }
                        isDiffCollapsed = true
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(GPType.meta)
                        .foregroundStyle(AppPalette.inkMuted)
                }
                .buttonStyle(.plain)
                .help("Đóng khung Diff (⌘3)")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(AppPalette.surface)

            if let commit = model.selectedCommit {
                VStack(alignment: .leading, spacing: 4) {
                    Text(commit.message)
                        .font(GPType.control)
                    HStack(spacing: 6) {
                        Text("\(commit.author) · \(commitDate(commit.date))").lineLimit(1)
                        Spacer()
                        Button("Sao chép SHA") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(commit.id, forType: .string)
                        }
                        .buttonStyle(.borderless)
                        .font(GPType.meta)
                    }
                    .font(GPType.meta)
                    .foregroundStyle(AppPalette.inkMuted)

                    if !commit.parents.isEmpty {
                        Text("Commit cha: \(commit.parents.map { String($0.prefix(10)) }.joined(separator: ", "))")
                            .help(commit.parents.joined(separator: "\n"))
                            .textSelection(.enabled)
                            .font(GPType.mono)
                            .foregroundStyle(AppPalette.inkMuted)
                    }
                }
                .padding(10)
                .background(AppPalette.subtleFill)
            }

            Hairline()

            if model.selectedFile == nil && model.selectedCommit == nil {
                EmptyState(symbol: "doc.text.magnifyingglass", title: "Chưa chọn gì", message: "Chọn một file hoặc commit để xem thay đổi.") { EmptyView() }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                GeometryReader { pane in
                    ScrollView([.horizontal, .vertical]) {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            let lines = model.diff.components(separatedBy: "\n")
                            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                                diffLineView(line, width: pane.size.width)
                            }
                        }
                        .padding(.vertical, Space.s)
                        .frame(minWidth: pane.size.width, minHeight: pane.size.height, alignment: .topLeading)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func diffLineView(_ line: String, width: CGFloat) -> some View {
        let isHunk = line.hasPrefix("@@")
        let isAdd = line.hasPrefix("+") && !line.hasPrefix("+++")
        let isDel = line.hasPrefix("-") && !line.hasPrefix("---")

        let isMeta = ["diff ", "index ", "--- ", "+++ ", "commit ", "Author", "Commit", "Merge: "].contains(where: line.hasPrefix)

        return Text(line.isEmpty ? " " : line)
            .font(.system(size: 12, design: .monospaced))
            .textSelection(.enabled)
            .foregroundStyle(isHunk ? AppPalette.blue : (isAdd ? AppPalette.mint : (isDel ? AppPalette.red : isMeta ? AppPalette.inkMuted : AppPalette.ink)))
            .padding(.horizontal, 10)
            .padding(.vertical, 1.5)
            .frame(minWidth: width, maxWidth: .infinity, alignment: .leading)
            .background(
                isHunk
                    ? AppPalette.blue.opacity(0.10)
                    : (isAdd ? AppPalette.mint.opacity(0.14) : (isDel ? AppPalette.red.opacity(0.14) : Color.clear))
            )
    }

    private var statusBar: some View {
        HStack(spacing: 8) {
            if model.busy {
                ProgressView().controlSize(.small)
            }
            Text(statusText)
                .font(GPType.meta)
                .textSelection(.enabled)
                .lineLimit(2)
            Spacer()
            HStack(spacing: Space.m) {
                keyHint("⌘1", "Cột nhánh")
                keyHint("⌘3", "Diff")
                keyHint("⌘M", "Phóng to")
                keyHint("⌘⏎", "Commit")
            }
        }
        .padding(.horizontal, Space.l)
        .frame(minHeight: 32)
    }

    private func keyHint(_ keys: String, _ text: String) -> some View {
        HStack(spacing: Space.xs) {
            KeyHint(keys: keys)
            Text(text).font(GPType.meta).foregroundStyle(AppPalette.inkMuted)
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(text): \(keys)")
    }
}

struct APIError: Decodable { let code: String?; let message: String? }
struct Envelope<T: Decodable>: Decodable { let success: Bool; let data: T?; let error: APIError? }
struct EmptyData: Decodable { let removed: Bool?; let executionId: String? }
struct PairingData: Decodable { let pairUrl: String }
struct WorkerBundleManifest: Decodable {
    let protocolVersion: Int
    let supportsAutoMerge: Bool
    let sha256: String
    let sizeBytes: Int
}
struct CancelledExecution: Decodable { let executionId: String; let status: String }
enum AppUpdateStep: Int, CaseIterable {
    case download, verify, install, relaunch
    var title: String { ["Tải", "Xác minh", "Cài", "Mở lại"][rawValue] }
}
/// Four lines written by update-app.sh: ok|failed, version, target, reason.
struct AppUpdateResult {
    let succeeded: Bool, version: String, target: String, reason: String
    init?(_ text: String) {
        let lines = text.components(separatedBy: "\n")
        guard lines.count >= 3, ["ok", "failed"].contains(lines[0]) else { return nil }
        succeeded = lines[0] == "ok"; version = lines[1]; target = lines[2]
        reason = lines.dropFirst(3).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
struct UpdateManifest: Decodable {
    let version: String
    let downloadUrl: String
    let sha256: String
    let sizeBytes: Int
}

final class SameOriginRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let original = task.originalRequest?.url, let next = request.url,
              original.originString == next.originString else { completionHandler(nil); return }
        completionHandler(request)
    }
}

struct Account: Identifiable, Decodable, Equatable {
    let id: String
    let name: String
    let username: String?
    let authType: String
    let tokenPreview: String
    let credentialSource: String?
    let expiresAt: String?
}

struct OAuthStart: Decodable { let flowId: String; let authorizeUrl: String }
struct OAuthStatus: Decodable { let status: String; let error: String?; let account: Account? }

struct Worker: Identifiable, Decodable, Equatable {
    let id: String
    let name: String
    let state: String
    let lastHeartbeatAt: String?
    let revokedAt: String?
    let supportsAccountLeases: Bool?
    let supportsAutoMerge: Bool?
    let activeExecutionId: String?
}

struct Rules: Decodable, Equatable {
    let repositories: [String]
    let authorWhitelist: [String]
    let authorBlacklist: [String]?
    let excludeSelf: Bool
    let targetBranches: [String]
    let mergeTargetBranches: [String]?
    let sourceBranches: [String]?
    let titleKeywordsInclude: [String]?
    let titleKeywordsExclude: [String]?
    let ignoreDrafts: Bool
    let ignoreWithConflicts: Bool
    let requireSuccessfulBuild: Bool?
    let minApprovalsNeeded: Int?
}

struct Job: Identifiable, Decodable, Equatable {
    let id: String
    let name: String
    let description: String?
    let enabled: Bool
    let dryRun: Bool
    let autoMergeOnSuccessfulBuild: Bool?
    let intervalSeconds: Int
    let executionMode: String?
    let workerId: String?
    let accountId: String?
    let rules: Rules
    let lastRunAt: String?
}

struct ExecutionLog: Identifiable, Decodable, Equatable {
    let id: String
    let executionId: String
    let jobId: String
    let status: String
    let timestamp: String
    let repository: String?
    let prTitle: String?
    let failureReason: String?
}

struct WorkerRun: Identifiable, Decodable, Equatable {
    var id: String { executionId }
    let executionId: String
    let jobId: String
    let jobName: String
    let workerId: String
    let trigger: String
    let dryRun: Bool?
    let status: String
    let createdAt: String
    let startedAt: String?
    let completedAt: String?
    let result: RunSummary?
}

struct RunSummary: Decodable, Equatable {
    let repositoriesScanned: Int
    let pullRequestsScanned: Int
    let matched: Int
    let approved: Int
    let merged: Int?
    let wouldApprove: Int?
    let skipped: Int
    let failed: Int
    let alreadyApproved: Int
    let failureReason: String?
}

enum SessionDestination: Hashable {
    case local, newAccount, account(String)

    var ownerKey: String? {
        switch self {
        case .local: return "local"
        case .newAccount: return nil
        case .account(let id): return "account:" + id
        }
    }
}

struct BitbucketLoginRequest: Identifiable {
    let id = UUID()
    var pasteFirst = false
    var destination: SessionDestination?
    /// False when an account is renewed from the Accounts tab: the pipeline selection must not move.
    var forPipeline = true
}

struct AccountDraft {
    var id: String?
    var name = ""
    var username = ""
    var authType = "session"
    var token = ""
    var cookie = ""
    var csrfToken = ""
    init() {}
    init(_ account: Account) {
        id = account.id; name = account.name; username = account.username ?? ""; authType = account.authType
    }
    var body: [String: Any] {
        var result: [String: Any] = ["name": name.trimmingCharacters(in: .whitespacesAndNewlines),
                                     "username": username.trimmingCharacters(in: .whitespacesAndNewlines),
                                     "authType": authType]
        if authType == "session" {
            let trimmedCookie = cookie.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedCsrf = csrfToken.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedCookie.isEmpty { result["cookie"] = trimmedCookie }
            if !trimmedCsrf.isEmpty { result["csrfToken"] = trimmedCsrf }
            if !token.isEmpty { result["token"] = token }
        } else {
            if !token.isEmpty { result["token"] = token }
        }
        return result
    }
}

struct JobDraft {
    var id: String?
    var name = ""
    var description = ""
    var workerId = ""
    var accountId = ""
    var intervalSeconds = 60
    var enabled = true
    var dryRun = true
    var autoMergeOnSuccessfulBuild = false
    var repositories = ""
    var authors = ""
    var blockedAuthors = ""
    var targetBranches = "dev"
    var mergeTargetBranches = ""
    var sourceBranches = ""
    var titleIncludes = ""
    var titleExcludes = ""
    var excludeSelf = true
    var ignoreDrafts = true
    var ignoreConflicts = true
    var minApprovals = 0
    init() {}
    init(_ job: Job) {
        id = job.id; name = job.name; description = job.description ?? ""; workerId = job.workerId ?? ""; accountId = job.accountId ?? ""
        intervalSeconds = job.intervalSeconds; enabled = job.enabled; dryRun = job.dryRun
        autoMergeOnSuccessfulBuild = job.autoMergeOnSuccessfulBuild ?? false
        repositories = job.rules.repositories.joined(separator: ", ")
        authors = job.rules.authorWhitelist.joined(separator: ", ")
        blockedAuthors = (job.rules.authorBlacklist ?? []).joined(separator: ", ")
        targetBranches = job.rules.targetBranches.joined(separator: ", ")
        mergeTargetBranches = (job.rules.mergeTargetBranches ?? []).joined(separator: ", ")
        sourceBranches = (job.rules.sourceBranches ?? []).joined(separator: ", ")
        titleIncludes = (job.rules.titleKeywordsInclude ?? []).joined(separator: ", ")
        titleExcludes = (job.rules.titleKeywordsExclude ?? []).joined(separator: ", ")
        excludeSelf = job.rules.excludeSelf; ignoreDrafts = job.rules.ignoreDrafts
        ignoreConflicts = job.rules.ignoreWithConflicts
        minApprovals = job.rules.minApprovalsNeeded ?? 0
    }
    private func values(_ text: String) -> [String] {
        text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
    var body: [String: Any] {
        ["name": name.trimmingCharacters(in: .whitespacesAndNewlines), "description": description,
         "workerId": workerId,
         "accountId": accountId, "executionMode": "worker", "intervalSeconds": intervalSeconds,
         "enabled": enabled, "dryRun": dryRun, "autoMergeOnSuccessfulBuild": autoMergeOnSuccessfulBuild,
         "rules": ["repositories": values(repositories), "authorWhitelist": values(authors),
                   "authorBlacklist": values(blockedAuthors), "excludeSelf": excludeSelf,
                   "targetBranches": values(targetBranches), "mergeTargetBranches": values(mergeTargetBranches), "sourceBranches": values(sourceBranches),
                   "titleKeywordsInclude": values(titleIncludes), "titleKeywordsExclude": values(titleExcludes),
                   "ignoreDrafts": ignoreDrafts, "ignoreWithConflicts": ignoreConflicts,
                   "requireSuccessfulBuild": true, "minApprovalsNeeded": minApprovals]]
    }
}

struct PipelineConfig: Codable, Equatable {
    var repository: String = "msm-software/digifact-utilities"
    var branch: String = "devops"
    var authType: String = "account" // "account" | "session" | "token"
    var selectedAccountId: String = ""
    var username: String = ""
    var token: String = ""
    var cookie: String = ""
    var csrfToken: String = ""
}

struct PipelineTriggerLog: Identifiable, Codable {
    var id: String = UUID().uuidString
    var timestamp: String
    var env: String // dev, qc, uat, demo
    var action: String // start, stop, restart-all, restart-service
    var services: String // All, Database, or service name
    var status: String // SUCCESS, FAILED, PENDING
    var buildNumber: Int?
    var pipelineUuid: String?
    var pipelineUrl: String?
    var message: String
}

struct ServerActionConfirmation: Identifiable {
    var id: String { "\(env)-\(action)-\(services)" }
    let env: String
    let action: String
    let services: String
    let serviceName: String?
    let title: String
    let message: String
}

struct AlertInfo: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    let isSuccess: Bool
    let url: String?
}

let kAvailableServices: [String] = [
    "core-fe",
    "core-identity",
    "core-laboratory",
    "core-manufacturing",
    "core-masterdata",
    "core-notification",
    "core-quality",
    "core-report",
    "core-superset",
    "core-usermanagement",
    "core-warehouse",
    "kong-gateway",
    "kong-gateway-int"
]

// MARK: - Unsuccessful PRs & Build Status Models

struct PRBuildStatusItem: Identifiable, Codable {
    var id: String { uuid ?? (key + "-" + name) }
    var key: String = ""
    var name: String = ""
    var state: String = "" // "FAILED", "STOPPED", "INPROGRESS", "SUCCESSFUL", "PAUSED"
    var description: String?
    var url: String?
    var uuid: String?
    var created_on: String?
    var updated_on: String?
    var type: String?

    var kind: PRBuildKind { PRBuildKind.summarize([state]) }
    var isFailed: Bool { kind == .failed }
    var isPaused: Bool { kind == .paused }
    var isInProgress: Bool { kind == .running }
    var isSuccess: Bool { kind == .success }

}

struct PRPollInfo {
    var loading = false
    var updated: Date?
    var error = ""
}

struct UnsuccessfulPullRequest: Identifiable, Codable {
    let id: Int
    var title: String
    var description: String?
    let repository: String
    var sourceBranch: String
    var targetBranch: String
    var commitHash: String?
    var authorName: String
    var authorAvatar: String?
    let htmlUrl: String
    var createdDate: String
    var updatedDate: String
    var builds: [PRBuildStatusItem] = []
    var summaryState: String = "FAILED" // "FAILED", "PAUSED", "INPROGRESS"
    var statusReason: String = ""
    var key: PRKey { PRKey(repository: repository, number: id) }

    var isFailed: Bool {
        builds.contains { $0.isFailed } || summaryState == "FAILED"
    }

    var isPaused: Bool {
        builds.contains { $0.isPaused } || summaryState == "PAUSED"
    }

    var isInProgress: Bool {
        builds.contains { $0.isInProgress } || PRBuildKind.summarize([summaryState]) == .running
    }

    var failedCount: Int { builds.filter { $0.isFailed }.count }
    var pausedCount: Int { builds.filter { $0.isPaused }.count }
    var inProgressCount: Int { builds.filter { $0.isInProgress }.count }
    var successCount: Int { builds.filter { $0.isSuccess }.count }
}

enum VpnConnectionStatus: String {
    case connected = "CONNECTED"
    case reconnecting = "RECONNECTING"
    case disconnected = "DISCONNECTED"
    case checking = "CHECKING"
}

@MainActor final class AppModel: ObservableObject {
    @Published var server = UserDefaults.standard.string(forKey: "controlPlaneOrigin") ?? "https://bot.approve.mymind.bond"
    @Published var password = ""
    @Published var rememberPassword = true
    @Published var authenticated = false
    @Published var busy = false
    @Published var needsReauth = false
    @Published var message = "" { didSet { messageIsError = false } }
    @Published private(set) var messageIsError = false
    /// A saved password is being used to sign in; the app shell is already on screen.
    @Published private(set) var restoring = false
    /// Why the control plane cannot be reached right now. Data already on screen stays.
    @Published private(set) var connectionIssue = ""
    @Published private(set) var lastRefreshAt: Date?
    private var restoreTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private var lastResumeAt = Date.distantPast
    private var networkWasDown = false
    @Published var accounts: [Account] = []
    @Published var oauthMessage = ""
    @Published var oauthConnecting = false
    @Published var workers: [Worker] = []
    @Published var jobs: [Job] = []
    @Published var logs: [ExecutionLog] = []
    @Published var runs: [WorkerRun] = []
    @Published var runHistoryAvailable = true
    @Published var selectedWorkerId = ""
    @Published var historyError = ""
    @Published var historyLoading = false
    @Published var availableUpdate: UpdateManifest?
    @Published var updateBusy = false
    @Published var updateMessage = ""
    @Published private(set) var updateStep: AppUpdateStep?
    @Published private(set) var updateChecking = false
    @Published var pipelineConfig = PipelineConfig()
    @Published var teamsConfig = TeamsNotificationConfig()
    @Published var teamsStatus = "Chưa bật thông báo Teams"
    @Published var teamsNotices: [TeamsPRNotice] = []
    @Published var teamsBusy = false
    @Published var jiraTestMessage = ""
    @Published var jiraTesting = false
    @Published var jiraSyncRecords: [JiraPRSyncRecord] = []
    @Published var jiraSyncStatus = "Đồng bộ link PR và Fix Version vào Jira"
    private var jiraCommentsNextAt: [String:Date] = [:]
    private var jiraSyncNextAt = Date.distantPast
    private let jiraSyncLedger = JiraPRSyncLedger(url: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("GitPulse/jira-pr-sync.json"))
    private var teamsNextPollAt = Date.distantPast
    private let teamsClient = TeamsMessageClient()
    private let jiraIssueClient = JiraIssueClient()
    private let teamsLedger = TeamsNoticeLedger(url: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("GitPulse/teams-merge-notifications.json"))
    @Published var pipelineLogs: [PipelineTriggerLog] = []
    @Published var pipelineBusy = false
    @Published var pipelineStatusMessage = ""
    @Published var lastTriggeredLog: PipelineTriggerLog?
    @Published var pipelineTestMessage = ""
    @Published var pipelineTesting = false
    @Published var pipelineConsoleLogs: [String] = []
    @Published var executionAlertResult: AlertInfo? = nil
    // MARK: - Unsuccessful PRs & Build States
    @Published var unsuccessfulPRs: [UnsuccessfulPullRequest] = []
    @Published var prsLoading = false
    @Published var prsError = ""
    @Published var selectedPRId: Int? = nil
    @Published var selectedPRRepo: String? = nil
    @Published var prPollInfo: [PRKey: PRPollInfo] = [:]
    @Published var prRegistryError = ""
    var prDetailsVisible = false
    private var prSchedule = PRPollSchedule()
    private var terminalPRs = Set<PRKey>()
    private var prIdentity: String?
    private var resolvedPRIdentity: (config: PipelineConfig, identity: String, uuid: UUID)?
    private var prIdentityRetryAt = Date.distantPast
    private var prGeneration = 0
    private var prDetailAt: [PRKey: Date] = [:]
    private var prFullAt: [PRKey: Date] = [:]
    private var prNextPollAt: [PRKey: Date] = [:]
    private var prDiscoveryUntil: [PRKey: Date] = [:]
    private var prPipelineCache: [String: (String, PRBuildKind, String)] = [:]
    private var prPipelineKinds: [PRKey: PRBuildKind] = [:]
    private var prPipelineURLs: [PRKey: Set<String>] = [:]
    private let prReader = PRReadClient()
    private let prStoppedStepClient = PRStoppedStepClient()
    private var prRecoveryBusy = false
    private var prRecoveryAt: [PRKey: Date] = [:]
    private var prRecoveryCooldownUntil = Date.distantPast
    private var prRecoveryScanAt = Date.distantPast
    private var prRecoveryScanRepos = Set<String>()
    private var prRecoveryScanConfig: PipelineConfig?
    private var prRecoveryScanBlocked = true
    private let prRecoveryLedger = PRRecoveryLedger(url: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("GitPulse/stopped-step-recovery.json"))
    private let prRegistry: PRCreationRegistry = {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("GitPulse", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return PRCreationRegistry(url: folder.appendingPathComponent("app-created-prs.json"))
    }()
    // MARK: - FortiClient VPN & Reconnect State
    @Published var vpnGatewayIp: String = UserDefaults.standard.string(forKey: "vpnGatewayIp") ?? "115.78.233.162"
    @Published var vpnAutoReconnect: Bool = UserDefaults.standard.object(forKey: "vpnAutoReconnect") as? Bool ?? true
    @Published var vpnStatus: VpnConnectionStatus = .checking
    /// Separate because it changes every 2 s: only the number in Settings redraws, not the window.
    let vpnLatency = VpnLatency()
    @Published var vpnTunnelIp: String? = nil
    @Published var vpnTunnelInterface: String? = nil
    @Published var vpnReconnectAttempts: Int = 0
    @Published var vpnStatusMessage: String = "Đang kiểm tra kết nối VPN..."
    @Published var vpnProbing: Bool = false
    @Published var isUserManualDisconnect: Bool = false
    private let pathMonitor = NWPathMonitor()
    private let pathMonitorQueue = DispatchQueue(label: "com.hungnv.vpn-path-monitor")
    private var historyGeneration = 0
    private var historyWorkerId = ""
    private lazy var controlPlane = ControlPlaneSession(
        savedPassword: { [weak self] in self?.savedPassword() },
        transport: { [session] request in
            let (data, response) = try await session.data(for: request)
            return .init(data: data, status: (response as? HTTPURLResponse)?.statusCode ?? 500)
        })
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .always
        return URLSession(configuration: configuration, delegate: SameOriginRedirects(), delegateQueue: nil)
    }()
    let bitbucketLoginSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        return URLSession(configuration: configuration, delegate: SameOriginRedirects(), delegateQueue: nil)
    }()
    private let pipelineSession: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 45
        return URLSession(configuration: configuration)
    }()

    private var passwordKeychainQuery: [String: Any]? {
        guard let origin else { return nil }
        return [kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "com.hungnv.bitbucket-pr-approver.owner",
                kSecAttrAccount as String: origin.originString]
    }

    init() {
        loadPipelineConfig()
        loadTeamsConfig()
        // Known before the first frame, so a remembered password never flashes the sign-in form.
        restoring = hasSavedPassword
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor [weak self] in
                guard let self else { return }
                if online && networkWasDown { await resume() }
                networkWasDown = !online
                await checkVpnHealth()
            }
        }
        pathMonitor.start(queue: pathMonitorQueue)
    }

    private func report(_ error: Error) {
        message = Self.describe(error)
        messageIsError = true
    }

    private static func describe(_ error: Error) -> String {
        guard let error = error as? URLError else { return error.localizedDescription }
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed: return "Mất kết nối mạng. App sẽ tự thử lại."
        case .timedOut: return "Server không phản hồi kịp. App sẽ tự thử lại."
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed: return "Không kết nối được tới server. App sẽ tự thử lại."
        default: return error.localizedDescription
        }
    }

    var hasSavedPassword: Bool { savedPassword() != nil }

    private func savedPassword() -> String? {
        guard let origin else { return nil }
        let vaultKey = "owner_password:" + origin.originString
        if let vaulted = AppSecureVault.get(vaultKey), !vaulted.isEmpty {
            return vaulted
        }
        guard var query = passwordKeychainQuery else { return nil }
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let str = String(data: data, encoding: .utf8) else { return nil }
        AppSecureVault.set(vaultKey, value: str)
        return str
    }

    private func storePassword(_ value: String) throws {
        guard let origin else { return }
        let vaultKey = "owner_password:" + origin.originString
        AppSecureVault.set(vaultKey, value: value)
        if let query = passwordKeychainQuery {
            SecItemDelete(query as CFDictionary)
            var item = query
            item[kSecValueData as String] = Data(value.utf8)
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            _ = SecItemAdd(item as CFDictionary, nil)
        }
    }

    /// Signs in with the saved password and keeps trying while the server or network is down.
    func restoreLogin() {
        guard !authenticated, let origin, let saved = savedPassword() else { restoring = false; return }
        restoring = true
        restoreTask?.cancel()
        restoreTask = Task {
            var delay = 2
            while !Task.isCancelled {
                do {
                    switch try await controlPlane.signIn(origin: origin, password: saved) {
                    case .accepted:
                        enter()
                        return
                    case .rejected:
                        restoring = false
                        message = "Mật khẩu đã lưu không còn đúng. Nhập lại mật khẩu để tiếp tục."
                        messageIsError = true
                        return
                    case .unavailable(let reply):
                        connectionIssue = Self.failureText(reply, path: "")
                    }
                } catch {
                    if Task.isCancelled { return }
                    connectionIssue = Self.describe(error)
                }
                try? await Task.sleep(for: .seconds(delay))
                delay = min(delay * 2, 30)
            }
        }
    }

    /// Leaves the automatic sign-in to type another password or server address.
    func showLoginForm() {
        restoreTask?.cancel()
        controlPlane.forget()
        restoring = false
        connectionIssue = ""
    }

    private func enter() {
        authenticated = true; needsReauth = false; restoring = false; connectionIssue = ""
        Task { await refresh() }
        Task { await fetchUnsuccessfulPRs() }
    }

    /// After sleep or a network change: old sockets are dead and the session has probably expired.
    func resume() async {
        guard Date().timeIntervalSince(lastResumeAt) > 3 else { return }
        lastResumeAt = Date()
        await session.flush()
        if restoring { restoreLogin(); return }
        guard authenticated, !needsReauth else { return }
        await refresh()
        await fetchUnsuccessfulPRs()
    }

    private var origin: URL? {
        guard let url = URL(string: server), let scheme = url.scheme?.lowercased(),
              let host = url.host?.lowercased(), url.user == nil, url.password == nil,
              (url.path.isEmpty || url.path == "/"), url.query == nil, url.fragment == nil else { return nil }
        guard scheme == "https" || (scheme == "http" && ["localhost", "127.0.0.1", "::1"].contains(host)) else { return nil }
        return url
    }

    static let installLocation = URL(fileURLWithPath: "/Applications/GitPulse.app", isDirectory: true)
    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0" }
    private static let updateResultFile = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("GitPulse/update-result.txt")

    /// Tells how the update that restarted the app ended.
    func reportFinishedUpdate() {
        guard let text = try? String(contentsOf: Self.updateResultFile, encoding: .utf8) else { return }
        try? FileManager.default.removeItem(at: Self.updateResultFile)
        guard let result = AppUpdateResult(text) else { return }
        if result.succeeded {
            message = "Đã cập nhật lên \(result.version) · \(result.target)"
        } else {
            message = "Chưa cài được bản \(result.version), app vẫn là bản cũ. \(result.reason)"
            messageIsError = true
        }
    }

    /// `manual` also reports "nothing new" and failures; the background check stays silent.
    func checkForUpdate(manual: Bool = false) async {
        guard !updateChecking else { return }
        updateChecking = true
        defer { updateChecking = false }
        if manual { updateMessage = "" }
        do {
            let found = try await fetchUpdate()
            if let found { availableUpdate = found }
            else if manual { updateMessage = "Bạn đang dùng bản mới nhất (\(Self.version))." }
        } catch {
            if manual { updateMessage = "Chưa kiểm tra được bản mới. " + Self.describe(error) }
        }
    }

    private func fetchUpdate() async throws -> UpdateManifest? {
        guard !updateBusy, let base = origin,
              let url = URL(string: "/api/mac-app/latest", relativeTo: base)?.absoluteURL else { return nil }
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 4096,
              let envelope = try? JSONDecoder().decode(Envelope<UpdateManifest>.self, from: data),
                  envelope.success, let manifest = envelope.data,
                  manifest.version.range(of: #"^\d+\.\d+\.\d+$"#, options: .regularExpression) != nil,
                                    (manifest.downloadUrl == "/downloads/Bitbucket-PR-Approver-\(manifest.version)-macOS.zip" ||
                   manifest.downloadUrl == "/downloads/GitPulse-\(manifest.version)-macOS.zip"),
                  manifest.sha256.range(of: #"^[a-fA-F0-9]{64}$"#, options: .regularExpression) != nil,
                  (100_000...100_000_000).contains(manifest.sizeBytes) else { throw updateError("Server trả thông tin bản mới không hợp lệ.") }
        return manifest.version.compare(Self.version, options: .numeric) == .orderedDescending ? manifest : nil
    }

    /// Always installs the one copy in /Applications, wherever this copy was opened from.
    func installUpdate() async {
        guard !updateBusy, let manifest = availableUpdate, let base = origin,
              let url = URL(string: manifest.downloadUrl, relativeTo: base)?.absoluteURL,
              url.originString == base.originString else { return }
        updateBusy = true
        updateMessage = ""
        updateStep = .download
        do {
            let target = Self.installLocation
            guard let bundledHelper = Bundle.main.url(forResource: "update-app", withExtension: "sh") else {
                throw updateError("Bản app hiện tại thiếu trình cập nhật. Hãy tải bản mới từ website.")
            }
            let ownPID = ProcessInfo.processInfo.processIdentifier
            if NSRunningApplication.runningApplications(withBundleIdentifier: "com.hungnv.bitbucket-pr-approver.mac")
                .contains(where: { $0.processIdentifier != ownPID && $0.bundleURL?.path == target.path }) {
                throw updateError("Một cửa sổ GitPulse khác đang chạy từ \(target.path). Thoát nó rồi thử lại.")
            }
            let stage = FileManager.default.temporaryDirectory.appendingPathComponent("bitbucket-pr-update-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
            let helper = stage.appendingPathComponent("update-app.sh")
            try FileManager.default.copyItem(at: bundledHelper, to: helper)
            // Before downloading: a folder we cannot write to must not cost a download.
            do { try await runTool("/bin/zsh", [helper.path, "--preflight", target.path]) }
            catch { throw updateError("Không ghi được vào \(target.path). App vẫn là bản cũ. \(error.localizedDescription)") }

            let (downloaded, response) = try await session.download(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw updateError("Tải bản cập nhật thất bại. Thử lại sau ít phút.") }
            let archive = stage.appendingPathComponent("update.zip")
            try FileManager.default.moveItem(at: downloaded, to: archive)

            updateStep = .verify
            let intact = try await Task.detached {
                let bytes = try Data(contentsOf: archive)
                return bytes.count == manifest.sizeBytes &&
                    SHA256.hash(data: bytes).map({ String(format: "%02x", $0) }).joined() == manifest.sha256.lowercased()
            }.value
            guard intact else { throw updateError("File tải về không khớp SHA-256. Không cài đặt.") }
            let unpacked = stage.appendingPathComponent("unpacked", isDirectory: true)
            try FileManager.default.createDirectory(at: unpacked, withIntermediateDirectories: false)
            try await runTool("/usr/bin/ditto", ["-xk", archive.path, unpacked.path])
            let candidatePulse = unpacked.appendingPathComponent("GitPulse.app", isDirectory: true)
            let candidateLegacy = unpacked.appendingPathComponent("Bitbucket PR Approver.app", isDirectory: true)
            let candidate = FileManager.default.fileExists(atPath: candidatePulse.path) ? candidatePulse : candidateLegacy
            guard let bundle = Bundle(url: candidate),
                  bundle.bundleIdentifier == "com.hungnv.bitbucket-pr-approver.mac",
                  bundle.infoDictionary?["CFBundleShortVersionString"] as? String == manifest.version else {
                throw updateError("Ứng dụng trong bản tải về không hợp lệ.")
            }
            try await runTool("/usr/bin/codesign", ["--verify", "--deep", "--strict", candidate.path])

            updateStep = .install
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = [helper.path, candidate.path, target.path, String(ownPID), manifest.version,
                                 Bundle.main.bundleURL.path, Self.updateResultFile.path]
            try process.run()
            updateStep = .relaunch
            try? await Task.sleep(for: .milliseconds(600))
            // The helper cannot replace the bundle until this process exits. SwiftUI can keep
            // a sheet alive after terminate(_:) returns, so exit after the verified helper starts.
            Darwin.exit(EXIT_SUCCESS)
        } catch {
            updateMessage = Self.describe(error)
            updateStep = nil
            updateBusy = false
        }
    }

    private func updateError(_ message: String) -> NSError {
        NSError(domain: "App Update", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    private func runTool(_ path: String, _ arguments: [String]) async throws {
        let (status, detail) = try await Task.detached {
            let process = Process()
            let errors = Pipe()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments
            process.standardError = errors
            try process.run()
            let details = errors.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (process.terminationStatus, String(decoding: details, as: UTF8.self))
        }.value
        guard status == 0 else {
            throw updateError(detail.isEmpty ? "Không xác minh được bản cập nhật." : detail.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    private func localWorkerConfiguration() -> (url: URL, keychainAccount: String) {
        let support = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/BitbucketPRWorker")
        let legacy = support.appendingPathComponent("config.json")
        if let data = try? Data(contentsOf: legacy),
           let config = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let saved = config["controlPlaneUrl"] as? String,
           URL(string: saved)?.originString == origin?.originString {
            return (legacy, "default")
        }
        return (support.appendingPathComponent("gui-cloud/config.json"), "gui-cloud")
    }

    /// Views ask for this many times per redraw, so the files are only read again after they change.
    var localWorkerId: String? {
        let support = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/BitbucketPRWorker")
        let stamps = ["config.json", "gui-cloud/config.json"].map { name -> String in
            var info = stat()
            guard stat(support.appendingPathComponent(name).path, &info) == 0 else { return "-" }
            return "\(info.st_ino).\(info.st_size).\(info.st_mtimespec.tv_sec).\(info.st_mtimespec.tv_nsec)"
        }
        let key = ([server] + stamps).joined(separator: "|")
        if let cached = localWorkerCache, cached.key == key { return cached.id }
        let id = readLocalWorkerId()
        localWorkerCache = (key, id)
        return id
    }
    private var localWorkerCache: (key: String, id: String?)?

    private func readLocalWorkerId() -> String? {
        let configURL = localWorkerConfiguration().url
        guard let data = try? Data(contentsOf: configURL),
              let config = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let saved = config["controlPlaneUrl"] as? String,
              URL(string: saved)?.originString == origin?.originString else { return nil }
        return config["workerId"] as? String
    }

    private func call<T: Decodable>(_ method: String, _ path: String, _ body: [String: Any]? = nil, emptyValue: T? = nil) async throws -> T {
        guard let base = origin, let url = URL(string: path, relativeTo: base)?.absoluteURL else {
            throw NSError(domain: "App", code: 1, userInfo: [NSLocalizedDescriptionKey: "Dùng HTTPS, hoặc HTTP trên localhost."])
        }
        var request = URLRequest(url: url, timeoutInterval: method == "GET" ? 20 : 60)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        // Background reads are polled again anyway; only wait for changes the user asked for.
        let (reply, ended) = try await controlPlane.send(request, origin: base, patient: method != "GET") { delay in
            message = "Server Coolify đang tạm ngắt (503), app tự thử lại sau \(delay) giây…"
        }
        if ended && authenticated { needsReauth = true }
        let envelope = try? JSONDecoder().decode(Envelope<T>.self, from: reply.data)
        guard (200..<300).contains(reply.status), envelope?.success == true, let value = envelope?.data ?? emptyValue else {
            throw NSError(domain: "Control Plane", code: reply.status,
                          userInfo: [NSLocalizedDescriptionKey: Self.failureText(reply, path: path)])
        }
        update(\.needsReauth, false)
        return value
    }

    private static func failureText(_ reply: ControlPlaneSession.Reply, path: String) -> String {
        let status = reply.status
        let error = (try? JSONDecoder().decode(Envelope<EmptyData>.self, from: reply.data))?.error
        if status == 404 && path.hasPrefix("/api/accounts") {
            return "Server chưa có API account (HTTP 404). Cần deploy backend mới lên Coolify rồi thử lại."
        }
        if error?.code == "WORKER_MAY_STILL_BE_RUNNING" {
            return "Worker có thể vẫn đang xử lý lượt này. Restart Worker trên Mac, đợi heartbeat mới rồi thử hủy lại."
        }
        if error?.code == "JOB_EXECUTION_ACTIVE" {
            return "Job còn lượt chạy đang hoạt động. Vào Lịch sử chạy để hủy lượt treo an toàn trước khi xóa job."
        }
        if error?.code == "AUTH_INVALID" { return "Sai mật khẩu. Kiểm tra lại rồi thử lần nữa." }
        if reply.isSessionExpired { return "Phiên đăng nhập đã hết hạn. Hãy đăng nhập lại." }
        if reply.isProxyOutage { return "Server Coolify đang tạm ngắt (HTTP 503). Đợi khoảng 30 giây rồi thử lại." }
        if let text = error?.message { return "HTTP \(status): \(text)" }
        return "Server trả HTTP \(status) hoặc dữ liệu không hợp lệ. Vui lòng kiểm tra backend."
    }

    /// From the sign-in form.
    func login() async {
        guard !busy else { return }
        guard let origin else {
            message = "Dùng HTTPS, hoặc HTTP trên localhost."; messageIsError = true
            return
        }
        busy = true; message = ""
        defer { busy = false }
        let entered = password
        controlPlane.forget()
        do {
            switch try await controlPlane.signIn(origin: origin, password: entered.isEmpty ? nil : entered) {
            case .accepted: break
            case .rejected(let reply), .unavailable(let reply):
                message = entered.isEmpty && reply.isSessionExpired ? "Nhập mật khẩu để đăng nhập." : Self.failureText(reply, path: "")
                messageIsError = true
                return
            }
            password = ""
            if rememberPassword && !entered.isEmpty {
                do { try storePassword(entered) } catch { report(error) }
            } else if !rememberPassword {
                forgetPassword()
            }
            UserDefaults.standard.set(server, forKey: "controlPlaneOrigin")
            enter()
        } catch { report(error) }
    }

    private func forgetPassword() {
        if let origin { AppSecureVault.remove("owner_password:" + origin.originString) }
        if let query = passwordKeychainQuery { SecItemDelete(query as CFDictionary) }
    }

    /// For timers: skips when a refresh is already running.
    /// The timers write the same values again and again; only a real change may redraw the window.
    private func update<Value: Equatable>(_ path: ReferenceWritableKeyPath<AppModel, Value>, _ value: Value) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }

    func refreshIfIdle() async {
        guard refreshTask == nil, !busy else { return }
        await refresh()
    }

    /// Refreshes never overlap; a caller that arrives during one still gets data read after its own change.
    func refresh() async {
        while let running = refreshTask { await running.value }
        let task = Task {
            defer { refreshTask = nil }
            await loadAll()
        }
        refreshTask = task
        await task.value
    }

    private func loadAll() async {
        guard authenticated && !needsReauth else { return }
        async let accountList: [Account] = call("GET", "/api/accounts")
        async let workerList: [Worker] = call("GET", "/api/workers")
        async let jobList: [Job] = call("GET", "/api/jobs")
        do {
            let loaded = try await (accountList, workerList, jobList)
            guard authenticated else { return }
            update(\.accounts, loaded.0); update(\.workers, loaded.1); update(\.jobs, loaded.2)
            if pipelineConfig.selectedAccountId.isEmpty, pipelineConfig.cookie.isEmpty, pipelineConfig.token.isEmpty, let first = accounts.first {
                selectAccountAndAutofill(first.id)
            }
            update(\.connectionIssue, "")
            // Shown as HH:mm, so publishing within the same minute would only redraw the window.
            let now = Date()
            if lastRefreshAt.map({ !Calendar.current.isDate($0, equalTo: now, toGranularity: .minute) }) ?? true { lastRefreshAt = now }
        } catch {
            guard authenticated else { return }
            update(\.connectionIssue, Self.describe(error))
        }
        await refreshHistory()
    }

    func refreshHistory() async {
        guard authenticated && !needsReauth else { return }
        historyGeneration += 1
        let generation = historyGeneration
        update(\.historyLoading, runs.isEmpty)
        defer { if generation == historyGeneration { update(\.historyLoading, false) } }
        if selectedWorkerId.isEmpty {
            let localId = localWorkerId
            selectedWorkerId = workers.first(where: { $0.id == localId })?.id ??
                workers.first(where: { $0.revokedAt == nil })?.id ?? ""
        }
        guard !selectedWorkerId.isEmpty else {
            runs = []; logs = []
            historyError = "Chưa có Worker để xem lịch sử. Ghép đôi Mac Worker hoặc chọn Worker trên server."
            return
        }
        let id = selectedWorkerId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? selectedWorkerId
        // Another Worker's history must not stay on screen; the same Worker's does, even when a read fails.
        if historyWorkerId != selectedWorkerId { runs = []; logs = []; historyLoading = true; historyWorkerId = selectedWorkerId }
        var problem = ""
        do {
            let fetched: [WorkerRun] = try await call("GET", "/api/worker-executions?limit=300&workerId=\(id)")
            guard generation == historyGeneration else { return }
            update(\.runs, fetched)
            update(\.runHistoryAvailable, true)
        } catch {
            guard generation == historyGeneration else { return }
            runHistoryAvailable = (error as NSError).code != 404
            problem = Self.describe(error)
        }
        do {
            let fetched: [ExecutionLog] = try await call("GET", "/api/worker-logs?limit=300&workerId=\(id)")
            guard generation == historyGeneration else { return }
            update(\.logs, fetched)
        } catch {
            guard generation == historyGeneration else { return }
            problem = Self.describe(error)
        }
        update(\.historyError, problem)
    }

    func reauthenticate(_ ownerPassword: String) async -> Bool {
        guard let origin else { return false }
        busy = true; defer { busy = false }
        do {
            switch try await controlPlane.signIn(origin: origin, password: ownerPassword.isEmpty ? savedPassword() : ownerPassword) {
            case .accepted: break
            case .rejected(let reply), .unavailable(let reply):
                message = Self.failureText(reply, path: ""); messageIsError = true
                return false
            }
            if rememberPassword && !ownerPassword.isEmpty { try storePassword(ownerPassword) }
            needsReauth = false
            message = "Đã đăng nhập lại."
            Task { await refresh() }
            return true
        } catch {
            report(error)
            return false
        }
    }

    func logout() async {
        restoreTask?.cancel()
        resetQueue()
        queueReviewer = nil; queueRejected = nil; queueReviewerName = ""; queueLog = []
        // The server part must not delay leaving; it also may be unreachable.
        let request = origin.flatMap { URL(string: "/api/session/logout", relativeTo: $0)?.absoluteURL }.map { url in
            var request = URLRequest(url: url, timeoutInterval: 10)
            request.httpMethod = "POST"
            return request
        }
        forgetPassword()
        controlPlane.forget()
        historyGeneration += 1
        historyWorkerId = ""; lastRefreshAt = nil; connectionIssue = ""; restoring = false
        authenticated = false; needsReauth = false; accounts = []; workers = []; jobs = []; logs = []; runs = []; runHistoryAvailable = true; historyError = ""; selectedWorkerId = ""
        message = ""
        if let request { _ = try? await session.data(for: request) }
    }

    func resetServer() {
        server = "https://bot.approve.mymind.bond"
        UserDefaults.standard.removeObject(forKey: "controlPlaneOrigin")
        message = ""
    }

    private func storeAccount(_ draft: AccountDraft) async throws -> Account {
        try await call(draft.id == nil ? "POST" : "PUT", draft.id.map { "/api/accounts/\($0)" } ?? "/api/accounts", draft.body)
    }

    func saveAccount(_ input: AccountDraft) async -> Bool {
        busy = true; defer { busy = false }
        var draft = input
        do {
            var owner = ""
            let changesSession = draft.authType == "session" && !(draft.cookie + draft.csrfToken).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if changesSession {
                draft.cookie = BitbucketSession.cleanCookie(draft.cookie)
                draft.csrfToken = BitbucketSession.cleanCsrf(draft.csrfToken)
                if draft.csrfToken.isEmpty { draft.csrfToken = BitbucketSession.csrf(inCookieHeader: draft.cookie) }
                guard !draft.cookie.isEmpty else { throw BitbucketSession.Failure.noCookie }
                guard !draft.csrfToken.isEmpty else { throw BitbucketSession.Failure.noCsrf }
                do { owner = try await BitbucketSession.identity(cookie: draft.cookie, using: bitbucketLoginSession).uuid }
                catch BitbucketSession.Failure.notSignedIn { throw BitbucketSession.Failure.notSignedIn }
                catch { logConsole("⚠️ Chưa kiểm tra được phiên Bitbucket: \(error.localizedDescription)") }
            }
            let saved = try await storeAccount(draft)
            if changesSession {
                if !owner.isEmpty { Self.rememberSessionOwner(owner, of: .account(saved.id)) }
                storeLocally(accountId: saved.id, cookie: draft.cookie, csrf: draft.csrfToken, token: "")
            } else if !draft.token.isEmpty {
                storeLocally(accountId: saved.id, cookie: "", csrf: "", token: draft.token)
            }
            message = "Đã lưu account. Token được mã hóa trên server và trong kho bảo mật của máy này."
            await refresh(); return true
        } catch { report(error); return false }
    }

    /// Bitbucket user (its public UUID) last saved to each destination; decides when a remembered sign-in may save itself.
    static func sessionOwner(of destination: SessionDestination) -> String? {
        guard let key = destination.ownerKey else { return nil }
        return (UserDefaults.standard.dictionary(forKey: "bitbucketSessionOwners") as? [String: String])?[key]
    }

    private static func rememberSessionOwner(_ uuid: String, of destination: SessionDestination) {
        guard let key = destination.ownerKey else { return }
        var owners = UserDefaults.standard.dictionary(forKey: "bitbucketSessionOwners") as? [String: String] ?? [:]
        owners[key] = uuid
        UserDefaults.standard.set(owners, forKey: "bitbucketSessionOwners")
    }

    private func storeLocally(accountId: String, cookie: String, csrf: String, token: String) {
        saveCredentialsForAccount(accountId, cookie: cookie, csrf: csrf, token: token)
        guard pipelineConfig.authType == "account", pipelineConfig.selectedAccountId == accountId else { return }
        var config = pipelineConfig
        config.cookie = cookie; config.csrfToken = csrf; config.token = token
        savePipelineConfig(config)
    }

    /// Saves a verified session on this Mac, then to the server account that approve jobs use.
    /// Returns a message when the server part failed.
    func saveBitbucketSession(_ session: BitbucketSession, identity: BitbucketSession.Identity,
                              to destination: SessionDestination, forPipeline: Bool) async -> String? {
        func use(accountId: String) {
            Self.rememberSessionOwner(identity.uuid, of: accountId.isEmpty ? .local : .account(accountId))
            if forPipeline {
                rememberManualCredentials()
                var config = pipelineConfig
                config.authType = accountId.isEmpty ? "session" : "account"
                config.selectedAccountId = accountId
                config.cookie = session.cookie; config.csrfToken = session.csrfToken; config.token = ""
                savePipelineConfig(config)
            }
            if !accountId.isEmpty { storeLocally(accountId: accountId, cookie: session.cookie, csrf: session.csrfToken, token: "") }
        }
        var draft = AccountDraft()
        switch destination {
        case .local:
            use(accountId: "")
            pipelineStatusMessage = "Đã lưu phiên của \(identity.displayName) trên máy này."
            logConsole("✅ \(pipelineStatusMessage)")
            return nil
        case .newAccount:
            draft.name = String("Bitbucket - \(identity.displayName)".prefix(100))
        case .account(let id):
            guard let account = accounts.first(where: { $0.id == id }) else { return "Account này không còn trong danh sách. Hãy chọn account khác." }
            draft = AccountDraft(account)
            use(accountId: id)
        }
        draft.authType = "session"; draft.cookie = session.cookie; draft.csrfToken = session.csrfToken
        do {
            let saved = try await storeAccount(draft)
            use(accountId: saved.id)
            pipelineStatusMessage = "Đã lưu phiên của \(identity.displayName) vào account \(saved.name)."
            logConsole("✅ \(pipelineStatusMessage)")
            await refresh()
            return nil
        } catch {
            if destination == .newAccount { use(accountId: "") }
            logConsole("⚠️ Đã lưu phiên trên máy, nhưng server chưa nhận: \(error.localizedDescription)")
            return "Đã lưu trên máy này, nhưng server chưa nhận nên job approve vẫn dùng phiên cũ. \(error.localizedDescription)"
        }
    }

    func connectBitbucket(accountId: String? = nil) async {
        guard !oauthConnecting else { return }
        oauthConnecting = true
        oauthMessage = "Đang mở Bitbucket để cấp quyền…"
        defer { oauthConnecting = false }
        do {
            let input: [String: Any] = accountId.map { ["accountId": $0] } ?? [:]
            let flow: OAuthStart = try await call("POST", "/api/accounts/oauth/start", input)
            guard let url = URL(string: flow.authorizeUrl), url.scheme == "https", url.host == "bitbucket.org",
                  NSWorkspace.shared.open(url) else {
                oauthMessage = "Không mở được trang Bitbucket. Kiểm tra trình duyệt mặc định."
                return
            }
            for _ in 0..<150 {
                try await Task.sleep(for: .seconds(2))
                let state: OAuthStatus = try await call("GET", "/api/accounts/oauth/status/\(flow.flowId)")
                if state.status == "complete" {
                    await refresh()
                    oauthMessage = "Đã kết nối \(state.account?.name ?? "Bitbucket"). Chọn account này khi tạo job."
                    return
                }
                if state.status == "failed" {
                    oauthMessage = state.error ?? "Kết nối Bitbucket thất bại. Thử lại."
                    return
                }
            }
            oauthMessage = "Hết thời gian chờ. Bấm Kết nối Bitbucket để thử lại."
        } catch { oauthMessage = error.localizedDescription }
    }

    func deleteAccount(_ id: String) async {
        do {
            let _: EmptyData = try await call("DELETE", "/api/accounts/\(id)")
            await refresh()
        } catch { report(error) }
    }

    func saveJob(_ draft: JobDraft) async -> Bool {
        guard !draft.accountId.isEmpty, !draft.workerId.isEmpty else { message = "Chọn account và Mac Worker."; return false }
        guard draft.workerId == localWorkerId else { message = "Chỉ được chọn Worker đã ghép trên Mac này."; return false }
        busy = true; defer { busy = false }
        do {
            let path = draft.id.map { "/api/jobs/\($0)" } ?? "/api/jobs"
            let _: Job = try await call(draft.id == nil ? "POST" : "PUT", path, draft.body)
            message = draft.dryRun ? "Đã lưu job ở chế độ Dry Run." : "Đã lưu job chạy thật."
            await refresh(); return true
        } catch { report(error); return false }
    }

    func runJob(_ job: Job) async {
        guard job.executionMode == "worker", let workerId = job.workerId,
              workerId == localWorkerId, !(job.accountId ?? "").isEmpty else {
            message = "Job này chưa gắn account và Worker của Mac này. Bấm Thiết lập Mac để chuyển từ chế độ Server; không chạy trên Coolify."
            return
        }
        do {
            let _: EmptyData = try await call("POST", "/api/jobs/\(job.id)/run-now", [:], emptyValue: EmptyData(removed: nil, executionId: nil))
            message = job.dryRun
                ? "Đã chạy mô phỏng trên Mac. Dry Run không gửi lệnh approve lên Bitbucket; xem kết quả trong Logs."
                : "Đã đưa lệnh approve thật đến Worker trên Mac này; xem trạng thái trong Logs."
            await refresh()
        } catch { report(error) }
    }

    func toggle(_ job: Job) async {
        do {
            let _: Job = try await call("POST", "/api/jobs/\(job.id)/toggle", ["enabled": !job.enabled])
            await refresh()
        } catch { report(error) }
    }

    func deleteJob(_ job: Job) async {
        do {
            let _: EmptyData = try await call("DELETE", "/api/jobs/\(job.id)")
            await refresh()
        } catch { report(error) }
    }

    func cancelStuckRun(_ run: WorkerRun) async {
        busy = true
        defer { busy = false }
        do {
            let _: CancelledExecution = try await call("POST", "/api/worker-executions/\(run.executionId)/cancel-stuck", [:])
            message = "Đã đánh dấu lượt chạy bị treo là thất bại. Hãy kiểm tra PR trên Bitbucket trước khi chạy lại hoặc xóa job."
            await refreshHistory()
        } catch { report(error) }
    }

    private func runProcess(_ executable: URL, _ arguments: [String], environment: [String: String]? = nil) async throws {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        if let environment { process.environment = ProcessInfo.processInfo.environment.merging(environment) { _, new in new } }
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        let status = await Task.detached { process.waitUntilExit(); return process.terminationStatus }.value
        if status != 0 { throw NSError(domain: "Worker", code: Int(status), userInfo: [NSLocalizedDescriptionKey: "Thiết lập Worker thất bại (mã \(status)). Kiểm tra VPN, HTTPS và Apple Command Line Tools."]) }
    }

    func connectWorker() async {
        guard let origin else { message = "Dùng HTTPS hoặc localhost."; return }
        busy = true; message = "Đang chuẩn bị Worker…"
        do {
            let home = FileManager.default.homeDirectoryForCurrentUser
            let oldPackageAgent = home.appendingPathComponent("Library/LaunchAgents/com.hungnv.bitbucket-pr-worker.plist")
            let oldPackageApp = URL(fileURLWithPath: "/Applications/Bitbucket PR Worker.app")
            if FileManager.default.fileExists(atPath: oldPackageAgent.path) || FileManager.default.fileExists(atPath: oldPackageApp.path) {
                throw NSError(domain: "Worker", code: 7, userInfo: [NSLocalizedDescriptionKey: "LaunchAgent của Worker .pkg đang tồn tại. Hãy dừng/gỡ Worker cũ trước để tránh chạy hai bản cùng lúc."])
            }
            let existingSupport = home.appendingPathComponent("Library/Application Support/BitbucketPRWorker")
            let terminalPID = existingSupport.appendingPathComponent("terminal-pid")
            if let raw = try? String(contentsOf: terminalPID, encoding: .utf8), let pid = Int32(raw.trimmingCharacters(in: .whitespacesAndNewlines)), kill(pid, 0) == 0 {
                throw NSError(domain: "Worker", code: 6, userInfo: [NSLocalizedDescriptionKey: "Worker đang chạy trong Terminal. Đóng cửa sổ đó trước khi bật chạy nền."])
            }
            let app = home.appendingPathComponent("Applications/Bitbucket PR Worker Portable.app")
            let resources = app.appendingPathComponent("Contents/Resources")
            let pinnedOrigin = resources.appendingPathComponent("control-plane-origin")
            let protocolVersion = resources.appendingPathComponent("control-plane-protocol")
            let bundle = resources.appendingPathComponent("worker-bundle.mjs")
            let manifest: WorkerBundleManifest = try await call("GET", "/api/worker-installer/bootstrap/bundle-manifest")
            guard manifest.protocolVersion == 4, manifest.supportsAutoMerge,
                  manifest.sha256.range(of: #"^[a-fA-F0-9]{64}$"#, options: .regularExpression) != nil,
                  (100_000...20_000_000).contains(manifest.sizeBytes) else {
                throw NSError(domain: "Worker", code: 8, userInfo: [NSLocalizedDescriptionKey: "Server chưa phục vụ Worker có auto-merge. Đợi Coolify cập nhật rồi thử lại."])
            }
            func installedBundleMatches() -> Bool {
                guard let data = try? Data(contentsOf: bundle), data.count == manifest.sizeBytes else { return false }
                let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                return digest == manifest.sha256.lowercased()
            }
            var setupNeeded = true
            if FileManager.default.fileExists(atPath: pinnedOrigin.path) {
                let saved = try String(contentsOf: pinnedOrigin, encoding: .utf8)
                guard URL(string: saved)?.originString == origin.originString else {
                    throw NSError(domain: "Worker", code: 3, userInfo: [NSLocalizedDescriptionKey: "Portable Worker hiện dùng server khác. Không tự ghi đè launcher cũ."])
                }
                setupNeeded = (try? String(contentsOf: protocolVersion, encoding: .utf8)) != "4" || !installedBundleMatches()
            }
            if setupNeeded {
                if let localId = localWorkerId,
                   workers.first(where: { $0.id == localId })?.activeExecutionId != nil {
                    throw NSError(domain: "Worker", code: 9, userInfo: [NSLocalizedDescriptionKey: "Worker đang xử lý job. Đợi lượt hiện tại kết thúc trước khi cập nhật bundle."])
                }
                guard let setup = Bundle.main.resourceURL?.appendingPathComponent("portable-setup.sh") else { throw NSError(domain: "Worker", code: 4) }
                try await runProcess(URL(fileURLWithPath: "/bin/zsh"), [setup.path, origin.originString, manifest.sha256.lowercased()])
                guard installedBundleMatches() else {
                    throw NSError(domain: "Worker", code: 10, userInfo: [NSLocalizedDescriptionKey: "Bundle Worker sau khi cài không khớp bản server. Thử lại khi Coolify ổn định."])
                }
            }
            let workerConfiguration = localWorkerConfiguration()
            let configURL = workerConfiguration.url
            let support = configURL.deletingLastPathComponent()
            let node = resources.appendingPathComponent("node")
            let helper = resources.appendingPathComponent("keychain-helper")
            let env = ["BITBUCKET_WORKER_DATA_DIR": support.path, "BITBUCKET_WORKER_KEYCHAIN_HELPER": helper.path,
                       "BITBUCKET_WORKER_KEYCHAIN_ACCOUNT": workerConfiguration.keychainAccount]
            if FileManager.default.fileExists(atPath: configURL.path) {
                let raw = try Data(contentsOf: configURL)
                let config = try JSONSerialization.jsonObject(with: raw) as? [String: Any]
                guard let current = config?["controlPlaneUrl"] as? String,
                      URL(string: current)?.originString == origin.originString else {
                    throw NSError(domain: "Worker", code: 5, userInfo: [NSLocalizedDescriptionKey: "Mac đã ghép với server khác. Không tự thay thế pairing."])
                }
            } else {
                let pairing: PairingData = try await call("POST", "/api/workers/pairing-sessions", ["controlPlaneUrl": origin.originString])
                try await runProcess(node, [bundle.path, "--pair-url", pairing.pairUrl], environment: env)
            }
            if !setupNeeded, let localId = localWorkerId,
               workers.contains(where: { $0.id == localId && $0.state == "ONLINE" && $0.supportsAutoMerge == true }) {
                message = "Worker đã là bản mới và đang online; không cần khởi động lại."
                busy = false
                return
            }
            let label = "com.hungnv.bitbucket-pr-approver.gui-worker"
            let agents = home.appendingPathComponent("Library/LaunchAgents")
            let logsDir = home.appendingPathComponent("Library/Logs/BitbucketPRWorker")
            try FileManager.default.createDirectory(at: agents, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: logsDir, withIntermediateDirectories: true)
            let plistURL = agents.appendingPathComponent("\(label).plist")
            let plist: [String: Any] = ["Label": label, "ProgramArguments": [node.path, bundle.path],
                                        "EnvironmentVariables": env, "RunAtLoad": true, "KeepAlive": true,
                                        "ThrottleInterval": 10,
                                        "StandardOutPath": logsDir.appendingPathComponent("gui-worker.log").path,
                                        "StandardErrorPath": logsDir.appendingPathComponent("gui-worker-error.log").path]
            let bytes = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try bytes.write(to: plistURL, options: .atomic)
            let domain = "gui/\(getuid())"
            try? await runProcess(URL(fileURLWithPath: "/bin/launchctl"), ["bootout", domain, plistURL.path])
            try await runProcess(URL(fileURLWithPath: "/bin/launchctl"), ["bootstrap", domain, plistURL.path])
            let config = try JSONSerialization.jsonObject(with: Data(contentsOf: configURL)) as? [String: Any]
            let pairedWorkerId = config?["workerId"] as? String
            var ready = false
            for _ in 0..<6 {
                await refresh()
                if modelWorkerReady(pairedWorkerId) { ready = true; break }
                try await Task.sleep(nanoseconds: 2_000_000_000)
            }
            message = ready
                ? "Worker đã ghép đôi và chạy nền, tự khởi động sau khi đăng nhập Mac."
                : "Worker đã được bật nền, đang chờ heartbeat. Bấm Làm mới sau vài giây để kiểm tra."
        } catch { report(error) }
        busy = false
    }

    func restartWorker() async {
        guard localWorkerId != nil else { message = "Mac này chưa ghép Worker."; return }
        let label = "com.hungnv.bitbucket-pr-approver.gui-worker"
        let plist = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
        guard FileManager.default.fileExists(atPath: plist.path) else {
            message = "Không tìm thấy LaunchAgent của Worker. Bấm Kiểm tra / cập nhật Worker để cài lại."
            return
        }
        busy = true; message = "Đang khởi động lại Worker…"
        do {
            try await runProcess(URL(fileURLWithPath: "/bin/launchctl"),
                                 ["kickstart", "-k", "gui/\(getuid())/\(label)"])
            try await Task.sleep(nanoseconds: 2_000_000_000)
            await refresh()
            message = "Đã yêu cầu khởi động lại Worker. Lượt đang chạy có thể có kết quả chưa xác định; xem Lịch sử chạy trước khi chạy lại."
        } catch { report(error) }
        busy = false
    }

    private func modelWorkerReady(_ id: String?) -> Bool {
        workers.contains { $0.id == id && $0.supportsAccountLeases == true }
    }

    // MARK: - Bitbucket Pipelines for ECS Environment Control

    private var pipelineKeychainQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.hungnv.bitbucket-pr-approver.pipelines",
         kSecAttrAccount as String: "pipeline-secrets"]
    }

    private func accountCredentialsQuery(for accountId: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.hungnv.bitbucket-pr-approver.account-creds",
         kSecAttrAccount as String: accountId]
    }

    func loadCredentialsForAccount(_ accountId: String) -> [String: String]? {
        guard !accountId.isEmpty else { return nil }
        let vaultKey = "account_creds:" + accountId
        if let jsonStr = AppSecureVault.get(vaultKey),
           let data = jsonStr.data(using: .utf8),
           let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String] {
            return dict
        }
        var query = accountCredentialsQuery(for: accountId)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
           let data = result as? Data,
           let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String] {
            if let jsonStr = String(data: data, encoding: .utf8) {
                AppSecureVault.set(vaultKey, value: jsonStr)
            }
            return dict
        }
        return nil
    }

    func saveCredentialsForAccount(_ accountId: String, cookie: String, csrf: String, token: String = "") {
        guard !accountId.isEmpty else { return }
        let dict: [String: String] = [
            "cookie": sanitizeCookie(cookie),
            "csrfToken": sanitizeCsrf(csrf),
            "token": token
        ]
        if let data = try? JSONSerialization.data(withJSONObject: dict) {
            if let jsonStr = String(data: data, encoding: .utf8) {
                AppSecureVault.set("account_creds:" + accountId, value: jsonStr)
            }
            let query = accountCredentialsQuery(for: accountId)
            SecItemDelete(query as CFDictionary)
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            _ = SecItemAdd(item as CFDictionary, nil)
        }
    }

    private static let manualCredentialsId = "manual"

    /// Credentials typed without an account would be lost when an account is selected.
    private func rememberManualCredentials() {
        let config = pipelineConfig
        guard config.authType != "account" || config.selectedAccountId.isEmpty,
              !(config.cookie + config.token).isEmpty else { return }
        saveCredentialsForAccount(Self.manualCredentialsId, cookie: config.cookie, csrf: config.csrfToken, token: config.token)
    }

    /// Fills in the credentials of the account a config points at, never those of the previous account.
    func resolvingAccountCredentials(_ config: PipelineConfig) -> PipelineConfig {
        guard config.authType == "account",
              pipelineConfig.authType != "account" || pipelineConfig.selectedAccountId != config.selectedAccountId else { return config }
        var result = config
        let saved = loadCredentialsForAccount(config.selectedAccountId.isEmpty ? Self.manualCredentialsId : config.selectedAccountId) ?? [:]
        result.cookie = saved["cookie"] ?? ""
        result.csrfToken = saved["csrfToken"] ?? ""
        result.token = saved["token"] ?? ""
        return result
    }

    func applyPipelineDraft(_ draft: PipelineConfig) {
        let resolved = resolvingAccountCredentials(draft)
        rememberManualCredentials()
        savePipelineConfig(resolved)
    }

    func selectAccountAndAutofill(_ accountId: String) {
        var config = pipelineConfig
        config.selectedAccountId = accountId
        config.authType = "account"
        applyPipelineDraft(config)
        let name = accounts.first(where: { $0.id == accountId })?.name ?? accountId
        if accountId.isEmpty {
            pipelineStatusMessage = "Đã bỏ chọn account."
        } else if hasValidPipelineAuth() {
            pipelineStatusMessage = "Đã nạp thông tin xác thực của account \(name)."
            logConsole("✅ \(pipelineStatusMessage)")
        } else {
            pipelineStatusMessage = "Account \(name) chưa có phiên trên máy này. Hãy bấm Đăng nhập Bitbucket."
            logConsole("⚠️ \(pipelineStatusMessage)")
        }
    }

    func loadPipelineConfig() {
        var cfg = PipelineConfig()
        let ud = UserDefaults.standard
        if let repo = ud.string(forKey: "bb_pipeline_repo"), !repo.isEmpty { cfg.repository = repo }
        if let branch = ud.string(forKey: "bb_pipeline_branch"), !branch.isEmpty {
            cfg.branch = branch == "main" ? "devops" : branch
        } else {
            cfg.branch = "devops"
        }
        if let auth = ud.string(forKey: "bb_pipeline_auth_type"), !auth.isEmpty { cfg.authType = auth }
        if let user = ud.string(forKey: "bb_pipeline_username") { cfg.username = user }
        if let accId = ud.string(forKey: "bb_pipeline_acc_id") { cfg.selectedAccountId = accId }

        var loadedFromVault = false
        if let jsonStr = AppSecureVault.get("pipeline_secrets"),
           let data = jsonStr.data(using: .utf8),
           let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String] {
            cfg.token = dict["token"] ?? ""
            cfg.cookie = dict["cookie"] ?? ""
            cfg.csrfToken = dict["csrfToken"] ?? ""
            loadedFromVault = true
        }

        if !loadedFromVault {
            var query = pipelineKeychainQuery
            query[kSecReturnData as String] = true
            query[kSecMatchLimit as String] = kSecMatchLimitOne
            var result: CFTypeRef?
            if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
               let data = result as? Data,
               let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String] {
                cfg.token = dict["token"] ?? ""
                cfg.cookie = dict["cookie"] ?? ""
                cfg.csrfToken = dict["csrfToken"] ?? ""
                if let jsonStr = String(data: data, encoding: .utf8) {
                    AppSecureVault.set("pipeline_secrets", value: jsonStr)
                }
            } else {
                cfg.csrfToken = ""
            }
        }
        pipelineConfig = cfg
        loadPipelineLogs()
    }

    func sanitizeCookie(_ raw: String) -> String {
        var c = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if c.lowercased().hasPrefix("cookie:") {
            if let idx = c.firstIndex(of: ":") {
                c = String(c[c.index(after: idx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        if (c.hasPrefix("\"") && c.hasSuffix("\"")) || (c.hasPrefix("'") && c.hasSuffix("'")) {
            c = String(c.dropFirst().dropLast())
        }
        return c.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func sanitizeCsrf(_ raw: String) -> String {
        var c = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if c.lowercased().hasPrefix("x-csrftoken:") {
            if let idx = c.firstIndex(of: ":") {
                c = String(c[c.index(after: idx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        if (c.hasPrefix("\"") && c.hasSuffix("\"")) || (c.hasPrefix("'") && c.hasSuffix("'")) {
            c = String(c.dropFirst().dropLast())
        }
        return c.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func savePipelineConfig(_ cfg: PipelineConfig) {
        var cleanCfg = cfg
        cleanCfg.cookie = sanitizeCookie(cfg.cookie)
        cleanCfg.csrfToken = sanitizeCsrf(cfg.csrfToken)
        let sameAccount = pipelineConfig.authType == "account" && pipelineConfig.selectedAccountId == cleanCfg.selectedAccountId
        pipelineConfig = cleanCfg
        let ud = UserDefaults.standard
        ud.set(cleanCfg.repository, forKey: "bb_pipeline_repo")
        ud.set(cleanCfg.branch, forKey: "bb_pipeline_branch")
        ud.set(cleanCfg.authType, forKey: "bb_pipeline_auth_type")
        ud.set(cleanCfg.username, forKey: "bb_pipeline_username")
        ud.set(cleanCfg.selectedAccountId, forKey: "bb_pipeline_acc_id")

        if cleanCfg.authType == "account", sameAccount, !cleanCfg.selectedAccountId.isEmpty {
            saveCredentialsForAccount(cleanCfg.selectedAccountId, cookie: cleanCfg.cookie, csrf: cleanCfg.csrfToken, token: cleanCfg.token)
        }

        let secrets: [String: String] = [
            "token": cleanCfg.token,
            "cookie": cleanCfg.cookie,
            "csrfToken": cleanCfg.csrfToken
        ]
        if let data = try? JSONSerialization.data(withJSONObject: secrets) {
            if let jsonStr = String(data: data, encoding: .utf8) {
                AppSecureVault.set("pipeline_secrets", value: jsonStr)
            }
            SecItemDelete(pipelineKeychainQuery as CFDictionary)
            var item = pipelineKeychainQuery
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(item as CFDictionary, nil)
        }
    }

    func loadPipelineLogs() {
        if let data = UserDefaults.standard.data(forKey: "bb_pipeline_logs"),
           let logs = try? JSONDecoder().decode([PipelineTriggerLog].self, from: data) {
            pipelineLogs = logs
        }
    }

    func appendPipelineLog(_ log: PipelineTriggerLog) {
        pipelineLogs.insert(log, at: 0)
        if pipelineLogs.count > 50 { pipelineLogs = Array(pipelineLogs.prefix(50)) }
        if let data = try? JSONEncoder().encode(pipelineLogs) {
            UserDefaults.standard.set(data, forKey: "bb_pipeline_logs")
        }
    }

    func clearPipelineLogs() {
        pipelineLogs.removeAll()
        UserDefaults.standard.removeObject(forKey: "bb_pipeline_logs")
    }

    func hasValidPipelineAuth() -> Bool {
        let hasCookie = !sanitizeCookie(pipelineConfig.cookie).isEmpty
        let hasToken = !pipelineConfig.token.isEmpty
        if pipelineConfig.authType == "account" {
            let hasAcc = !pipelineConfig.selectedAccountId.isEmpty
            return hasAcc && (hasToken || hasCookie)
        } else if pipelineConfig.authType == "session" {
            return hasCookie
        } else {
            return hasToken
        }
    }

    func logConsole(_ message: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        let timestamp = formatter.string(from: Date())
        let line = "[\(timestamp)] \(message)"
        pipelineConsoleLogs.insert(line, at: 0)
        if pipelineConsoleLogs.count > 100 {
            pipelineConsoleLogs = Array(pipelineConsoleLogs.prefix(100))
        }
    }

    func triggerEnvironmentPipeline(env: String, action: String, services: String) async {
        let variables: [[String: String]] = [
            ["key": "App", "value": "digifact"],
            ["key": "Action", "value": action],
            ["key": "Env", "value": env],
            ["key": "Services", "value": services]
        ]
        await triggerBitbucketPipeline(
            pattern: "start-stop-environment",
            variables: variables,
            env: env,
            action: action,
            serviceDetail: services == "All" ? "Tất cả dịch vụ" : "Chỉ Database"
        )
    }

    func triggerRestartAllServices(env: String) async {
        let variables: [[String: String]] = [
            ["key": "App", "value": "digifact"],
            ["key": "Env", "value": env]
        ]
        await triggerBitbucketPipeline(
            pattern: "restart-all-services",
            variables: variables,
            env: env,
            action: "restart-all",
            serviceDetail: "Toàn bộ ECS Services"
        )
    }

    func triggerRestartOneService(env: String, service: String) async {
        let variables: [[String: String]] = [
            ["key": "Service", "value": service],
            ["key": "Env", "value": env]
        ]
        await triggerBitbucketPipeline(
            pattern: "restart-one-service",
            variables: variables,
            env: env,
            action: "restart-service",
            serviceDetail: service
        )
    }

    func testPipelineConnection(config: PipelineConfig) async {
        pipelineTesting = true
        pipelineTestMessage = "Đang kiểm tra quyền truy cập Pipelines..."
        defer { pipelineTesting = false }

        let repo = config.repository.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "msm-software/digifact-utilities"
            : config.repository.trimmingCharacters(in: .whitespacesAndNewlines)

        let endpoint = bitbucketAPIBase(config) + "/repositories/\(repo)/pipelines/?pagelen=1"

        guard let url = URL(string: endpoint) else {
            pipelineTestMessage = "URL repository không hợp lệ: \(endpoint)"
            return
        }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        applyAuth(to: &req, config: config, repo: repo)

        do {
            let (data, response) = try await pipelineSession.data(for: req)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 500
            if code >= 200 && code < 300 {
                pipelineTestMessage = "Kết nối thành công! Đã xác thực với Bitbucket Pipelines (HTTP \(code))."
                logConsole("✅ Kiểm tra kết nối thành công (HTTP \(code))")
            } else {
                let errText = String(data: data, encoding: .utf8) ?? ""
                var dMsg = errText
                if let errJson = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let errObj = errJson["error"] as? [String: Any] {
                    let m = errObj["message"] as? String ?? ""
                    let d = errObj["detail"] as? String ?? ""
                    dMsg = d.isEmpty ? m : "\(m): \(d)"
                }
                pipelineTestMessage = "Xác thực thất bại (HTTP \(code)): \(dMsg.prefix(120))"
                logConsole("❌ Xác thực thất bại (HTTP \(code)): \(dMsg.prefix(150))")
            }
        } catch {
            pipelineTestMessage = "Lỗi kết nối: \(error.localizedDescription)"
            logConsole("❌ Lỗi kết nối test: \(error.localizedDescription)")
        }
    }

    fileprivate func usesBitbucketSession(_ config: PipelineConfig) -> Bool {
        let hasCookie = !sanitizeCookie(config.cookie).isEmpty
        if config.authType == "account" {
            if accounts.first(where: { $0.id == config.selectedAccountId })?.authType == "session", hasCookie { return true }
            return config.token.isEmpty && hasCookie
        }
        return config.authType == "session" || (hasCookie && config.authType != "token")
    }

    fileprivate func bitbucketAPIBase(_ config: PipelineConfig) -> String {
        usesBitbucketSession(config) ? BitbucketSession.apiBase : "https://api.bitbucket.org/2.0"
    }

    fileprivate func applyAuth(to req: inout URLRequest, config: PipelineConfig, repo: String) {
        req.httpShouldHandleCookies = false
        if usesBitbucketSession(config) {
            BitbucketSession.applyHeaders(to: &req, cookie: sanitizeCookie(config.cookie), csrfToken: sanitizeCsrf(config.csrfToken),
                                          referer: "https://bitbucket.org/\(repo)/pipelines")
            req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/154.0.0.0 Safari/537.36", forHTTPHeaderField: "user-agent")
            return
        }
        guard !config.token.isEmpty else { return }
        var user = config.username
        if config.authType == "account",
           let accountUser = accounts.first(where: { $0.id == config.selectedAccountId })?.username, !accountUser.isEmpty {
            user = accountUser
        }
        if user.isEmpty {
            req.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        } else {
            let auth = Data("\(user):\(config.token)".utf8).base64EncodedString()
            req.setValue("Basic \(auth)", forHTTPHeaderField: "Authorization")
        }
    }

    private func triggerBitbucketPipeline(pattern: String, variables: [[String: String]], env: String, action: String, serviceDetail: String) async {
        pipelineBusy = true
        let actLabel = action == "start" ? "BẬT" : action == "stop" ? "TẮT" : "RESTART"
        logConsole("🚀 Bắt đầu gửi lệnh: \(actLabel) \(env.uppercased()) (\(serviceDetail))...")

        let nowFormatter = DateFormatter()
        nowFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZ"
        let nowStr = nowFormatter.string(from: Date())
        var logItem = PipelineTriggerLog(
            timestamp: nowStr,
            env: env,
            action: action,
            services: serviceDetail,
            status: "PENDING",
            buildNumber: nil,
            pipelineUuid: nil,
            pipelineUrl: nil,
            message: "Đang gửi lệnh đến Bitbucket Pipelines..."
        )

        let repo = pipelineConfig.repository.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "msm-software/digifact-utilities"
            : pipelineConfig.repository.trimmingCharacters(in: .whitespacesAndNewlines)
        let branch = pipelineConfig.branch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "main"
            : pipelineConfig.branch.trimmingCharacters(in: .whitespacesAndNewlines)

        let cleanCookie = sanitizeCookie(pipelineConfig.cookie)
        let hasToken = !pipelineConfig.token.isEmpty
        let endpoint = bitbucketAPIBase(pipelineConfig) + "/repositories/\(repo)/pipelines/"

        if cleanCookie.isEmpty && !hasToken {
            let msg = "Thiếu thông tin xác thực Bitbucket! Vui lòng bấm 'Đăng nhập Bitbucket' hoặc 'Dán Cookie' để hoàn tất xác thực."
            logItem.status = "FAILED"
            logItem.message = msg
            logConsole("❌ \(msg)")
            appendPipelineLog(logItem)
            lastTriggeredLog = logItem
            pipelineStatusMessage = msg
            executionAlertResult = AlertInfo(title: "Chưa có xác thực Bitbucket", message: msg, isSuccess: false, url: nil)
            pipelineBusy = false
            return
        }

        guard let url = URL(string: endpoint) else {
            let msg = "URL repository không hợp lệ: \(endpoint)"
            logItem.status = "FAILED"
            logItem.message = msg
            logConsole("❌ \(msg)")
            appendPipelineLog(logItem)
            lastTriggeredLog = logItem
            pipelineStatusMessage = msg
            executionAlertResult = AlertInfo(title: "Lỗi URL", message: msg, isSuccess: false, url: nil)
            pipelineBusy = false
            return
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        applyAuth(to: &req, config: pipelineConfig, repo: repo)

        let payload: [String: Any] = [
            "target": [
                "type": "pipeline_ref_target",
                "ref_type": "branch",
                "ref_name": branch,
                "selector": [
                    "type": "custom",
                    "pattern": pattern
                ]
            ],
            "variables": variables
        ]

        logConsole("📡 POST \(endpoint)")
        logConsole("📦 Pattern: \(pattern), Branch: \(branch)")
        let varSummary = variables.map { "\($0["key"] ?? "")=\($0["value"] ?? "")" }.joined(separator: ", ")
        logConsole("📋 Variables: [\(varSummary)]")

        do {
            req.httpBody = try JSONSerialization.data(withJSONObject: payload)
            let (data, response) = try await pipelineSession.data(for: req)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 500

            if code == 201 || code == 200 {
                var buildNum: Int? = nil
                var uuidStr: String? = nil
                if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    buildNum = json["build_number"] as? Int
                    uuidStr = json["uuid"] as? String
                }
                if uuidStr == nil, let loc = (response as? HTTPURLResponse)?.allHeaderFields["Location"] as? String ?? (response as? HTTPURLResponse)?.allHeaderFields["location"] as? String {
                    if let lastComp = loc.split(separator: "/").last {
                        uuidStr = String(lastComp)
                    }
                }

                logItem.status = "SUCCESS"
                logItem.buildNumber = buildNum
                logItem.pipelineUuid = uuidStr
                if let buildNum {
                    logItem.pipelineUrl = "https://bitbucket.org/\(repo)/pipelines/results/\(buildNum)"
                } else if let uuidStr {
                    let clean = uuidStr.replacingOccurrences(of: "{", with: "").replacingOccurrences(of: "}", with: "")
                    logItem.pipelineUrl = "https://bitbucket.org/\(repo)/pipelines/results/\(clean)"
                } else {
                    logItem.pipelineUrl = "https://bitbucket.org/\(repo)/pipelines"
                }

                logItem.message = "Đã kích hoạt pipeline \(actLabel) \(env.uppercased()) thành công (HTTP \(code))."
                pipelineStatusMessage = logItem.message
                logConsole("🎉 THÀNH CÔNG! Bitbucket HTTP \(code) · Build #\(buildNum.map { String($0) } ?? "Mới")")
                if let pUrl = logItem.pipelineUrl {
                    logConsole("🔗 \(pUrl)")
                }

                executionAlertResult = AlertInfo(
                    title: "🎉 Kích hoạt thành công!",
                    message: "Pipeline \(actLabel) \(env.uppercased()) (\(serviceDetail)) đã được tạo trên Bitbucket (HTTP \(code)).\nBuild: #\(buildNum.map { String($0) } ?? "Mới")",
                    isSuccess: true,
                    url: logItem.pipelineUrl
                )
            } else {
                let errText = String(data: data, encoding: .utf8) ?? "HTTP \(code)"
                var detailMsg = errText
                if let errJson = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let errObj = errJson["error"] as? [String: Any] {
                    let m = errObj["message"] as? String ?? ""
                    let d = errObj["detail"] as? String ?? ""
                    detailMsg = d.isEmpty ? m : "\(m): \(d)"
                }
                logItem.status = "FAILED"
                logItem.message = "Bitbucket trả mã HTTP \(code): \(detailMsg.prefix(150))"
                pipelineStatusMessage = "Kích hoạt pipeline thất bại: HTTP \(code)"
                logConsole("❌ Bitbucket trả HTTP \(code): \(detailMsg.prefix(180))")
                if code == 401 || code == 403 {
                    logConsole("💡 Gợi ý: Phiên xác thực có thể đã hết hạn. Hãy kiểm tra lại Account hoặc dán Cookie mới.")
                }

                executionAlertResult = AlertInfo(
                    title: "❌ Kích hoạt thất bại (HTTP \(code))",
                    message: "Bitbucket phản hồi:\n\(detailMsg.prefix(250))",
                    isSuccess: false,
                    url: nil
                )
            }
        } catch {
            logItem.status = "FAILED"
            logItem.message = "Lỗi mạng hoặc kết nối: \(error.localizedDescription)"
            pipelineStatusMessage = logItem.message
            logConsole("❌ Lỗi mạng: \(error.localizedDescription)")
            executionAlertResult = AlertInfo(
                title: "❌ Lỗi kết nối",
                message: "Không thể gửi request: \(error.localizedDescription)",
                isSuccess: false,
                url: nil
            )
        }

        appendPipelineLog(logItem)
        lastTriggeredLog = logItem
        pipelineBusy = false
    }

    // MARK: - FortiClient VPN & Reconnect Capabilities

    func toggleVpnAutoReconnect() {
        vpnAutoReconnect.toggle()
        UserDefaults.standard.set(vpnAutoReconnect, forKey: "vpnAutoReconnect")
        logConsole(vpnAutoReconnect ? "🟢 [VPN] Đã BẬT tự động kết nối lại khi mất VPN." : "⚪ [VPN] Đã TẮT tự động kết nối lại.")
        if vpnAutoReconnect && vpnStatus == .disconnected {
            isUserManualDisconnect = false
            Task { await manualReconnectVpn() }
        }
    }

    func cancelVpnReconnect() {
        vpnStatus = .disconnected
        vpnReconnectAttempts = 0
        isUserManualDisconnect = true
        vpnStatusMessage = "Đã dừng kết nối lại VPN."
        logConsole("⏹️ [VPN] Người dùng đã hủy tiến trình kết nối lại.")
        Task { await runConnectorScript(action: "disconnect") }
    }

    func manualDisconnectVpn() async {
        isUserManualDisconnect = true
        vpnStatus = .disconnected
        vpnReconnectAttempts = 0
        vpnStatusMessage = "Đã chủ động ngắt kết nối theo yêu cầu."
        logConsole("🔌 [VPN] Người dùng chủ động ngắt kết nối VPN.")
        await runConnectorScript(action: "disconnect")
    }

    func checkVpnHealth() async {
        guard !vpnProbing && vpnStatus != .reconnecting else { return }

        let gateway = vpnGatewayIp
        let probe = await probeVpnGateway(host: gateway, port: 443, timeoutSeconds: 1.0)
        let tunnel = getActiveVpnTunnelInfo()

        vpnLatency.set(probe.reachable ? probe.latencyMs : nil)
        update(\.vpnTunnelIp, tunnel.ip)
        update(\.vpnTunnelInterface, tunnel.interface)

        if tunnel.hasTunnel, let ip = tunnel.ip, !ip.isEmpty {
            update(\.vpnStatus, .connected)
            update(\.vpnReconnectAttempts, 0)
            update(\.isUserManualDisconnect, false)
            update(\.vpnStatusMessage, "FortiClient VPN đã kết nối an toàn [\(tunnel.interface ?? "utun"): \(ip)]")
        } else {
            // Tunnel is down
            if isUserManualDisconnect {
                update(\.vpnStatus, .disconnected)
                update(\.vpnReconnectAttempts, 0)
                update(\.vpnStatusMessage, "Đã ngắt kết nối theo yêu cầu. Bấm nút nguồn để kết nối lại.")
            } else if vpnAutoReconnect {
                logConsole("⚡ [VPN] Phát hiện mất kết nối VPN! Đang tự động kết nối lại...")
                await executeReconnectFlow(manual: false)
            } else {
                update(\.vpnStatus, .disconnected)
                update(\.vpnReconnectAttempts, 0)
                update(\.vpnStatusMessage, "VPN ngắt kết nối. Tự động kết nối lại đang TẮT. Bấm nút để kết nối thủ công.")
            }
        }
    }

    func manualReconnectVpn() async {
        isUserManualDisconnect = false
        await executeReconnectFlow(manual: true)
    }

    private func executeReconnectFlow(manual: Bool) async {
        guard !vpnProbing else { return }
        vpnProbing = true
        defer { vpnProbing = false }

        vpnStatus = .reconnecting
        let maxAttempts = manual ? 1 : 3

        for attempt in 1...maxAttempts {
            if vpnStatus != .reconnecting {
                // User clicked cancel
                await runConnectorScript(action: "disconnect")
                return
            }

            vpnReconnectAttempts = attempt
            vpnStatusMessage = "Đang kết nối lại chạy ẩn (Lần \(attempt)/\(maxAttempts))..."
            logConsole("🔄 [VPN] Bắt đầu kết nối lại ở chế độ chạy ẩn (Lần \(attempt)/\(maxAttempts))...")

            // 1. Dispatch headless connect command via node script
            await runConnectorScript(action: "connect")

            // 2. Poll every 1.0s up to 6 seconds for tunnel to appear
            for _ in 1...6 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if vpnStatus != .reconnecting {
                    await runConnectorScript(action: "disconnect")
                    return
                }

                let tunnel = getActiveVpnTunnelInfo()
                if tunnel.hasTunnel, let ip = tunnel.ip, !ip.isEmpty {
                    let probe = await probeVpnGateway(host: vpnGatewayIp, port: 443, timeoutSeconds: 1.0)
                    vpnStatus = .connected
                    vpnReconnectAttempts = 0
                    isUserManualDisconnect = false
                    vpnTunnelIp = ip
                    vpnTunnelInterface = tunnel.interface
                    vpnLatency.set(probe.reachable ? probe.latencyMs : nil)
                    let msText = probe.reachable ? " (\(String(format: "%.1f", probe.latencyMs)) ms)" : ""
                    vpnStatusMessage = "FortiClient VPN đã kết nối an toàn [\(tunnel.interface ?? "utun"): \(ip)]\(msText)"
                    logConsole("✅ [VPN] Đã kết nối lại thành công tới \(vpnGatewayIp) [\(ip)]!")
                    return
                }
            }

            if attempt < maxAttempts {
                vpnStatusMessage = "Chưa nhận IP tunnel. Thử lại sau 3s (Lần \(attempt + 1)/\(maxAttempts))..."
                logConsole("⚠️ [VPN] Lần \(attempt) chưa thông tunnel. Chuẩn bị thử lại...")
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }

        // All attempts finished without connection
        vpnStatus = .disconnected
        vpnReconnectAttempts = 0
        vpnStatusMessage = "Không thể tự kết nối sau \(maxAttempts) lần thử. Bấm nút nguồn để thử lại."
        logConsole("❌ [VPN] Tự động kết nối không thành công sau \(maxAttempts) lần thử.")
    }

    func openFortiClientApp() {
        let url = URL(fileURLWithPath: "/Applications/FortiClient.app")
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, err in
            Task { @MainActor in
                if let err {
                    self.logConsole("⚠️ Không thể mở FortiClient: \(err.localizedDescription)")
                } else {
                    self.logConsole("🚀 Đã mở ứng dụng FortiClient")
                }
            }
        }
    }

    private func runConnectorScript(action: String) async {
        var scriptPath = Bundle.main.path(forResource: "forticlient_connector", ofType: "js")
        if scriptPath == nil {
            let devPath = "/Users/hungnv/DigifactoryBTM/bitbucket-pr-approver/macos-app/Assets/forticlient_connector.js"
            if FileManager.default.fileExists(atPath: devPath) {
                scriptPath = devPath
            }
        }
        guard let path = scriptPath else {
            logConsole("⚠️ Không tìm thấy script forticlient_connector.js")
            return
        }

        let nodeExecutable = FileManager.default.fileExists(atPath: "/usr/local/bin/node")
            ? "/usr/local/bin/node"
            : (FileManager.default.fileExists(atPath: "/opt/homebrew/bin/node") ? "/opt/homebrew/bin/node" : "/usr/bin/node")

        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: nodeExecutable)
                p.arguments = [path, action]
                let pipe = Pipe()
                p.standardOutput = pipe
                p.standardError = pipe
                do {
                    try p.run()
                    // Read first: a full pipe would block the script and this wait forever.
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    p.waitUntilExit()
                    let out = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    if !out.isEmpty {
                        Task { @MainActor in
                            self.logConsole("📡 [Connector] \(out.prefix(120))")
                        }
                    }
                } catch {
                    Task { @MainActor in
                        self.logConsole("❌ [Connector] Lỗi thực thi: \(error.localizedDescription)")
                    }
                }
                continuation.resume()
            }
        }
    }

    private func probeVpnGateway(host: String, port: Int32 = 443, timeoutSeconds: TimeInterval = 1.5) async -> (reachable: Bool, latencyMs: Double) {
        await withCheckedContinuation { (continuation: CheckedContinuation<(Bool, Double), Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let start = CFAbsoluteTimeGetCurrent()
                var hints = addrinfo(
                    ai_flags: AI_NUMERICHOST,
                    ai_family: AF_INET,
                    ai_socktype: SOCK_STREAM,
                    ai_protocol: IPPROTO_TCP,
                    ai_addrlen: 0,
                    ai_canonname: nil,
                    ai_addr: nil,
                    ai_next: nil
                )
                var res: UnsafeMutablePointer<addrinfo>?
                guard getaddrinfo(host, "\(port)", &hints, &res) == 0, let info = res else {
                    continuation.resume(returning: (false, 0.0))
                    return
                }
                defer { freeaddrinfo(res) }

                let sock = socket(info.pointee.ai_family, info.pointee.ai_socktype, info.pointee.ai_protocol)
                guard sock >= 0 else {
                    continuation.resume(returning: (false, 0.0))
                    return
                }
                defer { close(sock) }

                let flags = fcntl(sock, F_GETFL, 0)
                _ = fcntl(sock, F_SETFL, flags | O_NONBLOCK)

                let connectRes = connect(sock, info.pointee.ai_addr, info.pointee.ai_addrlen)
                if connectRes == 0 {
                    let elapsed = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
                    continuation.resume(returning: (true, elapsed))
                    return
                }
                if errno != EINPROGRESS {
                    continuation.resume(returning: (false, 0.0))
                    return
                }

                var pollFd = pollfd(fd: sock, events: Int16(POLLOUT), revents: 0)
                let pollRes = poll(&pollFd, 1, Int32(timeoutSeconds * 1000))
                if pollRes > 0 && (pollFd.revents & Int16(POLLOUT)) != 0 {
                    var err: Int32 = 0
                    var len = socklen_t(MemoryLayout<Int32>.size)
                    getsockopt(sock, SOL_SOCKET, SO_ERROR, &err, &len)
                    if err == 0 {
                        let elapsed = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
                        continuation.resume(returning: (true, elapsed))
                        return
                    }
                }
                continuation.resume(returning: (false, 0.0))
            }
        }
    }

    // MARK: - Teams production PR notifications (local Mac only)

    private func loadTeamsConfig() {
        if let data = UserDefaults.standard.data(forKey: "teams_merge_config") {
            do { teamsConfig = try JSONDecoder().decode(TeamsNotificationConfig.self, from: data) }
            catch { teamsStatus = "Không đọc được cấu hình Teams; hãy lưu lại cấu hình."; return }
        }
        if let raw = AppSecureVault.get("teams_merge_secrets"), let data = raw.data(using: .utf8),
           let secrets = try? JSONDecoder().decode([String:String].self, from: data) {
            teamsConfig.bearer = secrets["bearer"] ?? ""
            teamsConfig.cookie = secrets["cookie"] ?? ""
            teamsConfig.csrf = secrets["csrf"] ?? ""
            teamsConfig.jiraCredential = secrets["jiraCredential"]
        }
        do {
            teamsNotices = try teamsLedger.all(conversation: teamsConfig.conversation)
            if teamsConfig.enabled { teamsStatus = "Đang chờ lượt quét PR Open vào prod" }
        } catch { teamsStatus = "Không đọc được sổ thông báo Teams; dừng để tránh gửi trùng." }
        do { jiraSyncRecords = try jiraSyncLedger.all() }
        catch { jiraSyncStatus = "Không đọc được sổ đồng bộ Jira; dừng ghi Jira." }
    }

    private var teamsScanInterval: TimeInterval {
        // Reserve headroom in the shared 720 background reads/hour budget.
        max(60, Double(teamsConfig.repositoryList.count * teamsConfig.branchList.count) * 6)
    }

    func saveTeamsConfig(_ draft: TeamsNotificationConfig) {
        guard !teamsBusy else { return }
        do {
            var config = draft
            config.endpoint = config.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
            config.sender = config.sender.trimmingCharacters(in: .whitespacesAndNewlines)
            config.normalizeJiraFields()
            config.bearer = config.bearer.trimmingCharacters(in: .whitespacesAndNewlines)
            if config.bearer.lowercased().hasPrefix("authorization:") { config.bearer = String(config.bearer.dropFirst(14)).trimmingCharacters(in: .whitespaces) }
            if config.bearer.lowercased().hasPrefix("bearer ") { config.bearer = String(config.bearer.dropFirst(7)).trimmingCharacters(in: .whitespaces) }
            config.cookie = sanitizeCookie(config.cookie)
            config.csrfHeader = config.csrfHeader.trimmingCharacters(in: .whitespacesAndNewlines)
            config.csrf = sanitizeCsrf(config.csrf)
            if config.enabled { try config.validate() }
            let raw = String(data: try JSONEncoder().encode(["bearer": config.bearer, "cookie": config.cookie, "csrf": config.csrf, "jiraCredential": config.jiraCredential ?? ""]), encoding: .utf8)!
            AppSecureVault.set("teams_merge_secrets", value: raw)
            guard AppSecureVault.get("teams_merge_secrets") == raw else { throw TeamsNotificationError("Không lưu được credential Teams vào vault.") }
            var publicConfig = config; publicConfig.bearer = ""; publicConfig.cookie = ""; publicConfig.csrf = ""
            publicConfig.jiraCredential = nil
            if config.bearer != teamsConfig.bearer || config.cookie != teamsConfig.cookie || config.csrf != teamsConfig.csrf {
                try teamsLedger.retryRejected(conversation: config.conversation)
            }
            UserDefaults.standard.set(try JSONEncoder().encode(publicConfig), forKey: "teams_merge_config")
            teamsConfig = config; teamsNextPollAt = .distantPast
            jiraCommentsNextAt.removeAll(); jiraSyncNextAt = .distantPast
            try jiraSyncLedger.retryPending()
            teamsStatus = config.enabled ? "Đã lưu. Theo dõi tất cả PR đang Open vào nhánh đích, kể cả PR có sẵn." : "Đã tắt thông báo Teams"
            pollTeamsPRs()
        } catch { teamsStatus = "Không lưu được: " + error.localizedDescription }
    }

    func testJira(config: TeamsNotificationConfig, issue: String) async {
        guard !jiraTesting else { return }
        jiraTesting = true; jiraTestMessage = "Đang kiểm tra đọc ticket Jira; không gửi tin Teams..."
        defer { jiraTesting = false }
        jiraTestMessage = await jiraIssueClient.check(issue: issue, config: config)
    }

    func pollTeamsPRs(force: Bool = false) {
        guard teamsConfig.enabled, authenticated, !needsReauth, !teamsBusy, force || Date() >= teamsNextPollAt else { return }
        teamsBusy = true; teamsNextPollAt = Date().addingTimeInterval(teamsScanInterval)
        Task {
            defer { teamsBusy = false }
            let config = teamsConfig, bbConfig = pipelineConfig
            do {
                try config.validate()
                guard !sanitizeCookie(bbConfig.cookie).isEmpty || !bbConfig.token.isEmpty else {
                    throw TeamsNotificationError("Cấu hình Bitbucket tại Bật/Tắt Server → Cấu hình nâng cao để quét PR.")
                }
                try teamsLedger.retireLegacyPending(conversation: config.conversation)
                let canDeliver = try await deliverTeamsNotices(config)
                var scanErrors: [String] = []
                var observedPRs = 0
                for repo in config.repositoryList {
                    do {
                        for branch in config.branchList {
                            var parts = URLComponents(string: bitbucketAPIBase(bbConfig) + "/repositories/\(repo)/pullrequests")!
                            // Scan existing OPEN PRs as well as newly created ones. Legacy merge
                            // baselines must not exclude a PR merely because it was created earlier.
                            parts.queryItems = [URLQueryItem(name: "state", value: "OPEN"), URLQueryItem(name: "pagelen", value: "50"),
                                URLQueryItem(name: "sort", value: "created_on"),
                                URLQueryItem(name: "q", value: "destination.branch.name=\"\(branch)\"")]
                            let prs = try await teamsBitbucketPages(parts.url!, repo: repo, config: bbConfig)
                            for pr in prs {
                                guard authenticated, !needsReauth, config == teamsConfig, bbConfig == pipelineConfig else { return }
                                guard pr["state"] as? String == "OPEN",
                                      ((pr["destination"] as? [String:Any])?["branch"] as? [String:Any])?["name"] as? String == branch else { continue }
                                guard let number = pr["id"] as? Int, number > 0 else { throw TeamsNotificationError("Bitbucket thiếu số PR.") }
                                observedPRs += 1
                                let id = config.conversation + "|" + repo + "|\(number)"
                                if config.syncJira, Date() >= jiraSyncNextAt,
                                   force || Date() >= (jiraCommentsNextAt[id] ?? .distantPast) {
                                    do {
                                        try await syncJiraPR(pr:pr,repo:repo,config:config,bbConfig:bbConfig)
                                        jiraCommentsNextAt[id] = Date().addingTimeInterval(300)
                                    } catch let read as PRReadError { throw read }
                                    catch {
                                        if let http = error as? JiraSyncHTTPError {
                                            jiraSyncNextAt = Date().addingTimeInterval(http.delay)
                                            jiraSyncStatus = http.message
                                        } else if let safe = error as? TeamsNotificationError { jiraSyncStatus = safe.message }
                                        else { jiraSyncStatus = "Chưa đồng bộ được Jira; sẽ kiểm tra lại." }
                                    }
                                }
                                if try teamsLedger.contains(id) { continue }
                                try teamsLedger.enqueue(TeamsNoticeContent.make(pr: pr, repo: repo, conversation: config.conversation, jiraBase: config.jiraBaseURL))
                            }
                        }
                    } catch {
                        if let read = error as? PRReadError, read.retryAfter != nil || [401,429].contains(read.status) { throw read }
                        scanErrors.append(repo + ": " + error.localizedDescription)
                    }
                }
                if canDeliver { _ = try await deliverTeamsNotices(config) }
                teamsNextPollAt = max(teamsNextPollAt, Date().addingTimeInterval(max(60, Double(observedPRs * 2 + config.repositoryList.count * config.branchList.count) * 6)))
                do { jiraSyncRecords = try jiraSyncLedger.all() }
                catch { jiraSyncStatus = "Không đọc được sổ đồng bộ Jira; dừng ghi Jira." }
                teamsStatus = "Quét xong lúc \(Date().formatted(date: .omitted, time: .standard)). Đã gửi: \(teamsNotices.filter { $0.state == "sent" }.count) · Chờ gửi: \(teamsNotices.filter { $0.state == "pending" }.count) · Chưa xác định: \(teamsNotices.filter { ["sending", "uncertain"].contains($0.state) }.count)."
                if !scanErrors.isEmpty { teamsStatus += " Lỗi quét: " + scanErrors.prefix(3).joined(separator: "; ") }
            } catch {
                if let e = error as? PRReadError {
                    teamsNextPollAt = Date().addingTimeInterval(e.retryAfter ?? 60)
                    teamsStatus = "Quét Bitbucket: " + e.localizedDescription
                } else { teamsStatus = error.localizedDescription }
            }
            // Never emit server response bodies or credentials into status/logs.
            do { teamsNotices = try teamsLedger.all(conversation: config.conversation) }
            catch { teamsStatus = "Không đọc được sổ Teams; dừng để tránh gửi trùng." }
            do { jiraSyncRecords = try jiraSyncLedger.all() }
            catch { jiraSyncStatus = "Không đọc được sổ đồng bộ Jira; dừng ghi Jira." }
        }
    }

    private func teamsBitbucketPages(_ first: URL, repo: String, config: PipelineConfig) async throws -> [[String:Any]] {
        var next: URL? = first, seen = Set<URL>(), values: [[String:Any]] = []
        for _ in 0..<20 {
            guard let url = next, seen.insert(url).inserted, url.scheme == first.scheme, url.host == first.host,
                  url.port == first.port, url.path == first.path, url.user == nil, url.password == nil, url.fragment == nil else {
                throw TeamsNotificationError("Phân trang Bitbucket không hợp lệ; chưa tải đủ PR.")
            }
            guard authenticated, !needsReauth, config == pipelineConfig else { throw TeamsNotificationError("Phiên Bitbucket đã thay đổi; dừng quét.") }
            var req = URLRequest(url: url); req.setValue("application/json", forHTTPHeaderField: "Accept")
            applyAuth(to: &req, config: config, repo: repo)
            let page = try await prReader.object(req)
            guard let rows = page["values"] as? [[String:Any]] else { throw TeamsNotificationError("Bitbucket thiếu danh sách PR.") }
            values.append(contentsOf: rows)
            guard let raw = page["next"] as? String else { return values }
            next = URL(string: raw)
        }
        throw TeamsNotificationError("Bitbucket vượt 20 trang; chưa tải đủ PR nên sẽ quét lại.")
    }

    private func syncJiraPR(pr: [String:Any], repo: String, config: TeamsNotificationConfig, bbConfig: PipelineConfig) async throws {
        guard let number = pr["id"] as? Int, let branch = ((pr["destination"] as? [String:Any])?["branch"] as? [String:Any])?["name"] as? String else { return }
        let base = bitbucketAPIBase(bbConfig) + "/repositories/\(repo)/pullrequests/\(number)"
        let commentsURL = URL(string:base + "/comments?pagelen=100")!
        let comments = try await teamsBitbucketPages(commentsURL,repo:repo,config:bbConfig)
        guard config == teamsConfig, bbConfig == pipelineConfig, authenticated, !needsReauth else { return }
        let refs = JiraIssueReference.find(pr:pr,base:config.jiraBaseURL,comments:comments)
        guard refs.count <= 100 else { throw TeamsNotificationError("PR #\(number) có hơn 100 ticket Jira; dừng để kiểm tra.") }
        let synchronizer = JiraPRSynchronizer(client:jiraIssueClient,ledger:jiraSyncLedger)
        for ref in refs {
            guard config == teamsConfig, bbConfig == pipelineConfig, authenticated, !needsReauth else { return }
            try await synchronizer.sync(reference:ref,repo:repo,number:number,title:pr["title"] as? String ?? "",config:config) { [self] in
                guard config == teamsConfig, bbConfig == pipelineConfig, authenticated, !needsReauth else { return false }
                var read = URLRequest(url:URL(string:base)!); read.setValue("application/json",forHTTPHeaderField:"Accept")
                applyAuth(to:&read,config:bbConfig,repo:repo)
                let latestComments = try await teamsBitbucketPages(commentsURL,repo:repo,config:bbConfig)
                let current = try await prReader.object(read)
                guard current["id"] as? Int == number, current["state"] as? String == "OPEN",
                      ((current["destination"] as? [String:Any])?["branch"] as? [String:Any])?["name"] as? String == branch else { return false }
                return authenticated && !needsReauth && config == teamsConfig && bbConfig == pipelineConfig
                    && JiraIssueReference.find(pr:current,base:config.jiraBaseURL,comments:latestComments).contains(ref)
            }
        }
        jiraSyncStatus = "Đã kiểm tra link PR và release Unreleased mới nhất. Xem kết quả từng task bên dưới."
    }

    private func deliverTeamsNotices(_ config: TeamsNotificationConfig) async throws -> Bool {
        var complete = true
        let bbConfig = pipelineConfig
        for notice in try teamsLedger.ready(conversation: config.conversation)
            where config.repositoryList.contains(notice.repository) && config.branchList.contains(notice.targetBranch) {
            guard authenticated, !needsReauth, config == teamsConfig, bbConfig == pipelineConfig else { return false }
            // A queued PR may merge/close/change branches while auth or rate limits block delivery.
            var read = URLRequest(url: URL(string: bitbucketAPIBase(bbConfig) + "/repositories/\(notice.repository)/pullrequests/\(notice.number)")!)
            read.setValue("application/json", forHTTPHeaderField: "Accept")
            applyAuth(to: &read, config: bbConfig, repo: notice.repository)
            var pr = try await prReader.object(read)
            guard authenticated, !needsReauth, config == teamsConfig, bbConfig == pipelineConfig else { return false }
            guard pr["id"] as? Int == notice.number else { throw TeamsNotificationError("Bitbucket trả sai số PR khi kiểm tra trước lúc gửi.") }
            guard pr["state"] as? String == "OPEN",
                  ((pr["destination"] as? [String:Any])?["branch"] as? [String:Any])?["name"] as? String == notice.targetBranch else {
                try teamsLedger.cancel(notice.id); continue
            }
            let commentsURL = URL(string: bitbucketAPIBase(bbConfig) + "/repositories/\(notice.repository)/pullrequests/\(notice.number)/comments?pagelen=100")!
            let comments = try await teamsBitbucketPages(commentsURL, repo:notice.repository, config:bbConfig)
            // Comments may arrive after a PR was queued. Read them without fetching Jira descriptions.
            pr = try await prReader.object(read)
            guard authenticated, !needsReauth, config == teamsConfig, bbConfig == pipelineConfig else { return false }
            guard pr["id"] as? Int == notice.number else { throw TeamsNotificationError("Bitbucket trả sai số PR sau khi đọc comment.") }
            guard pr["state"] as? String == "OPEN",
                  ((pr["destination"] as? [String:Any])?["branch"] as? [String:Any])?["name"] as? String == notice.targetBranch else {
                try teamsLedger.cancel(notice.id); continue
            }
            let fresh = try TeamsNoticeContent.make(pr: pr, repo: notice.repository, conversation: config.conversation,
                                                    jiraBase: config.jiraBaseURL, clientMessageID: notice.clientMessageID, comments:comments)
            let request = try TeamsMessageClient.request(config: config, notice: fresh)
            guard let claimed = try teamsLedger.claim(notice.id, refreshingWith: fresh) else { continue }
            let result = await teamsClient.send(request)
            try teamsLedger.finish(claimed.id, result: result)
            if case .sent = result { continue }
            if case .rejected(_, let delay) = result { teamsNextPollAt = max(teamsNextPollAt, Date().addingTimeInterval(delay)) }
            complete = false; break
        }
        teamsNotices = try teamsLedger.all(conversation: config.conversation)
        return complete
    }

    // MARK: - Unsuccessful PRs & Build Details Scanner

    func fetchUnsuccessfulPRs() async {
        guard !prsLoading, authenticated, !needsReauth else { return }
        prsLoading = true
        defer { prsLoading = false }
        let config = pipelineConfig
        do {
            _ = try await resolvePRIdentity(config: config)
            guard config == pipelineConfig else { return }
            prRegistryError = ""
            prsError = ""
            let keys = try prRegistry.keys(account: monitoringIdentity ?? "")
            for key in keys {
                prNextPollAt.removeValue(forKey: key)
                prDetailAt.removeValue(forKey: key)
                prFullAt.removeValue(forKey: key)
            }
            prSchedule.refresh(keys)
            pollPRs()
            if selectedPRId == nil, let first = unsuccessfulPRs.first {
                selectedPRId = first.id; selectedPRRepo = first.repository
            }
        } catch {
            guard config == pipelineConfig else { return }
            prIdentityRetryAt = Date().addingTimeInterval((error as? PRReadError)?.retryAfter ?? 30)
            prRegistryError = "Không xác định được tài khoản Bitbucket: " + error.localizedDescription
        }
    }

    // Resolve anonymous session/token configurations from the authenticated user,
    // never from cookies, token hashes, a PR author or the first unrelated account.
    func resolvePRIdentity(config: PipelineConfig) async throws -> String {
        if let cached = resolvedPRIdentity, cached.config == config { return cached.identity }
        let base = bitbucketAPIBase(config)
        var request = URLRequest(url: URL(string: base + "/user")!)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        applyAuth(to: &request, config: config, repo: config.repository)
        let user = try await prReader.object(request, background: false)
        guard config == pipelineConfig,
              let uuid = user["uuid"] as? String,
              let id = UUID(uuidString: uuid.trimmingCharacters(in: CharacterSet(charactersIn: "{}"))) else {
            throw PRReadError(message: "Bitbucket chưa trả về mã tài khoản hợp lệ")
        }
        let identity = "bitbucket:user:" + id.uuidString.lowercased()
        resolvedPRIdentity = (config, identity, id)
        return identity
    }

    private func prRequest(repo: String, path: String) throws -> URLRequest {
        guard let repo = PRIdentity.repository(repo) else { throw PRReadError() }
        let base = bitbucketAPIBase(pipelineConfig)
        guard let url = URL(string: "\(base)/repositories/\(repo)/\(path)") else { throw PRReadError() }
        var req = URLRequest(url: url); req.httpMethod = "GET"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        applyAuth(to: &req, config: pipelineConfig, repo: repo)
        return req
    }

    private var monitoringIdentity: String? {
        resolvedPRIdentity?.config == pipelineConfig ? resolvedPRIdentity?.identity : nil
    }

    private func monitoringRead(_ request: URLRequest, key: PRKey) async throws -> [String:Any] {
        let selected = prDetailsVisible && NSApplication.shared.isActive && selectedPRId == key.number && selectedPRRepo == key.repository
        return try await prReader.object(request, background: !selected)
    }

    private func monitoringValues(repo: String, path: String, key: PRKey) async throws -> [[String: Any]] {
        var request = try prRequest(repo: repo, path: path)
        let origin = request.url!
        var result: [[String: Any]] = []
        var visited = Set<URL>()
        for _ in 0..<10 {
            guard let url = request.url, visited.insert(url).inserted else { throw PRReadError(message: "Bitbucket trả về vòng lặp phân trang") }
            let json = try await monitoringRead(request, key: key)
            guard let values = json["values"] as? [[String: Any]] else { throw PRReadError(message: "Bitbucket thiếu danh sách trạng thái") }
            result.append(contentsOf: values)
            guard let next = json["next"] as? String else { return result }
            guard let url = URL(string: next), url.scheme == origin.scheme, url.host == origin.host,
                  url.port == origin.port, url.path == origin.path, url.user == nil, url.password == nil else {
                throw PRReadError(message: "Bitbucket trả về liên kết phân trang không hợp lệ")
            }
            request.url = url
        }
        throw PRReadError(message: "Danh sách vượt quá 10 trang; chưa tải đủ dữ liệu")
    }

    private func fetchConcretePipeline(pr: UnsuccessfulPullRequest, commit: String) async throws -> (PRBuildKind, String) {
        // Require full hashes: ambiguous short hashes fail closed rather than binding another commit.
        guard commit.count == 40, commit.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { throw PRReadError() }
        let identity = monitoringIdentity
        let generation = prGeneration
        let config = pipelineConfig
        guard let userID = resolvedPRIdentity?.uuid, resolvedPRIdentity?.config == config else { throw PRReadError() }
        let values = try await monitoringValues(repo: pr.repository, path: "pipelines/?target.commit.hash=\(commit)&sort=-created_on&pagelen=100", key: pr.key)
        guard generation == prGeneration, identity == monitoringIdentity, config == pipelineConfig else { throw PRReadError() }
        let shared = ["dev","qc","uat"].contains(pr.targetBranch.lowercased())
            ? PRMonitoringPolicy.sharedBuild(values, branch: pr.sourceBranch, commit: commit) : nil
        var kinds: [PRBuildKind] = []
        var reasons: [String] = []
        var allowedURLs = Set<String>()
        var contexts = Set<Data>()
        for pipeline in values.sorted(by: { ($0["created_on"] as? String ?? "") > ($1["created_on"] as? String ?? "") }) {
            guard let creator = (pipeline["creator"] as? [String: Any])?["uuid"] as? String,
                  UUID(uuidString: creator.trimmingCharacters(in: CharacterSet(charactersIn: "{}"))) == userID else { continue }
            let target = pipeline["target"] as? [String:Any] ?? [:]
            guard PRMonitoringPolicy.matches(target: target, commit: commit, branch: pr.sourceBranch, number: pr.id) else { continue }
            let context: [String: Any] = ["selector": target["selector"] ?? [:], "type": target["type"] ?? "", "ref": target["ref_name"] ?? "", "pr": (target["pullrequest"] as? [String: Any])?["id"] ?? 0]
            let contextKey = try JSONSerialization.data(withJSONObject: context, options: .sortedKeys)
            guard contexts.insert(contextKey).inserted else { continue } // Latest run per context, ordered by created_on.
            guard let uuid = pipeline["uuid"] as? String, UUID(uuidString: uuid.trimmingCharacters(in: CharacterSet(charactersIn: "{}"))) != nil,
                  let state = pipeline["state"] as? [String:Any] else { throw PRReadError() }
            if let number = pipeline["build_number"] as? Int {
                allowedURLs.insert("https://bitbucket.org/\(pr.repository)/pipelines/results/\(number)")
            }
            let signature = String(data: try JSONSerialization.data(withJSONObject: state, options: .sortedKeys), encoding: .utf8) ?? ""
            let cacheKey = "\(pr.repository)/\(uuid)"
            if let cached = prPipelineCache[cacheKey], cached.0 == signature, [PRBuildKind.success, .failed].contains(cached.1) {
                kinds.append(cached.1); reasons.append(cached.2); continue
            }
            let safe = uuid.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""
            let steps = try await monitoringValues(repo: pr.repository, path: "pipelines/\(safe)/steps?pagelen=100", key: pr.key)
            guard generation == prGeneration, identity == monitoringIdentity, config == pipelineConfig else { throw PRReadError() }
            let overall = PRPipelineState.kind(state)
            let kind = [PRBuildKind.success, .failed, .stopped].contains(overall) ? overall
                : PRBuildKind.combine([overall] + steps.map { PRPipelineState.kind($0["state"] as? [String:Any] ?? [:]) })
            let number = pipeline["build_number"] as? Int
            let url = "https://bitbucket.org/\(pr.repository)/pipelines/results/\(number.map(String.init) ?? safe)"
            let names = steps.map { "\($0["name"] as? String ?? "Unnamed step"): \(PRPipelineState.kind($0["state"] as? [String:Any] ?? [:]).rawValue)" }.joined(separator: ", ")
            var reason = "\(url) • \(names)" + (kind == .paused ? " • Đang tạm dừng; cần xác minh nguyên nhân trước khi Resume" : "")
            if overall == .stopped, let shared, target["pullrequest"] != nil {
                reason += " • Đã dừng, dùng kết quả build #\(shared) cùng nhánh và commit"
                kinds.append(.success)
                reasons.append(reason)
                continue
            }
            if PRPipelineState.kind(state) == .stopped {
                reason += " • " + (try await recoverStoppedPipeline(pr: pr, pipeline: pipeline, commit: commit))
            }
            guard generation == prGeneration, identity == monitoringIdentity, config == pipelineConfig else { throw PRReadError() }
            prPipelineCache[cacheKey] = (signature, kind, reason)
            kinds.append(kind); reasons.append(reason)
        }
        if kinds.isEmpty, let shared {
            kinds.append(.success)
            reasons.append("Build #\(shared) thành công trên cùng nhánh và commit")
        }
        prPipelineURLs[pr.key] = allowedURLs
        return (PRBuildKind.combine(kinds), reasons.isEmpty
            ? "PR #\(pr.id) đã được lưu. Đang chờ Bitbucket tạo pipeline riêng cho PR này; app sẽ tự kiểm tra lại."
            : reasons.joined(separator: "\n"))
    }

    private func recoverStoppedPipeline(pr: UnsuccessfulPullRequest, pipeline: [String: Any], commit: String) async throws -> String {
        guard let identity = monitoringIdentity, prRegistry.permitsRecovery(pr.key, account: identity),
              let uuid = pipeline["uuid"] as? String else { return "PR chưa bật tự chạy lại" }
        guard usesBitbucketSession(pipelineConfig), !sanitizeCsrf(pipelineConfig.csrfToken).isEmpty else {
            return "Tự chạy lại cần phiên Cookie và CSRF hợp lệ"
        }
        if try prRecoveryLedger.contains(account: identity, key: pr.key, pipeline: uuid) {
            return "Đã ghi nhận lượt thử chạy lại cho pipeline này; không gửi lặp"
        }
        guard !prRecoveryBusy, Date() >= prRecoveryCooldownUntil else { return "Đang chờ lượt chạy lại khác" }
        if let last = prRecoveryAt[pr.key], Date().timeIntervalSince(last) < 60 { return "Đang chờ kiểm tra job khác" }
        prRecoveryBusy = true
        prRecoveryAt[pr.key] = Date()
        defer { prRecoveryBusy = false }
        let config = pipelineConfig
        let generation = prGeneration
        func current() -> Bool { config == pipelineConfig && identity == monitoringIdentity && generation == prGeneration && authenticated && !needsReauth }
        // Include other creators when checking blockers; they never enter the displayed PR list.
        let repositories = Set(try prRegistry.keys(account: identity).map(\.repository))
        if Date().timeIntervalSince(prRecoveryScanAt) >= 60 || prRecoveryScanConfig != config || prRecoveryScanRepos != repositories {
            prRecoveryScanBlocked = true
            var blocked = false
            scan: for repository in repositories.sorted() {
                for status in ["BUILDING", "PENDING", "PARSING"] {
                    let json = try await monitoringRead(prRequest(repo: repository, path: "pipelines/?status=\(status)&pagelen=1"), key: pr.key)
                    guard current(), let values = json["values"] as? [[String: Any]] else { throw PRReadError() }
                    if !values.isEmpty { blocked = true; break scan }
                }
            }
            prRecoveryScanBlocked = blocked
            prRecoveryScanAt = Date()
            prRecoveryScanConfig = config
            prRecoveryScanRepos = repositories
        }
        if prRecoveryScanBlocked { return "Chờ job đang chạy xong, app sẽ kiểm tra lại" }
        let detail = try await monitoringRead(prRequest(repo: pr.repository, path: "pullrequests/\(pr.id)"), key: pr.key)
        guard current(), detail["state"] as? String == "OPEN",
              let hash = ((detail["source"] as? [String: Any])?["commit"] as? [String: Any])?["hash"] as? String,
              hash == commit || (hash.count >= 7 && commit.hasPrefix(hash)) else { return "PR hoặc commit đã đổi; không chạy lại dữ liệu cũ" }
        let safe = uuid.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""
        let fresh = try await monitoringRead(prRequest(repo: pr.repository, path: "pipelines/\(safe)"), key: pr.key)
        guard current(), PRPipelineState.kind(fresh["state"] as? [String: Any] ?? [:]) == .stopped,
              PRMonitoringPolicy.matches(target: fresh["target"] as? [String: Any] ?? [:], commit: commit, branch: pr.sourceBranch, number: pr.id),
              let creator = (fresh["creator"] as? [String: Any])?["uuid"] as? String,
              UUID(uuidString: creator.trimmingCharacters(in: CharacterSet(charactersIn: "{}"))) == resolvedPRIdentity?.uuid else {
            return "Pipeline đã đổi trạng thái; chờ cập nhật"
        }
        guard prRegistry.permitsRecovery(pr.key, account: identity),
              try prRecoveryLedger.reserve(account: identity, key: pr.key, pipeline: uuid) else { return "Đã ghi nhận lượt chạy lại" }
        var request = URLRequest(url: URL(string: "https://bitbucket.org/!api/internal/repositories/\(pr.repository)/pipelines/\(safe)/runs")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        applyAuth(to: &request, config: config, repo: pr.repository)
        prRecoveryCooldownUntil = Date().addingTimeInterval(60)
        prRecoveryScanBlocked = true
        prRecoveryScanAt = .distantPast
        do {
            try await prStoppedStepClient.rerun(request)
            prFullAt.removeValue(forKey: pr.key)
            return "Đã yêu cầu Rerun stopped steps; đang chờ Bitbucket cập nhật"
        } catch {
            // The server may have accepted a request even if its reply was lost.
            // Keep the durable reservation and never automatically resend.
            throw PRReadError(message: "Lượt chạy lại đã ghi nhận nhưng chưa xác nhận kết quả: " + error.localizedDescription + ". Kiểm tra Bitbucket; app không gửi lặp.")
        }
    }

    func recordAppCreatedPR(repository: String, config: PipelineConfig, identity: String, status: Int, data: Data, location: String?) {
        guard [200,201].contains(status) else { return }
        do {
            try prRegistry.recordCreated(repository: repository, account: identity, status: status, data: data, location: location)
            prRegistryError = ""
            if config == pipelineConfig { pollPRs() }
        } catch { prRegistryError = "PR đã tạo nhưng id/repository/registry không hợp lệ; chưa đăng ký theo dõi." }
    }

    func isAppCreated(_ pr: UnsuccessfulPullRequest) -> Bool {
        guard let identity = monitoringIdentity else { return false }
        return prRegistry.contains(pr.key, account: identity)
    }

    /// The queue runs by itself while a Bitbucket session works; only the person's own pause is remembered.
    enum QueueState { case running, paused, needsLogin, waiting }
    private struct QueueCredentials: Equatable { let cookie: String, csrf: String }
    @Published private(set) var queuePaused = UserDefaults.standard.bool(forKey: "deploymentQueuePaused")
    @Published private(set) var queueReviewerName = ""
    @Published private(set) var queueProblem = ""
    @Published private(set) var queueLastScan: Date?
    @Published var queueLog: [String] = []
    @Published private(set) var queueItems: [String] = []
    @Published private(set) var queueBusy = false
    private var queueNext = Date.distantPast
    private var queueEpoch = 0
    private var queueReads = 0
    private var queueReviewer: (credentials: QueueCredentials, uuid: UUID)?
    /// Bitbucket said this session is signed out; asking again with it is pointless.
    @Published private var queueRejected: QueueCredentials?
    // Settled facts about commits, kept so each scan reads less.
    /// Valid only for the same set of PRs: once one is merged, another one on that commit may still need its turn.
    private var queuePassed: [DeploymentGroup: Set<PRKey>] = [:]
    private var queueHashes: [String: String] = [:]
    /// Already reported as unreadable, so the log says it once.
    private var queueSkipped = Set<String>()
    private let queueFile = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("GitPulse/deployment-resume.json")

    private func noteQueue(_ message: String) {
        let stamp = Date().formatted(date: .numeric, time: .standard)
        // An unchanged result only moves its time forward.
        if queueLog.first?.hasSuffix("  ·  " + message) == true { queueLog.removeFirst() }
        queueLog.insert("\(stamp)  ·  \(message)", at: 0)
        queueLog = Array(queueLog.prefix(300))
    }

    private var queueCredentials: QueueCredentials? {
        let cookie = sanitizeCookie(pipelineConfig.cookie)
        var csrf = sanitizeCsrf(pipelineConfig.csrfToken)
        if csrf.isEmpty { csrf = BitbucketSession.csrf(inCookieHeader: cookie) }
        return cookie.isEmpty || csrf.isEmpty ? nil : QueueCredentials(cookie: cookie, csrf: csrf)
    }

    var queueWorkspaces: [String] {
        DeploymentQueuePolicy.workspaces(of: [pipelineConfig.repository] + jobs.filter(\.enabled).flatMap(\.rules.repositories))
    }

    var queueState: QueueState {
        if queuePaused { return .paused }
        guard authenticated, !needsReauth else { return .waiting }
        guard let current = queueCredentials, current != queueRejected else { return .needsLogin }
        return .running
    }

    func setQueuePaused(_ paused: Bool) {
        guard paused != queuePaused else { return }
        queuePaused = paused
        UserDefaults.standard.set(paused, forKey: "deploymentQueuePaused")
        resetQueue()
        noteQueue(paused ? "Đã tạm dừng" : "Tiếp tục tự chạy")
        tickQueue()
    }

    /// Makes a scan in progress stop before its next step and forgets what it showed.
    private func resetQueue() {
        queueEpoch += 1
        queueNext = .distantPast
        queueItems = []
        queueProblem = ""
        queueLastScan = nil
        queueSkipped = []
    }

    func tickQueue() {
        guard queueState == .running, !queueBusy, let credentials = queueCredentials else { return }
        if let known = queueReviewer, known.credentials != credentials {
            // Another session was saved: find out whose it is before anything else runs.
            queueReviewer = nil; queueRejected = nil; queueReviewerName = ""
            resetQueue()
        }
        guard Date() >= queueNext else { return }
        queueBusy = true
        queueReads = 0
        let epoch = queueEpoch
        Task {
            defer { queueBusy = false }
            var delay: TimeInterval = 60
            do {
                try await scanQueue(epoch: epoch, credentials: credentials)
                guard queueEpoch == epoch else { return }
                queueProblem = ""
                queueLastScan = Date()
                delay = DeploymentQueuePolicy.delay(afterReads: queueReads)
            } catch is CancellationError {
                return
            } catch {
                guard queueEpoch == epoch, queueCredentials == credentials else { return }
                if case BitbucketSession.Failure.notSignedIn = error {
                    queueRejected = credentials
                    queueItems = []
                    noteQueue("Phiên Bitbucket đã hết hạn. Đăng nhập lại để hàng đợi tự chạy tiếp.")
                    return
                }
                let failure = error as? PRReadError
                // Signed out is only certain once the user endpoint says so; the next scan asks it again.
                // Status 0 without a wait time covers a sign-in page sent instead of data.
                if let failure, failure.status == 401 || (300..<400).contains(failure.status)
                    || (failure.status == 0 && failure.retryAfter == nil) { queueReviewer = nil }
                delay = max(delay, failure?.retryAfter ?? 0, DeploymentQueuePolicy.delay(afterReads: queueReads))
                queueProblem = error.localizedDescription
                noteQueue("Lỗi · " + error.localizedDescription)
            }
            queueNext = max(queueNext, Date().addingTimeInterval(delay))
        }
    }

    private func scanQueue(epoch: Int, credentials: QueueCredentials) async throws {
        func valid() -> Bool {
            queueState == .running && queueEpoch == epoch && queueCredentials == credentials
        }
        let workspaces = queueWorkspaces
        guard !workspaces.isEmpty else { throw PRReadError(message: "Chưa có repository nào để quét. Thêm job hoặc cấu hình server trước.") }
        let reviewer: UUID
        if let known = queueReviewer, known.credentials == credentials { reviewer = known.uuid }
        else {
            let identity = try await BitbucketSession.identity(cookie: credentials.cookie, using: bitbucketLoginSession)
            guard valid() else { throw CancellationError() }
            guard let uuid = UUID(uuidString: identity.uuid.trimmingCharacters(in: CharacterSet(charactersIn: "{}"))) else {
                throw BitbucketSession.Failure.badResponse
            }
            reviewer = uuid
            queueReviewer = (credentials, uuid)
            if queueReviewerName != identity.displayName { noteQueue("Tự chạy cho \(identity.displayName) · \(workspaces.joined(separator: ", "))") }
            queueReviewerName = identity.displayName
        }
        func session(_ workspace: String) -> WorkspaceSession {
            WorkspaceSession(workspace: workspace, reviewer: reviewer, cookie: credentials.cookie, csrf: credentials.csrf)
        }
        func read(_ request: URLRequest, _ context: String) async throws -> [String:Any] {
            guard valid() else { throw CancellationError() }
            queueReads += 1
            do { return try await prReader.object(request) }
            catch var error as PRReadError {
                error.message = context + " · " + error.localizedDescription
                throw error
            }
        }
        func repoRequest(_ repo: String, _ path: String) throws -> URLRequest {
            guard PRIdentity.repository(repo) == repo,
                  let url = URL(string: "https://bitbucket.org/!api/2.0/repositories/\(repo)/\(path)") else { throw PRReadError() }
            return try session(String(repo.prefix { $0 != "/" })).request(url)
        }
        func fetch(_ repo: String, _ path: String) async throws -> [String:Any] {
            try await read(repoRequest(repo, path), repo + " · " + path)
        }
        var reviews: [PRKey: WorkspaceReview] = [:]
        var total = 0
        // One repository or workspace without access must not hold up the others.
        var refused: [String: PRReadError] = [:]
        func skip(_ name: String, _ error: PRReadError) throws {
            guard error.status == 403 || error.status == 404 else { throw error }
            refused[name] = error
            if queueSkipped.insert(name).inserted { noteQueue("Bỏ qua \(name) · HTTP \(error.status), tài khoản này không đọc được") }
        }
        for workspace in workspaces {
            var listed = 0
            do {
                for page in 1...1000 {
                    let response = try await read(session(workspace).reviews(page: page), "Danh sách PR \(workspace) · trang \(page)")
                    guard let rows = response["values"] as? [[String:Any]] else { throw PRReadError() }
                    for row in rows {
                        if let review = WorkspaceReview(row, workspace: workspace) { reviews[review.key] = review }
                    }
                    listed += rows.count
                    if rows.isEmpty || (response["size"] as? Int).map({ listed >= $0 }) ??
                        (response["next"] as? String == nil && rows.count < 20) { break }
                    guard page < 1000 else { throw PRReadError(message: "Chưa quét đủ danh sách PR") }
                }
            } catch let error as PRReadError { try skip(workspace, error) }
            total += listed
        }
        // Everything refused usually means the VPN or the IP whitelist, not missing rights.
        if refused.count == workspaces.count, let error = refused.values.first { throw error }
        var finished = Set<DeploymentGroup>()
        var candidates: [DeploymentCandidate] = []
        var busy = false
        var ignored = 0
        var seen = Set<PRKey>()
        let groups = Dictionary(grouping: reviews.values) { DeploymentGroup(repo: $0.key.repository, branch: $0.branch, commit: $0.hash) }
        for entry in groups.keys.sorted(by: { ($0.repo, $0.branch, $0.commit) < ($1.repo, $1.branch, $1.commit) }) {
            let repo = entry.repo
            guard refused[repo] == nil else { continue }
            do {
                var hash = entry.commit
                if let known = queueHashes[repo + " " + hash] { hash = known }
                else if hash.count < 40 {
                    let commit = try await fetch(repo, "commit/\(hash)")
                    guard let full = commit["hash"] as? String, full.count == 40, full.hasPrefix(hash),
                          full.allSatisfy({ $0.isHexDigit }) else { throw PRReadError() }
                    queueHashes[repo + " " + hash] = full
                    hash = full
                }
                let group = DeploymentGroup(repo: repo, branch: entry.branch, commit: hash)
                let members = Set(groups[entry, default: []].map(\.key))
                if queuePassed[group] == members { finished.insert(group); continue }
                let page = try await fetch(repo, "pipelines/?target.commit.hash=\(hash)&sort=-created_on&pagelen=100")
                guard let values = page["values"] as? [[String:Any]] else { throw PRReadError() }
                if PRMonitoringPolicy.sharedBuild(values, branch: group.branch, commit: hash) != nil {
                    finished.insert(group)
                    queuePassed[group] = members
                    continue
                }
                for pipeline in values {
                    guard let target = pipeline["target"] as? [String:Any],
                          let id = (target["pullrequest"] as? [String:Any])?["id"] as? Int,
                          let review = reviews[PRKey(repository: repo, number: id)],
                          review.branch == group.branch, review.hash == entry.commit,
                          (target["commit"] as? [String:Any])?["hash"] as? String == hash,
                          let raw = pipeline["uuid"] as? String,
                          let uuid = UUID(uuidString: raw.trimmingCharacters(in: CharacterSet(charactersIn: "{}"))),
                          let number = pipeline["build_number"] as? Int, seen.insert(review.key).inserted else { continue }
                    let dest = review.destination
                    let kind = PRPipelineState.kind(pipeline["state"] as? [String:Any] ?? [:])
                    if kind == .success { finished.insert(group); continue }
                    guard kind == .paused || kind == .running else { continue }
                    let path = "pipelines/%7B\(uuid.uuidString.lowercased())%7D/steps?pagelen=100"
                    let response = try await fetch(repo, path)
                    guard let steps = response["values"] as? [[String:Any]], response["next"] == nil else {
                        throw PRReadError(message: "Không đọc đủ các bước build #\(number)")
                    }
                    if steps.contains(where: { ($0["state"] as? [String:Any])?["name"] as? String == "IN_PROGRESS" }) {
                        busy = true
                    }
                    guard let step = steps.compactMap(DeploymentCandidate.eligibleStep).first else {
                        ignored += 1
                        continue
                    }
                    candidates.append(DeploymentCandidate(group: group, pr: id, destination: dest, pipeline: uuid, number: number, step: step))
                }
            } catch let error as PRReadError { try skip(repo, error) }
        }
        guard valid() else { return }
        let history = try DeploymentHistory.read(queueFile)
        var used = finished.union(history.sent)
        var pending: [DeploymentCandidate] = []
        for candidate in candidates.sorted(by: { $0.number < $1.number }) {
            guard !used.contains(candidate.group) else { continue }
            used.insert(candidate.group)
            pending.append(candidate)
        }
        guard valid() else { return }
        queueItems = pending.map(\.label)
        let summary = "\(total) PR · \(finished.count) nhóm có build đạt · \(reviews.count) đúng phạm vi · \(pending.count) chờ · \(candidates.count - pending.count) trùng, đã xong hoặc PR đã đổi · \(ignored) không đủ điều kiện"
        guard let job = pending.first else { noteQueue(summary); return }
        guard !busy, !prRecoveryBusy, Date() >= prRecoveryCooldownUntil, history.available(at: Date()) else {
            noteQueue("Chờ lượt trước · " + summary); return
        }
        prRecoveryBusy = true
        defer { prRecoveryBusy = false }
        let path = "pipelines/%7B\(job.pipeline.uuidString.lowercased())%7D/steps/%7B\(job.step.uuidString.lowercased())%7D"
        let repo = job.group.repo
        let step = try await fetch(repo, path)
        let detail = try await fetch(repo, "pullrequests/\(job.pr)")
        guard valid(), job.matches(detail), DeploymentCandidate.eligibleStep(step) == job.step else {
            noteQueue("Đã đổi trạng thái · " + job.label); return
        }
        var request = try repoRequest(repo, path + "/start")
        request.httpMethod = "POST"
        guard try DeploymentHistory.claim(job.group, file: queueFile, now: Date()) else {
            noteQueue("Đã có lượt xử lý · " + job.label); return
        }
        prRecoveryCooldownUntil = Date().addingTimeInterval(30)
        queueNext = prRecoveryCooldownUntil
        queueItems.removeFirst()
        do {
            try await prReader.startDeployment(request)
            noteQueue("Bitbucket đã nhận · " + job.label)
        } catch {
            noteQueue("Chưa xác nhận · \(job.label) · \(error.localizedDescription) · Kiểm tra Bitbucket, không tự gửi lặp")
        }
    }

    func pollPRs() {
        let identity = monitoringIdentity
        if identity != prIdentity {
            prIdentity = identity; prGeneration += 1
            unsuccessfulPRs = []; prPollInfo = [:]; terminalPRs = []
            selectedPRId = nil; selectedPRRepo = nil
            prDetailAt = [:]; prFullAt = [:]; prNextPollAt = [:]; prDiscoveryUntil = [:]; prPipelineCache = [:]; prPipelineKinds = [:]; prPipelineURLs = [:]
            // Keep shared budget/cooldown and old in-flight reservations across identity switches.
        }
        guard authenticated, !needsReauth else { return }
        guard let identity else {
            if !prsLoading, Date() >= prIdentityRetryAt { Task { await fetchUnsuccessfulPRs() } }
            return
        }
        var registered: [PRKey] = []
        do { registered = try prRegistry.keys(account: identity); update(\.prRegistryError, "") }
        catch { prRegistryError = "Không đọc được danh sách PR đã lưu."; return }
        let allowed = Set(registered)
        if unsuccessfulPRs.contains(where: { !allowed.contains($0.key) }) { unsuccessfulPRs.removeAll { !allowed.contains($0.key) } }
        for key in registered where !unsuccessfulPRs.contains(where: { $0.key == key }) {
            prDiscoveryUntil[key] = Date().addingTimeInterval(90)
            unsuccessfulPRs.append(UnsuccessfulPullRequest(id: key.number, title: "PR #\(key.number) • đang tải registry", description: nil, repository: key.repository, sourceBranch: "unknown", targetBranch: "unknown", commitHash: nil, authorName: "", authorAvatar: nil, htmlUrl: "https://bitbucket.org/\(key.repository)/pull-requests/\(key.number)", createdDate: "", updatedDate: "", builds: [], summaryState: "UNKNOWN", statusReason: "App-created registry; đang tải thông tin"))
        }
        let selected = prDetailsVisible && NSApplication.shared.isActive ? selectedPRId.flatMap { id in selectedPRRepo.map { PRKey(repository: $0, number: id) } } : nil
        let now = Date()
        let keys = registered.filter { !terminalPRs.contains($0) && now >= (prNextPollAt[$0] ?? .distantPast) }
        for key in prSchedule.reserve(keys: keys, selected: selected, now: now.timeIntervalSince1970) {
            // Pace complete polling cycles, rather than exhausting the hourly cap in a burst.
            let discovering = now < (prDiscoveryUntil[key] ?? .distantPast) && [.empty, .unknown].contains(prPipelineKinds[key] ?? .unknown)
            let interval: TimeInterval = discovering
                ? (key == selected ? max(5, Double(registered.count) * 5) : max(15, Double(registered.count) * 15))
                : (key == selected ? 30 : max(60, Double(registered.count) * 60))
            prNextPollAt[key] = now.addingTimeInterval(interval)
            if let pr = unsuccessfulPRs.first(where: { $0.key == key }) { Task { await pollReservedPR(pr) } }
        }
    }

    private func pollReservedPR(_ pr: UnsuccessfulPullRequest) async {
        let config = pipelineConfig
        let generation = prGeneration
        let key = pr.key
        var retry: TimeInterval? = nil
        var rateLimited = false
        defer { prSchedule.finish(key, now: Date().timeIntervalSince1970, retryAfter: retry, rateLimited: rateLimited) }
        func current() -> Bool {
            generation == prGeneration && config.selectedAccountId == pipelineConfig.selectedAccountId && config.token == pipelineConfig.token && config.cookie == pipelineConfig.cookie && config.authType == pipelineConfig.authType && config.username == pipelineConfig.username && authenticated
        }
        do {
            var commit = pr.commitHash
            var refreshed = pr
            let now = Date()
            let detailDue = prDetailAt[key].map { now.timeIntervalSince($0) >= 15 } ?? true
            if detailDue {
                let detail = try await monitoringRead(prRequest(repo: pr.repository, path: "pullrequests/\(pr.id)"), key: key)
                guard current() else { return }
                guard let state = detail["state"] as? String else { throw PRReadError() }
                if PRMonitoringPolicy.isClosed(state) {
                    terminalPRs.insert(key)
                    if let identity = monitoringIdentity { try prRegistry.markClosed(key, account: identity) }
                    if let i = unsuccessfulPRs.firstIndex(where: { $0.key == key }) { unsuccessfulPRs[i].summaryState = state; unsuccessfulPRs[i].statusReason = "PR đã đóng; dừng polling" }
                    prPollInfo[key] = PRPollInfo(loading: false, updated: Date(), error: "")
                    return
                }
                guard state == "OPEN" else { throw PRReadError() }
                let source = detail["source"] as? [String:Any]
                commit = (source?["commit"] as? [String:Any])?["hash"] as? String
                refreshed.title = detail["title"] as? String ?? pr.title
                refreshed.sourceBranch = (source?["branch"] as? [String:Any])?["name"] as? String ?? pr.sourceBranch
                refreshed.targetBranch = ((detail["destination"] as? [String:Any])?["branch"] as? [String:Any])?["name"] as? String ?? pr.targetBranch
                refreshed.commitHash = commit
                let author = detail["author"] as? [String: Any]
                refreshed.authorName = author?["display_name"] as? String ?? author?["nickname"] as? String ?? ""
                refreshed.authorAvatar = (((author?["links"] as? [String: Any])?["avatar"] as? [String: Any])?["href"] as? String)
                refreshed.createdDate = detail["created_on"] as? String ?? ""
                refreshed.updatedDate = detail["updated_on"] as? String ?? ""
                refreshed.description = detail["description"] as? String
                prDetailAt[key] = now
            }
            guard let reportedCommit = commit, (7...40).contains(reportedCommit.count), reportedCommit.allSatisfy({ $0.isASCII && $0.isHexDigit }) else {
                throw PRReadError(message: "PR chưa có commit hợp lệ để tải pipeline")
            }
            if reportedCommit.count < 40 {
                let object = try await monitoringRead(prRequest(repo: pr.repository, path: "commit/\(reportedCommit)"), key: key)
                guard current(), let full = object["hash"] as? String, full.count == 40,
                      full.allSatisfy({ $0.isASCII && $0.isHexDigit }), full.lowercased().hasPrefix(reportedCommit.lowercased()) else {
                    throw PRReadError(message: "Không xác định được full commit từ Bitbucket")
                }
                commit = full
            }
            guard let commit else { throw PRReadError() }
            refreshed.commitHash = commit
            let changed = pr.commitHash != commit
            if changed { refreshed.builds = []; prPipelineKinds.removeValue(forKey: key) }
            if let index = unsuccessfulPRs.firstIndex(where: { $0.key == key }) { unsuccessfulPRs[index] = refreshed }
            let settled = [.success, .failed, .stopped].contains(prPipelineKinds[key] ?? .unknown)
            let fullDue = changed || (prFullAt[key].map { now.timeIntervalSince($0) >= PRMonitoringPolicy.fullInterval(kind: prPipelineKinds[key] ?? .unknown) } ?? true)
            if settled && !detailDue && !fullDue { return }
            if fullDue {
                let values = try await monitoringValues(repo: pr.repository, path: "commit/\(commit)/statuses?pagelen=100", key: key)
                guard current() else { return }
                refreshed.builds = parseBuildStatusItems(values)
            }
            var pipelineKind = prPipelineKinds[key] ?? .unknown
            if !settled || fullDue {
                let result = try await fetchConcretePipeline(pr: refreshed, commit: commit)
                pipelineKind = result.0; refreshed.statusReason = result.1
            }
            guard current(), let i = unsuccessfulPRs.firstIndex(where: { $0.key == key }) else { return }
            let allowedURLs = prPipelineURLs[key] ?? []
            refreshed.builds = refreshed.builds.filter { build in
                guard let raw = build.url, let url = URL(string: raw), url.scheme == "https", url.host == "bitbucket.org",
                      url.user == nil, url.password == nil else { return false }
                let parts = url.path.split(separator: "/")
                guard parts.count >= 5 else { return false }
                let pipelineURL = "https://bitbucket.org/" + parts.prefix(5).joined(separator: "/")
                return allowedURLs.contains(pipelineURL)
            }
            let relevant = refreshed.builds.filter { pipelineKind != .success || $0.kind != .stopped }
            refreshed.summaryState = pipelineKind == .empty && refreshed.builds.isEmpty ? "WAITING"
                : PRBuildKind.combine([PRBuildKind.summarize(relevant.map(\.state)), pipelineKind]).rawValue.uppercased()
            unsuccessfulPRs[i] = refreshed
            prPipelineKinds[key] = pipelineKind
            if pipelineKind == .empty, Date() < (prDiscoveryUntil[key] ?? .distantPast) {
                let interval = max(5, Double(unsuccessfulPRs.count) * 5)
                prNextPollAt[key] = Date().addingTimeInterval(interval)
            }
            if fullDue { prFullAt[key] = now }
            prPollInfo[key] = PRPollInfo(loading: false, updated: Date(), error: "")
            // Pipeline completion is NOT PR closure. Continue detail checks and detect later commits/reruns.
        } catch {
            rateLimited = (error as? PRReadError)?.status == 429
            retry = (error as? PRReadError)?.retryAfter ?? 15
            guard current() else { return }
            prPollInfo[key, default: PRPollInfo()].error = error.localizedDescription
        }
    }

    private func parseBuildStatusItems(_ values: [[String: Any]]) -> [PRBuildStatusItem] {
        return values.map { dict in
            PRBuildStatusItem(
                key: dict["key"] as? String ?? "",
                name: dict["name"] as? String ?? dict["key"] as? String ?? "Build Check",
                state: (dict["state"] as? String ?? "").uppercased(),
                description: dict["description"] as? String,
                url: dict["url"] as? String,
                uuid: dict["uuid"] as? String,
                created_on: dict["created_on"] as? String,
                updated_on: dict["updated_on"] as? String,
                type: dict["type"] as? String
            )
        }
    }

    func refreshBuildsForPR(_ pr: UnsuccessfulPullRequest) async {
        guard isAppCreated(pr) else { return }
        selectedPRId = pr.id; selectedPRRepo = pr.repository
        terminalPRs.remove(pr.key)
        prNextPollAt.removeValue(forKey: pr.key)
        prDetailAt.removeValue(forKey: pr.key)
        prFullAt.removeValue(forKey: pr.key)
        pollPRs()
    }

}

func getActiveVpnTunnelInfo() -> (hasTunnel: Bool, ip: String?, interface: String?) {
    var ifaddr: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return (false, nil, nil) }
    defer { freeifaddrs(ifaddr) }

    var cursor: UnsafeMutablePointer<ifaddrs>? = firstAddr
    while let ptr = cursor {
        let flags = Int32(ptr.pointee.ifa_flags)
        let name = String(cString: ptr.pointee.ifa_name)
        if (flags & (IFF_UP | IFF_RUNNING)) == (IFF_UP | IFF_RUNNING) {
            if (name.hasPrefix("utun") || name.hasPrefix("ppp")) && ptr.pointee.ifa_addr != nil {
                let family = ptr.pointee.ifa_addr.pointee.sa_family
                if family == UInt8(AF_INET) {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(ptr.pointee.ifa_addr, socklen_t(ptr.pointee.ifa_addr.pointee.sa_len),
                                   &hostname, socklen_t(hostname.count),
                                   nil, 0, NI_NUMERICHOST) == 0 {
                        let ip = String(cString: hostname)
                        if !ip.isEmpty && !ip.hasPrefix("127.") && !ip.hasPrefix("169.254.") {
                            return (true, ip, name)
                        }
                    }
                }
            }
        }
        cursor = ptr.pointee.ifa_next
    }
    return (false, nil, nil)
}

extension URL {
    var originString: String {
        let hostname = host ?? ""
        var result = "\(scheme ?? "")://\(hostname.contains(":") ? "[\(hostname)]" : hostname)"
        if let port { result += ":\(port)" }
        return result
    }
}

@MainActor final class VpnLatency: ObservableObject {
    @Published private(set) var milliseconds: Int?
    func set(_ value: Double?) {
        let rounded = value.map { Int($0.rounded()) }
        if rounded != milliseconds { milliseconds = rounded }
    }
}

struct AppLogo: View {
    let size: CGFloat
    var body: some View {
        Group {
            if let url = Bundle.main.url(forResource: "app-logo", withExtension: "png"),
               let picture = NSImage(contentsOf: url) {
                Image(nsImage: picture).resizable().interpolation(.high)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .resizable().scaledToFit().foregroundStyle(AppPalette.mint)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: size, height: size)
    }
}

struct GenerativeAgentsBoardView: NSViewRepresentable {
    let workersJson: String
    let runsJson: String

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    @MainActor final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: GenerativeAgentsBoardView
        var isLoaded = false
        private weak var webView: WKWebView?
        private var sent = ""

        init(_ parent: GenerativeAgentsBoardView) {
            self.parent = parent
        }

        /// Stops the walking while the window is covered, minimised or on another Space.
        func watch(_ webView: WKWebView) {
            self.webView = webView
            NotificationCenter.default.addObserver(self, selector: #selector(windowVisibilityChanged(_:)),
                                                   name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        }

        @objc private func windowVisibilityChanged(_ note: Notification) {
            guard let window = webView?.window, note.object as? NSWindow === window else { return }
            sendVisibility()
        }

        private func sendVisibility() {
            guard isLoaded, let webView, let window = webView.window else { return }
            webView.evaluateJavaScript("window.setBoardPaused && window.setBoardPaused(\(!window.occlusionState.contains(.visible)))",
                                       completionHandler: nil)
        }

        /// The page is redrawn far more often than Workers or runs change; the board only hears about changes.
        func send() {
            guard isLoaded, let webView else { return }
            let payload = "\(parent.workersJson), \(parent.runsJson)"
            guard payload != sent else { return }
            sent = payload
            webView.evaluateJavaScript("if(window.updateWorkers){ window.updateWorkers(\(payload)); }", completionHandler: nil)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            sent = ""
            send()
            sendVisibility()
        }
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        context.coordinator.watch(webView)
        if let url = Bundle.main.url(forResource: "generative_board", withExtension: "html") {
            webView.loadFileURL(url, allowingReadAccessTo: Bundle.main.resourceURL ?? url)
        } else {
            let fallback = "<html><body style='background:#14264f;color:#fff;display:flex;align-items:center;justify-content:center;height:100vh;font-family:system-ui;'>Bản cài này thiếu file Town Board.</body></html>"
            webView.loadHTMLString(fallback, baseURL: nil)
        }
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.send()
    }
}

/// Drives the sign-in page and only reports a session after Bitbucket has confirmed who is signed in.
@MainActor final class BitbucketLoginModel: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    @Published private(set) var status = "Hãy đăng nhập Bitbucket trong khung bên dưới."
    @Published private(set) var problem = ""
    @Published private(set) var checking = false
    @Published private(set) var popupOpen = false
    @Published private(set) var ready: (session: BitbucketSession, identity: BitbucketSession.Identity)?
    /// True when nobody was signed in here before, so whoever is confirmed signed in on purpose just now.
    private(set) var fresh = false

    let container = NSView()
    private let webView: WKWebView
    private var popup: WKWebView?
    private let network: URLSession
    private var generation = 0
    private var lastCookie = ""
    private var nextCheck = Date.distantPast
    private var confirmed: (cookie: String, identity: BitbucketSession.Identity)?
    private var openedSettings = false
    /// Kept on disk between openings and used by this window only. Holding it also keeps cookies without an expiry date
    /// until the app quits.
    private static let browserStore = WKWebsiteDataStore(forIdentifier: UUID(uuidString: "6B1F0C52-3D0E-4E0B-9A57-2C8E5B7D1A40")!)
    private static let signInURL = URL(string: "https://bitbucket.org/account/signin/")!

    init(network: URLSession) {
        self.network = network
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = Self.browserStore
        configuration.applicationNameForUserAgent = "Version/18.5 Safari/605.1.15"
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        show(webView)
        let run = generation
        Task {
            let known = !(await Self.browserStore.httpCookieStore.allCookies()).isEmpty
            guard run == generation else { return }
            fresh = !known
            webView.load(URLRequest(url: Self.signInURL))
        }
    }

    private func show(_ view: NSView) {
        view.frame = container.bounds
        view.autoresizingMask = [.width, .height]
        container.addSubview(view)
    }

    func watch() async {
        while !Task.isCancelled {
            await check(force: false)
            try? await Task.sleep(for: .seconds(2))
        }
    }

    func check(force: Bool) async {
        guard ready == nil, !checking else { return }
        // While the person is on Atlassian/Google/SSO there is nothing to verify yet.
        guard force || (webView.url?.host == "bitbucket.org" && !webView.isLoading) else { return }
        if force { problem = "" }
        let run = generation
        let cookie = BitbucketSession.cookieHeader(from: await webView.configuration.websiteDataStore.httpCookieStore.allCookies())
        guard run == generation, ready == nil, !checking else { return }
        guard !cookie.isEmpty else {
            if force { problem = "Chưa có cookie Bitbucket nào. Hãy đăng nhập trước." }
            return
        }
        guard force || Date() >= nextCheck || (cookie != lastCookie && confirmed == nil && problem.isEmpty) else { return }
        lastCookie = cookie
        nextCheck = Date().addingTimeInterval(15)
        checking = true
        defer { if run == generation { checking = false } }
        do {
            let identity: BitbucketSession.Identity
            if let confirmed, confirmed.cookie == cookie { identity = confirmed.identity }
            else { identity = try await BitbucketSession.identity(cookie: cookie, using: network) }
            guard run == generation else { return }
            confirmed = (cookie, identity)
            var csrf = BitbucketSession.csrf(inCookieHeader: cookie)
            if csrf.isEmpty { csrf = await csrfInPage() }
            guard run == generation else { return }
            if !csrf.isEmpty {
                finish(BitbucketSession(cookie: cookie, csrfToken: csrf), identity)
            } else if !openedSettings {
                openedSettings = true
                status = "Đã đăng nhập: \(identity.displayName). Đang lấy CSRF…"
                nextCheck = Date().addingTimeInterval(3)
                webView.load(URLRequest(url: URL(string: "https://bitbucket.org/account/settings/")!))
            } else {
                problem = "Đã đăng nhập \(identity.displayName) nhưng Bitbucket chưa cấp CSRF. Bấm Kiểm tra lại, hoặc dùng Dán cURL."
            }
        } catch {
            guard run == generation else { return }
            confirmed = nil
            if case BitbucketSession.Failure.notSignedIn = error {
                status = "Đang đợi bạn đăng nhập xong…"
                if force { problem = error.localizedDescription }
            } else {
                nextCheck = Date().addingTimeInterval(60)
                problem = error.localizedDescription
            }
        }
    }

    private func csrfInPage() async -> String {
        guard webView.url?.host == "bitbucket.org" else { return "" }
        let script = "(document.querySelector('input[name=csrfmiddlewaretoken]')||{}).value||(document.querySelector('meta[name=csrf-token]')||{}).content||''"
        return BitbucketSession.cleanCsrf((try? await webView.evaluateJavaScript(script)) as? String ?? "")
    }

    private func finish(_ session: BitbucketSession, _ identity: BitbucketSession.Identity) {
        problem = ""
        status = "Đã xác nhận với Bitbucket: \(identity.displayName)"
        ready = (session, identity)
    }

    func paste() async {
        generation += 1
        let run = generation
        ready = nil; problem = ""; checking = true
        defer { if run == generation { checking = false } }
        do {
            let session = try BitbucketSession.parse(NSPasteboard.general.string(forType: .string) ?? "")
            status = "Đang kiểm tra phiên vừa dán…"
            let identity = try await BitbucketSession.identity(cookie: session.cookie, using: network)
            guard run == generation else { return }
            fresh = true
            finish(session, identity)
        } catch {
            guard run == generation else { return }
            status = "Hãy đăng nhập Bitbucket trong khung bên dưới, hoặc dán lại."
            problem = error.localizedDescription
            nextCheck = Date().addingTimeInterval(15)
        }
    }

    /// Forgets everything this window remembers, Google/SSO included; the user's browsers are untouched.
    func startOver() async {
        generation += 1
        ready = nil; confirmed = nil; problem = ""; checking = false; openedSettings = false
        lastCookie = ""; nextCheck = .distantPast
        status = "Hãy đăng nhập Bitbucket trong khung bên dưới."
        closePopup()
        webView.stopLoading()
        let store = webView.configuration.websiteDataStore
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        fresh = true
        webView.load(URLRequest(url: Self.signInURL))
    }

    func closePopup() {
        popup?.removeFromSuperview()
        popup = nil
        popupOpen = false
    }

    // Google/SSO sign-in opens a second window; without this it silently does nothing.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        closePopup()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = self
        view.uiDelegate = self
        show(view)
        popup = view
        popupOpen = true
        return view
    }

    func webViewDidClose(_ webView: WKWebView) {
        if webView === popup { closePopup() }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        Task { await check(force: false) }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let code = (error as NSError).code
        // -999: replaced by another navigation; 102: handed over to another app.
        guard ready == nil, code != NSURLErrorCancelled, code != 102 else { return }
        problem = "Không tải được trang đăng nhập: \(error.localizedDescription)"
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }
}

struct BitbucketLoginWebView: NSViewRepresentable {
    let container: NSView
    func makeNSView(context: Context) -> NSView { container }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

struct BitbucketLoginSheet: View {
    /// Empty when the caller stores the session itself (account form).
    let destinations: [(SessionDestination, String)]
    let pasteFirst: Bool
    /// Returns a message to keep the window open, nil to close it.
    let onUse: (BitbucketSession, BitbucketSession.Identity, SessionDestination) async -> String?
    @Environment(\.dismiss) private var dismiss
    @StateObject private var login: BitbucketLoginModel
    @State private var destination: SessionDestination
    @State private var saving = false
    @State private var saveProblem = ""
    @State private var savedTo: SessionDestination?

    init(network: URLSession, destinations: [(SessionDestination, String)] = [], initial: SessionDestination = .local, pasteFirst: Bool = false,
         onUse: @escaping (BitbucketSession, BitbucketSession.Identity, SessionDestination) async -> String?) {
        self.destinations = destinations
        self.pasteFirst = pasteFirst
        self.onUse = onUse
        _login = StateObject(wrappedValue: BitbucketLoginModel(network: network))
        _destination = State(initialValue: initial)
    }

    /// Runs by itself once Bitbucket confirms the sign-in; the button only retries or saves elsewhere.
    private func save() {
        guard let ready = login.ready, !saving else { return }
        let target = destination
        saving = true; saveProblem = ""
        Task {
            let failure = await onUse(ready.session, ready.identity, target)
            saving = false
            if let failure { saveProblem = failure }
            else if destinations.isEmpty { dismiss() }
            else { savedTo = target }
        }
    }

    /// A remembered sign-in may belong to someone other than the owner of this destination; then a click decides.
    private var savesItself: Bool {
        guard let ready = login.ready else { return false }
        return BitbucketSession.savesItself(user: ready.identity.uuid, owner: AppModel.sessionOwner(of: destination), fresh: login.fresh)
    }

    var body: some View {
        let problem = saveProblem.isEmpty ? login.problem : saveProblem
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Đăng nhập Bitbucket").font(GPType.inspector).accessibilityAddTraits(.isHeader)
                    Label(login.status, systemImage: login.ready == nil ? "person.crop.circle.badge.questionmark" : "checkmark.seal.fill")
                        .font(GPType.body).foregroundStyle(login.ready == nil ? AppPalette.inkMuted : AppPalette.mint)
                    if login.ready != nil, savedTo == nil, !saving, problem.isEmpty, !savesItself {
                        Text("Phiên này chưa được lưu. Đúng người dùng thì bấm Lưu phiên này, không đúng thì bấm Đổi người dùng.")
                            .font(GPType.body).foregroundStyle(AppPalette.amber).fixedSize(horizontal: false, vertical: true)
                    }
                    if !problem.isEmpty {
                        Text(problem).font(GPType.body).foregroundStyle(AppPalette.red).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    }
                }
                Spacer()
                if login.checking { ProgressView().controlSize(.small) }
                if login.popupOpen { Button("Đóng cửa sổ phụ") { login.closePopup() } }
                Button("Dán cURL / Cookie") { saveProblem = ""; Task { await login.paste() } }
                    .help("DevTools → Network → chuột phải request có !api → Copy as cURL (bash)")
                Button("Kiểm tra lại") { Task { await login.check(force: true) } }
                    .disabled(login.checking || login.ready != nil)
                Button("Đổi người dùng") { saveProblem = ""; Task { await login.startOver() } }
                    .help("Xóa đăng nhập đang nhớ trong cửa sổ này rồi đăng nhập lại từ đầu")
            }
            .disabled(saving)
            .padding(.horizontal, 20).padding(.vertical, 12)
            .background(AppPalette.surface)
            Hairline()
            BitbucketLoginWebView(container: login.container)
            Hairline()
            HStack(spacing: 12) {
                if !destinations.isEmpty {
                    Picker("Lưu vào", selection: $destination) {
                        ForEach(destinations, id: \.0) { Text($0.1).tag($0.0) }
                    }
                    .frame(maxWidth: 420).disabled(saving)
                }
                Spacer()
                if saving { ProgressView().controlSize(.small) }
                Button("Đóng") { dismiss() }.disabled(saving)
                if savedTo == destination {
                    Label("Đã tự lưu Cookie & CSRF", systemImage: "checkmark.circle.fill").font(GPType.control).foregroundStyle(AppPalette.mint)
                }
                Button(saveProblem.isEmpty ? "Lưu phiên này" : "Lưu lại") { save() }
                .buttonStyle(.primaryAction)
                .disabled(login.ready == nil || saving || savedTo == destination)
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            .background(AppPalette.surface)
        }
        .buttonStyle(.quiet).foregroundStyle(AppPalette.ink)
        .frame(width: 900, height: 680)
        .interactiveDismissDisabled(saving)
        .onChange(of: login.ready?.session) { _, session in
            savedTo = nil
            if session != nil, savesItself { save() }
        }
        .task {
            if pasteFirst { await login.paste() }
            await login.watch()
        }
    }
}

func formatDisplayDate(_ value: String) -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    guard let date = formatter.date(from: value) ?? ISO8601DateFormatter().date(from: value) else { return value }
    return date.formatted(Date.FormatStyle(date: .abbreviated, time: .standard, locale: Locale(identifier: "vi_VN")))
}
