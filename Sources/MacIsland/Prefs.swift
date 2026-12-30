import SwiftUI

struct RGBA: Codable, Equatable {
    var r, g, b, a: Double
    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: a) }
    init(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) { self.r = r; self.g = g; self.b = b; self.a = a }
    init(_ color: Color) {
        let c = NSColor(color).usingColorSpace(.sRGB) ?? .black
        self.init(c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent)
    }
}

enum BarFill: String, Codable, CaseIterable, Identifiable {
    case off, solid, gradient, glass
    var id: Self { self }
    var title: String {
        switch self {
        case .off: "Off"
        case .solid: "Colour"
        case .gradient: "Gradient"
        case .glass: "Blur"
        }
    }
}

enum BarShape: String, Codable, CaseIterable, Identifiable {
    case full, rounded, floating, split
    var id: Self { self }
    var title: String {
        switch self {
        case .full: "Full width"
        case .rounded: "Rounded bottom corners"
        case .floating: "Floating bar"
        case .split: "Split around the notch"
        }
    }
}

struct Prefs: Codable, Equatable {
    // Look
    var islandLook = IslandLook.black
    var islandColor = RGBA(0.42, 0.20, 0.85)
    var islandColor2 = RGBA(0.80, 0.20, 0.50)
    var islandPill = false
    var islandGlow = false
    var alwaysShow = true
    var restLeft = RestItem.text
    var restRight = RestItem.none
    var restText = "✦"
    // Island
    var showMedia = true
    var showVolume = true
    var showBrightness = true
    var showBattery = true
    var showDevices = true
    var replaceSystemHUD = true
    var expandOnHover = true
    // Claude usage
    var claudePill = true
    var claudeShow = ClaudeShow.both
    var claudePlace = ClaudePlace.island
    var claudeOnLock = true
    // Notifications
    var showNotifications = true
    var hideNotificationText = false
    var notificationSeconds = 5.0
    // Lock screen
    var lockScreen = true
    var lockScreenMedia = true
    // Top bar
    var barFill = BarFill.off
    var barShape = BarShape.full
    var barColor = RGBA(0, 0, 0)
    var barColor2 = RGBA(0.25, 0.1, 0.55)
    var barOpacity = 0.85
    var barBorder = false
    var barBorderColor = RGBA(1, 1, 1, 0.25)
    var barShadow = false
    var barSongTitle = false
    var barStats = false
}

final class PrefStore: ObservableObject {
    static let shared = PrefStore()
    private let key = "prefs"
    @Published var p: Prefs { didSet { if p != oldValue { save() } } }

    private init() {
        // Lay saved values over the defaults, so options added later do not reset old ones.
        let base = Prefs()
        guard let saved = UserDefaults.standard.data(forKey: key),
              let savedDict = (try? JSONSerialization.jsonObject(with: saved)) as? [String: Any],
              let baseData = try? JSONEncoder().encode(base),
              var dict = (try? JSONSerialization.jsonObject(with: baseData)) as? [String: Any]
        else { p = base; return }
        dict.merge(savedDict) { $1 }
        p = (try? JSONSerialization.data(withJSONObject: dict))
            .flatMap { try? JSONDecoder().decode(Prefs.self, from: $0) } ?? base
    }

    private func save() {
        if let data = try? JSONEncoder().encode(p) { UserDefaults.standard.set(data, forKey: key) }
    }
}
