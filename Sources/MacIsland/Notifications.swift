import AppKit
import ApplicationServices

struct Note: Equatable {
    var app: String
    var title: String
    var body: String
    var icon: NSImage?
    var element: AXUIElement?
    static func == (a: Note, b: Note) -> Bool { a.app == b.app && a.title == b.title && a.body == b.body }
}

/// Reads notification banners as they appear on screen, through Accessibility.
/// macOS has no public API for other apps' notifications.
final class NotificationReader {
    var onNote: ((Note) -> Void)?
    private let queue = DispatchQueue(label: "notifications")
    private var timer: DispatchSourceTimer?
    private var pid: pid_t = 0
    private var app: AXUIElement?
    private var visible: Set<String>?   // nil until the first scan, which only sets the baseline
    private var loggedShape = false

    var running: Bool { timer != nil }

    func start() {
        guard timer == nil, AXIsProcessTrusted() else { return }
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: 0.4, leeway: .milliseconds(80))
        t.setEventHandler { [weak self] in self?.scan() }
        t.resume()
        timer = t
        Log.write("notifications: started")
    }

    func stop() {
        timer?.cancel()
        timer = nil
        queue.async { self.visible = nil; self.app = nil; self.pid = 0 }
    }

    private func scan() {
        guard let running = NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.apple.notificationcenterui").first else { return }
        if running.processIdentifier != pid || app == nil {
            pid = running.processIdentifier
            let element = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(element, 0.5)
            app = element
        }
        guard let app else { return }
        let windows = attr(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        var banners: [AXUIElement] = []
        for w in windows { collect(w, depth: 0, into: &banners) }

        var now = Set<String>(), fresh: [Note] = []
        for b in banners {
            let (key, note) = parse(b)
            now.insert(key)
            if let visible, !visible.contains(key) { fresh.append(note) }
        }
        visible = now
        // Opening Notification Center reveals the whole history at once; that is not news.
        guard !fresh.isEmpty, fresh.count <= 2, banners.count <= 4 else { return }
        DispatchQueue.main.async { fresh.forEach { self.onNote?($0) } }
    }

    private func collect(_ e: AXUIElement, depth: Int, into out: inout [AXUIElement]) {
        guard depth < 10, out.count < 12 else { return }
        if let sub = attr(e, kAXSubroleAttribute) as? String,
           sub.hasPrefix("AXNotificationCenterBanner") || sub.hasPrefix("AXNotificationCenterAlert") {
            out.append(e)
            if !loggedShape { loggedShape = true; Log.write("notifications: first banner, kind \(sub)") }
            return
        }
        for c in attr(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { collect(c, depth: depth + 1, into: &out) }
    }

    private func parse(_ e: AXUIElement) -> (String, Note) {
        var byID: [String: String] = [:], texts: [String] = []
        func walk(_ x: AXUIElement, _ depth: Int) {
            guard depth < 6 else { return }
            if attr(x, kAXRoleAttribute) as? String == kAXStaticTextRole,
               let v = attr(x, kAXValueAttribute) as? String, !v.isEmpty {
                texts.append(v)
                if let id = attr(x, kAXIdentifierAttribute) as? String { byID[id] = v }
            }
            for c in attr(x, kAXChildrenAttribute) as? [AXUIElement] ?? [] { walk(c, depth + 1) }
        }
        walk(e, 0)
        let desc = attr(e, kAXDescriptionAttribute) as? String ?? ""
        let title = byID["title"] ?? texts.first ?? ""
        let body = [byID["subtitle"], byID["body"]].compactMap { $0 }.joined(separator: " – ")
        // The description reads "App, title, body".
        var name = desc.components(separatedBy: ", ").first ?? ""
        if name.isEmpty || name == title { name = "Notification" }
        let note = Note(app: name, title: title.isEmpty ? name : title,
                        body: body.isEmpty ? texts.dropFirst().joined(separator: " ") : body,
                        icon: Self.icon(for: name), element: e)
        return ([desc, note.title, note.body].joined(separator: "|"), note)
    }

    private func attr(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }

    static func appURL(_ name: String) -> URL? {
        if let r = NSWorkspace.shared.runningApplications.first(where: { $0.localizedName == name }) { return r.bundleURL }
        return ["/Applications", "/System/Applications", "/System/Applications/Utilities"]
            .map { URL(fileURLWithPath: "\($0)/\(name).app") }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    private static func icon(for name: String) -> NSImage? {
        appURL(name).map { NSWorkspace.shared.icon(forFile: $0.path) }
    }

    /// Opens a note: press the real banner if it is still there, otherwise open the app.
    static func open(_ note: Note) {
        if let e = note.element, AXUIElementPerformAction(e, kAXPressAction as CFString) == .success { return }
        if let url = appURL(note.app) { NSWorkspace.shared.openApplication(at: url, configuration: .init()) }
    }
}
