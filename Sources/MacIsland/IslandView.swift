import SwiftUI

/// The notch outline: small outward curves at the top, rounded corners at the bottom.
struct IslandShape: Shape {
    var top: CGFloat, bottom: CGFloat
    var pill = false
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(top, bottom) }
        set { top = newValue.first; bottom = newValue.second }
    }
    func path(in r: CGRect) -> Path {
        if pill { return Path(roundedRect: r, cornerRadius: min(bottom, r.height / 2), style: .continuous) }
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + top, y: r.minY + top), control: CGPoint(x: r.minX + top, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + top, y: r.maxY - bottom))
        p.addQuadCurve(to: CGPoint(x: r.minX + top + bottom, y: r.maxY), control: CGPoint(x: r.minX + top, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - top - bottom, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - top, y: r.maxY - bottom), control: CGPoint(x: r.maxX - top, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - top, y: r.minY + top))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - top, y: r.minY))
        p.closeSubpath()
        return p
    }
}

struct IslandView: View {
    @ObservedObject var model: IslandModel
    var lock = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var mode: IslandMode { lock ? model.lockMode : model.mode }
    private var notch: CGSize { model.geometry.notch.size }
    private var tall: Bool {
        switch mode { case .expanded, .note: true; default: false }
    }

    var body: some View {
        let size = model.size(mode, lock: lock)
        let p = model.store.p
        // Idle must match the real notch, so it stays black and square at the top.
        let idle = mode == .idle
        let pill = p.islandPill && !idle
        let flare: CGFloat = idle || pill ? 0 : tall ? 12 : 6
        let shape = IslandShape(top: flare, bottom: tall ? 28 : pill ? 19 : 11, pill: pill)
        ZStack(alignment: .top) {
            if idle { shape.fill(.black) } else { IslandFill(shape: shape, p: p) }
            content
                .frame(width: size.width, height: size.height, alignment: .top)
                .clipped()
        }
        .frame(width: size.width + flare * 2, height: size.height)
        .clipShape(shape)
        .overlay { if p.islandGlow && !idle { shape.stroke(.white.opacity(0.35), lineWidth: 1) } }
        .shadow(color: p.islandGlow && !idle && p.islandLook != .black
                ? p.islandLook.colors(p)[0].color.opacity(0.7) : .clear, radius: 7)
        .shadow(color: .black.opacity(tall ? 0.45 : 0), radius: 14, y: 6)
        // Without a real notch there is nothing to blend into, so an idle island is hidden.
        .opacity(mode == .idle && !model.geometry.hasNotch ? 0 : 1)
        .overlay(alignment: .top) {
            if p.claudePill && p.claudePlace != .island && (!lock || p.claudeOnLock) {
                // Beside the island in every state; it slides along when the island grows.
                let away = (size.width + ClaudePill.width(p)) / 2 + flare + 6
                ClaudePill(usage: model.claude, p: p, height: notch.height - 8).fixedSize()
                    .offset(x: p.claudePlace == .right ? away : -away, y: 4)
            }
        }
        .offset(x: model.shift(mode))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.38, dampingFraction: 0.78), value: size)
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
    }

    @ViewBuilder private var content: some View {
        switch mode {
        case .idle: Color.clear
        case .rest: rest.transition(.opacity)
        case .compact: compact.transition(.opacity)
        case .hud(let h): HUDView(hud: h, notch: row).transition(.opacity)
        case .note(let n): noteView(n).transition(.opacity)
        case .expanded: expanded.transition(.opacity)
        }
    }

    private var row: CGSize { CGSize(width: notch.width, height: model.rowHeight) }
    /// Coloured details only read well on black; on a coloured island they are white.
    private func accent(_ c: Color) -> Color { model.store.p.islandLook == .black ? c : .white }

    private var inside: Bool { model.claudeInside(lock: lock) }
    /// Both sides are equally wide, so the notch stays in the middle. With one number, the mark sits opposite it.
    @ViewBuilder private var claudeLeft: some View {
        if model.store.p.claudeShow == .both { ClaudeNumbers(usage: model.claude, show: .session, mark: mode == .rest) }
        else { Image(systemName: "asterisk").font(.system(size: 10, weight: .heavy)) }
    }
    private var claudeRight: some View {
        let show = model.store.p.claudeShow
        return ClaudeNumbers(usage: model.claude, show: show == .both ? .week : show, mark: false, dimWeek: false)
    }

    private var rest: some View {
        let p = model.store.p
        return HStack(spacing: 0) {
            if inside { claudeLeft.frame(maxWidth: .infinity) } else { restItem(p.restLeft).frame(width: p.restLeft.width(p)) }
            Color.clear.frame(width: notch.width)
            if inside { claudeRight.frame(maxWidth: .infinity) } else { restItem(p.restRight).frame(width: p.restRight.width(p)) }
        }
        .font(.system(size: 13, weight: .semibold)).lineLimit(1).frame(height: row.height)
    }

    @ViewBuilder private func restItem(_ item: RestItem) -> some View {
        switch item {
        case .none: Color.clear
        case .text: Text(model.store.p.restText).minimumScaleFactor(0.6).padding(.horizontal, 4)
        case .time: TimelineView(.everyMinute) { Text($0.date, format: .dateTime.hour().minute()).monospacedDigit() }
        case .date: TimelineView(.everyMinute) { Text($0.date, format: .dateTime.day().month(.abbreviated)) }
        case .battery: BatteryLabel(state: model.battery.state)
        }
    }

    /// Content sits left and right of the camera; nothing is ever drawn behind it.
    private var compact: some View {
        HStack(spacing: 0) {
            HStack(spacing: 8) {
                if lock {
                    Image(systemName: "lock.fill").font(.system(size: 13, weight: .semibold))
                    if inside { BatteryLabel(state: model.battery.state) }
                } else {
                    if model.countdown.active { Image(systemName: "timer").foregroundStyle(accent(.orange)) }
                    else { Artwork(image: model.media.track?.art, size: 22, corner: 6) }
                    if inside { claudeLeft }
                }
            }
            .frame(maxWidth: .infinity)
            Color.clear.frame(width: notch.width)
            HStack(spacing: 8) {
                if lock {
                    if inside { ClaudeNumbers(usage: model.claude, show: model.store.p.claudeShow, mark: false, dimWeek: false) }
                    else { BatteryLabel(state: model.battery.state) }
                } else {
                    if inside { claudeRight }
                    if model.countdown.active { CountdownLabel(countdown: model.countdown).foregroundStyle(accent(.orange)) }
                    else { Bars(playing: model.media.track?.playing ?? false, tint: accent(model.media.track?.tint ?? .white)) }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .font(.system(size: 13, weight: .medium))
        .frame(height: row.height)
    }

    private func noteView(_ n: Note) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(n.app).lineLimit(1)
                Spacer(minLength: notch.width)
                Text("now")
            }
            .font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.8))
            .padding(.horizontal, 18).frame(height: notch.height)
            HStack(spacing: 12) {
                Group {
                    if let icon = n.icon { Image(nsImage: icon).resizable() }
                    else { Image(systemName: n.app == "Timer" ? "timer" : "bell.fill").font(.system(size: 20)) }
                }
                .frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 2) {
                    let hide = model.store.p.hideNotificationText
                    Text(hide ? n.app : n.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(hide ? "New notification" : n.body).font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.85)).lineLimit(2)
                }
                Spacer(minLength: 0)
                IconButton("xmark", label: "Dismiss", size: 11) { model.dismissNote() }
            }
            .padding(.horizontal, 18).frame(height: 58)
        }
        .contentShape(Rectangle())
        .onTapGesture { NotificationReader.open(n); model.dismissNote() }
    }

    private var expanded: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if lock { Image(systemName: "lock.fill") }
                else { IconButton("gearshape.fill", label: "Settings", size: 12) { model.openSettings() } }
                if inside { BatteryLabel(state: model.battery.state) }
                Spacer(minLength: notch.width)
                if inside { ClaudeNumbers(usage: model.claude, show: model.store.p.claudeShow, mark: false, dimWeek: false) }
                else { BatteryLabel(state: model.battery.state) }
            }
            .font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.85))
            .padding(.horizontal, 18).frame(height: notch.height)
            if model.hasMedia, let t = model.media.track {
                Player(track: tinted(t), media: model.media).padding(.horizontal, 18).frame(height: 96)
            }
            if !lock { timerRow.padding(.horizontal, 18).frame(height: 50) }
        }
    }

    private func tinted(_ t: Track) -> Track { var t = t; t.tint = accent(t.tint); return t }

    private var timerRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "timer").foregroundStyle(accent(.orange))
            if model.countdown.active {
                CountdownLabel(countdown: model.countdown).font(.system(size: 17, weight: .semibold))
                Spacer()
                IconButton(model.countdown.pausedLeft == nil ? "pause.fill" : "play.fill",
                           label: "Pause or resume timer") { model.countdown.togglePause() }
                IconButton("xmark", label: "Cancel timer") { model.countdown.cancel() }
            } else {
                Text("Timer").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                Spacer()
                ForEach([1, 5, 15, 25, 60], id: \.self) { m in
                    Button("\(m)m") { model.countdown.start(Double(m) * 60) }
                        .buttonStyle(.plain).font(.system(size: 12, weight: .medium))
                        .frame(width: 42, height: 26).background(.white.opacity(0.12), in: Capsule())
                        .accessibilityLabel("Start a \(m) minute timer")
                }
            }
        }
    }
}

struct HUDView: View {
    var hud: HUD
    var notch: CGSize

    var body: some View {
        HStack(spacing: 0) {
            left.frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 14)
            Color.clear.frame(width: notch.width)
            right.frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 14)
        }
        .font(.system(size: 13, weight: .medium)).lineLimit(1).frame(height: notch.height)
    }

    @ViewBuilder private var left: some View {
        switch hud {
        case .volume(let v, let m):
            Image(systemName: m || v == 0 ? "speaker.slash.fill" : "speaker.wave.3.fill", variableValue: Double(v))
        case .brightness: Image(systemName: "sun.max.fill")
        case .battery(let b): Text(b.pluggedIn ? "Charging" : b.percent <= 20 ? "Low battery" : "On battery")
        case .device: Image(systemName: "hifispeaker.fill")
        case .unlocked: Image(systemName: "lock.open.fill")
        }
    }

    @ViewBuilder private var right: some View {
        switch hud {
        case .volume(let v, let m): LevelBar(value: m ? 0 : v)
        case .brightness(let v): LevelBar(value: v)
        case .battery(let b): BatteryLabel(state: b)
        case .device(let name): Text(name).truncationMode(.tail)
        case .unlocked: Image(systemName: "checkmark").foregroundStyle(.green)
        }
    }
}

struct LevelBar: View {
    var value: Float
    var body: some View {
        Capsule().fill(.white.opacity(0.22)).frame(width: 72, height: 6)
            .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: 72 * CGFloat(min(max(value, 0), 1))) }
            .clipShape(Capsule())
            .animation(.easeOut(duration: 0.12), value: value)
            .accessibilityLabel("Level").accessibilityValue("\(Int(value * 100)) percent")
    }
}

struct BatteryLabel: View {
    var state: BatteryState?
    var body: some View {
        if let s = state {
            HStack(spacing: 4) {
                Text("\(s.percent)%").monospacedDigit()
                Image(systemName: s.pluggedIn ? "battery.100percent.bolt" : icon(s.percent))
                    .foregroundStyle(s.pluggedIn ? .green : s.percent <= 20 ? .red : .white)
            }
        }
    }
    private func icon(_ p: Int) -> String {
        p > 87 ? "battery.100percent" : p > 62 ? "battery.75percent" : p > 37 ? "battery.50percent"
            : p > 10 ? "battery.25percent" : "battery.0percent"
    }
}

struct CountdownLabel: View {
    @ObservedObject var countdown: CountdownTimer
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { c in
            Text(clock(countdown.left(at: c.date).rounded(.up))).monospacedDigit()
        }
    }
}

struct Artwork: View {
    var image: NSImage?
    var size: CGFloat, corner: CGFloat
    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill) }
            else { Image(systemName: "music.note").font(.system(size: size * 0.5))
                .frame(width: size, height: size).background(.white.opacity(0.12)) }
        }
        .frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}

/// Moving bars while music plays. Decorative: it does not follow the actual sound.
struct Bars: View {
    var playing: Bool
    var tint: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 15, paused: !playing || reduceMotion)) { c in
            let t = c.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2) {
                ForEach(0..<5, id: \.self) { i in
                    let wave = abs(sin(t * (2.6 + Double(i) * 0.7) + Double(i) * 1.3))
                    Capsule().fill(tint).frame(width: 2.5, height: playing ? 4 + 11 * wave : 4)
                }
            }
            .frame(height: 16)
        }
    }
}

struct IconButton: View {
    var symbol: String, label: String, size: CGFloat, action: () -> Void
    @State private var over = false
    init(_ symbol: String, label: String, size: CGFloat = 14, action: @escaping () -> Void) {
        self.symbol = symbol; self.label = label; self.size = size; self.action = action
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold))
                .frame(width: size + 14, height: size + 14)
                .background(.white.opacity(over ? 0.18 : 0), in: Circle()).contentShape(Circle())
        }
        .buttonStyle(.plain).onHover { over = $0 }.accessibilityLabel(label)
    }
}

struct Player: View {
    var track: Track
    var media: NowPlaying

    var body: some View {
        HStack(spacing: 14) {
            Artwork(image: track.art, size: 76, corner: 14)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(track.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                        Text(track.artist).font(.system(size: 12)).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Bars(playing: track.playing, tint: track.tint)
                }
                if track.duration > 0 { Scrubber(track: track, media: media) }
                HStack(spacing: 14) {
                    Spacer()
                    IconButton("backward.fill", label: "Previous track") { media.previous() }
                    IconButton(track.playing ? "pause.fill" : "play.fill", label: "Play or pause", size: 18) { media.toggle() }
                    IconButton("forward.fill", label: "Next track") { media.next() }
                    Spacer()
                }
                .frame(height: 26)
            }
        }
    }
}

struct Scrubber: View {
    var track: Track
    var media: NowPlaying
    @State private var drag: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { c in
            let pos = drag ?? track.position(at: c.date)
            HStack(spacing: 8) {
                Text(clock(pos))
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.2))
                        Capsule().fill(track.tint).frame(width: g.size.width * CGFloat(min(pos / track.duration, 1)))
                    }
                    .frame(height: 5).frame(maxHeight: .infinity).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { drag = track.duration * Double(min(max($0.location.x / g.size.width, 0), 1)) }
                        .onEnded { _ in if let drag { media.seek(to: drag) }; drag = nil })
                }
                Text(clock(track.duration))
            }
            .font(.system(size: 10, weight: .medium)).monospacedDigit().foregroundStyle(.white.opacity(0.8))
        }
        .frame(height: 12)
    }
}

func clock(_ seconds: Double) -> String {
    let s = Int(max(0, seconds))
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}
