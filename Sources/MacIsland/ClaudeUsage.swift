import Foundation
import SwiftUI

struct ClaudeLimit: Equatable, Identifiable {
    var id: String, name: String
    var percent: Int
    var resets: Date?
    /// Once the reset time has passed the limit starts again from zero.
    func used(at now: Date) -> Int { if let resets, resets <= now { 0 } else { percent } }
}

/// How much of the Claude plan is used. Claude Code itself fetches the numbers (`claude -p /usage`, which costs
/// no tokens) and saves them in ~/.claude.json. This class reads that one entry and never touches the sign-in.
final class ClaudeUsage: ObservableObject {
    @Published var limits: [ClaudeLimit] = []
    @Published var updated: Date?
    @Published var problem: String?

    private static let every: TimeInterval = 5 * 60
    private let queue = DispatchQueue(label: "claude-usage", qos: .utility)
    private var timer: Timer?
    private var process: Process?
    private var lastTry = Date.distantPast

    var session: ClaudeLimit? { limits.first { $0.id == "session" } }
    var week: ClaudeLimit? { limits.first { $0.id == "weekly_all" } }
    func isOld(at now: Date) -> Bool { updated.map { now.timeIntervalSince($0) > 4 * Self.every } ?? true }

    func start() {
        guard timer == nil else { return }
        timer = .scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.tick() }
        tick()
    }

    func stop() {
        timer?.invalidate(); timer = nil
        process?.terminate()
    }

    func refresh() { if process == nil { run() } }

    private func tick() {
        read { [weak self] in
            guard let self, self.timer != nil, self.process == nil else { return }
            let last = max(self.lastTry, self.updated ?? .distantPast)
            if Date().timeIntervalSince(last) >= Self.every { self.run() }
        }
    }

    private func read(then done: @escaping () -> Void) {
        queue.async { [weak self] in
            let found = Self.load()
            DispatchQueue.main.async {
                if let self, let found {
                    if self.limits != found.0 { self.limits = found.0 }
                    if self.updated != found.1 { self.updated = found.1 }
                }
                done()
            }
        }
    }

    private func run() {
        lastTry = Date()
        let home = NSHomeDirectory()
        let places = ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude", "\(home)/.claude/local/claude"]
        guard let path = places.first(where: FileManager.default.isExecutableFile) else {
            return report("Claude Code is not installed on this Mac.")
        }
        let folder = URL.applicationSupportDirectory.appending(path: "MacIsland")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = ["-p", "/usage", "--no-session-persistence", "--strict-mcp-config", "--setting-sources", ""]
        p.environment = ["HOME": home, "USER": NSUserName(), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "DISABLE_AUTOUPDATER": "1"]
        p.currentDirectoryURL = folder
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        let began = Date()
        p.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.process = nil
                guard self.timer != nil else { return } // turned off while it was running
                self.read {
                    let fresh = self.updated.map { $0 >= began.addingTimeInterval(-60) } ?? false
                    self.report(fresh ? nil : "Claude Code gave no new numbers. Check that you are signed in: open Terminal and run claude.")
                }
            }
        }
        do { try p.run() } catch { return report("Claude Code could not be started.") }
        process = p
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { if p.isRunning { p.terminate() } }
    }

    private func report(_ text: String?) {
        guard problem != text else { return }
        problem = text
        Log.write("claude usage: \(text ?? "working")")
    }

    private static func load() -> ([ClaudeLimit], Date)? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: NSHomeDirectory() + "/.claude.json")),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let saved = root["cachedUsageUtilization"] as? [String: Any] else { return nil }
        return parse(saved)
    }

    static func parse(_ saved: [String: Any]) -> ([ClaudeLimit], Date)? {
        guard let ms = saved["fetchedAtMs"] as? Double,
              let list = (saved["utilization"] as? [String: Any])?["limits"] as? [[String: Any]] else { return nil }
        let limits = list.compactMap { l -> ClaudeLimit? in
            guard let kind = l["kind"] as? String, let percent = l["percent"] as? Double else { return nil }
            let model = ((l["scope"] as? [String: Any])?["model"] as? [String: Any])?["display_name"] as? String
            let name = kind == "session" ? "5 hours" : kind == "weekly_all" ? "Week, all models" : "Week, \(model ?? "other")"
            return ClaudeLimit(id: kind + (model ?? ""), name: name, percent: Int(percent.rounded()),
                               resets: (l["resets_at"] as? String).flatMap(date))
        }
        return limits.isEmpty ? nil : (limits, Date(timeIntervalSince1970: ms / 1000))
    }

    /// The times carry six decimals, which ISO8601DateFormatter does not accept.
    private static func date(_ s: String) -> Date? {
        ISO8601DateFormatter().date(from: s.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression))
    }
}

enum ClaudeShow: String, Codable, CaseIterable, Identifiable {
    case both, session, week
    var id: Self { self }
    var title: String {
        switch self {
        case .both: "5 hours and week"
        case .session: "5 hours only"
        case .week: "Week only"
        }
    }
}

enum ClaudePlace: String, Codable, CaseIterable, Identifiable {
    case island, left, right
    var id: Self { self }
    var title: String {
        switch self {
        case .island: "Inside the island"
        case .left: "Separate, on the left"
        case .right: "Separate, on the right"
        }
    }
}

/// The usage numbers: the 5 hour limit, the week, or both side by side.
struct ClaudeNumbers: View {
    @ObservedObject var usage: ClaudeUsage
    var show: ClaudeShow
    var mark = true
    var dimWeek = true

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { c in
            HStack(spacing: 5) {
                if mark { Image(systemName: "asterisk").font(.system(size: 9, weight: .heavy)) }
                if show != .week { number("5h", "5 hour limit", usage.session, c.date) }
                // The week is dimmer, so the two numbers can be told apart.
                if show != .session { number("Week", "weekly limit", usage.week, c.date, dim: dimWeek) }
            }
            .opacity(usage.isOld(at: c.date) ? 0.55 : 1)
        }
        .foregroundStyle(.white)
    }

    private func number(_ label: String, _ name: String, _ limit: ClaudeLimit?, _ now: Date, dim: Bool = false) -> some View {
        let used = limit?.used(at: now)
        return Text(label + " " + (used.map { "\($0)%" } ?? "–"))
            .font(.system(size: 11, weight: .semibold)).monospacedDigit().lineLimit(1).fixedSize()
            .foregroundStyle((used ?? 0) >= 80 ? .yellow : .white.opacity(dim ? 0.65 : 1))
            .accessibilityLabel("Claude, \(name)")
            .accessibilityValue(used.map { "\($0) percent used" } ?? "unknown")
    }
}

/// The separate pill beside the island, for people who prefer the usage outside it.
struct ClaudePill: View {
    var usage: ClaudeUsage
    var p: Prefs
    var height: CGFloat

    static func width(_ p: Prefs) -> CGFloat { p.claudeShow == .both ? 146 : 88 }

    var body: some View {
        let shape = IslandShape(top: 0, bottom: height / 2, pill: true)
        ClaudeNumbers(usage: usage, show: p.claudeShow, dimWeek: p.claudeShow == .both)
            .frame(width: Self.width(p), height: height)
            .background { IslandFill(shape: shape, p: p) }
            .overlay { if p.islandGlow { shape.stroke(.white.opacity(0.35), lineWidth: 1) } }
            .accessibilityElement(children: .combine)
    }
}
