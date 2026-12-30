import AppKit
import SwiftUI

/// Walks the user through the one permission that only they can give. It stays above System Settings and
/// closes by itself as soon as the permission arrives.
final class AccessGuide {
    static let shared = AccessGuide()
    private var panel: NSPanel?

    /// macOS 27.3 renamed the page and no longer adds the app to the list by itself.
    static var renamed: Bool {
        ProcessInfo.processInfo.isOperatingSystemAtLeast(.init(majorVersion: 27, minorVersion: 3, patchVersion: 0))
    }
    static var pageName: String { renamed ? "System & App Protection Override" : "Accessibility" }

    func show() {
        guard !AXIsProcessTrusted() else { return }
        if panel == nil {
            let w = NSPanel(contentViewController: NSHostingController(rootView: AccessGuideView(close: { [weak self] in self?.close() })))
            w.title = "MacIsland needs your OK"
            w.styleMask = [.titled, .closable, .nonactivatingPanel]
            w.level = .floating
            w.hidesOnDeactivate = false
            w.isReleasedWhenClosed = false
            panel = w
            if let s = NSScreen.main?.visibleFrame { w.setFrameTopLeftPoint(CGPoint(x: s.minX + 40, y: s.maxY - 60)) }
        }
        panel?.orderFrontRegardless()
    }

    func close() { panel?.orderOut(nil) }

    static func openPage() {
        // Tells macOS that this app wants the permission, then opens the page.
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
        if let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

struct AccessGuideView: View {
    var close: () -> Void

    private var steps: [String] {
        AccessGuide.renamed ? [
            "Press Open the page below.",
            "Click + under the list and choose MacIsland. If it is not offered, press Show in Finder below to see where it is.",
            "Click Bypass System Protections, then Allow System & App Protection Override.",
            "Enter your Mac password and click Modify Settings.",
        ] : ["Press Open the page below.", "Turn on the switch next to MacIsland."]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Stop the double pop-ups").font(.title2.bold())
            Text("To hide the Mac's own volume and brightness pop-up, MacIsland needs the permission “\(AccessGuide.pageName)”. Only you can give it.")
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(i + 1).").monospacedDigit().foregroundStyle(.secondary)
                        Text(step)
                    }
                }
            }
            Text("This is a powerful permission: macOS warns that it lets an app control your whole Mac and see what you type. MacIsland uses it only for the volume and brightness keys and for notification banners, and none of that leaves your Mac.")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("Open the page") { AccessGuide.openPage() }.buttonStyle(.borderedProminent)
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
            }
            Divider()
            HStack {
                Text("Don't want to allow it?").foregroundStyle(.secondary)
                Button("Use only the Mac's pop-up") {
                    var p = PrefStore.shared.p
                    p.showVolume = false; p.showBrightness = false; p.showNotifications = false
                    PrefStore.shared.p = p
                    close()
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(20).frame(width: 440)
    }
}
