import SwiftUI

enum IslandLook: String, Codable, CaseIterable, Identifiable {
    case aurora, sunset, ocean, forest, glass, custom, black
    var id: Self { self }
    var title: String { rawValue.capitalized }

    func colors(_ p: Prefs) -> [RGBA] {
        switch self {
        case .aurora: [RGBA(0.42, 0.20, 0.85), RGBA(0.08, 0.42, 0.75)]
        case .sunset: [RGBA(0.72, 0.16, 0.42), RGBA(0.76, 0.30, 0.10)]
        case .ocean: [RGBA(0.00, 0.40, 0.50), RGBA(0.08, 0.20, 0.60)]
        case .forest: [RGBA(0.05, 0.42, 0.30), RGBA(0.16, 0.30, 0.12)]
        case .glass: [RGBA(0.55, 0.55, 0.58), RGBA(0.30, 0.30, 0.33)]
        case .custom: [p.islandColor, p.islandColor2]
        case .black: [RGBA(0, 0, 0), RGBA(0, 0, 0)]
        }
    }
}

/// What sits left and right of the notch when nothing is happening.
enum RestItem: String, Codable, CaseIterable, Identifiable {
    case none, text, time, date, battery
    var id: Self { self }
    var title: String {
        switch self {
        case .none: "Nothing"
        case .text: "My text or emoji"
        case .time: "Time"
        case .date: "Date"
        case .battery: "Battery"
        }
    }
    /// An empty side takes no room, so the island only grows where there is something to show.
    func width(_ p: Prefs) -> CGFloat {
        switch self {
        case .none: 0
        case .text: p.restText.isEmpty ? 0 : p.restText.count <= 2 ? 32 : 72
        case .time: 58
        case .date, .battery: 72
        }
    }
}

extension RGBA {
    var luminance: Double {
        let red: Double = 0.2126 * r, green: Double = 0.7152 * g, blue: Double = 0.0722 * b
        return red + green + blue
    }
}

struct IslandFill: View {
    var shape: IslandShape
    var p: Prefs

    var body: some View {
        let c = p.islandLook.colors(p)
        if p.islandLook == .glass {
            shape.fill(.ultraThinMaterial).overlay(shape.fill(.black.opacity(0.3)))
        } else {
            let light: Double = c.map(\.luminance).max() ?? 0
            let dim: Double = min(max(0, light - 0.4), 0.55)
            shape.fill(LinearGradient(colors: c.map(\.color), startPoint: .leading, endPoint: .trailing))
                // Text is white, so light custom colours are darkened until it can be read.
                .overlay(shape.fill(.black.opacity(dim)))
        }
    }
}
