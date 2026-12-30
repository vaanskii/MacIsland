import AppKit
import SwiftUI

/// Developer tool: `MacIsland --snapshot <folder>` draws every island state with sample data, then quits.
@MainActor enum Snapshot {
    static func run(to folder: String) {
        let dir = URL(fileURLWithPath: folder)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let model = IslandModel()
        model.battery.state = BatteryState(percent: 76, pluggedIn: false, charging: false)
        func save(_ name: String, lock: Bool = false) {
            let view = IslandView(model: model, lock: lock).frame(width: IslandPanel.size.width, height: IslandPanel.size.height)
                .background(LinearGradient(colors: [.teal, .indigo], startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .top) { // the physical notch
                    IslandShape(top: 0, bottom: 10).fill(.black)
                        .frame(width: model.geometry.notch.width, height: model.geometry.notch.height)
                }
            let r = ImageRenderer(content: view)
            r.scale = 2
            guard let cg = r.cgImage else { print("failed", name); return }
            try? NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?
                .write(to: dir.appendingPathComponent(name + ".png"))
        }
        model.claude.limits = [ClaudeLimit(id: "session", name: "5 hours", percent: 30), ClaudeLimit(id: "weekly_all", name: "Week, all models", percent: 84)]
        model.claude.updated = Date()
        save("01-rest")
        model.show(.volume(0.6, muted: false)); save("02-volume")
        model.show(.brightness(0.35)); save("03-brightness")
        model.show(.battery(BatteryState(percent: 76, pluggedIn: true, charging: true))); save("04-charging")
        model.show(.device("AirPods Pro")); save("05-device")
        model.clearHUD()
        model.show(Note(app: "Messages", title: "Sample sender", body: "A sample message that is long enough to run onto a second line of the banner.",
                        icon: NSWorkspace.shared.icon(forFile: "/System/Applications/Messages.app")))
        save("06-notification"); model.clearNotes()
        model.hovering = true; save("07-open-no-music"); model.hovering = false
        model.countdown.start(300); save("08-timer")
        model.hovering = true; save("09-open-timer"); model.hovering = false; model.countdown.cancel()
        save("10-lock-no-music", lock: true)
        let art = NSImage(size: CGSize(width: 100, height: 100), flipped: false) { r in
            NSGradient(starting: .systemOrange, ending: .systemPink)?.draw(in: r, angle: 45); return true
        }
        model.media.track = Track(title: "Sample Song", artist: "Sample Artist", duration: 215, elapsed: 83, rate: 1, art: art, tint: .orange)
        model.media.recent = true
        save("11-music"); save("12-lock-music", lock: true)
        model.hovering = true; save("13-open-music")
        print("saved to", folder)
    }
}
