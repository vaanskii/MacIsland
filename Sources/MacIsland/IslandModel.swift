import Combine
import SwiftUI

enum HUD: Equatable {
    case volume(Float, muted: Bool)
    case brightness(Float)
    case battery(BatteryState)
    case device(String)
    case unlocked
}

enum IslandMode: Equatable {
    case idle, rest, compact, hud(HUD), note(Note), expanded
}

final class CountdownTimer: ObservableObject {
    @Published var end: Date?
    @Published var pausedLeft: TimeInterval?
    var onFinish: (() -> Void)?
    private var timer: Timer?

    var active: Bool { end != nil || pausedLeft != nil }
    func left(at now: Date) -> TimeInterval { pausedLeft ?? max(0, end?.timeIntervalSince(now) ?? 0) }

    func start(_ seconds: TimeInterval) {
        pausedLeft = nil
        end = Date().addingTimeInterval(seconds)
        timer?.invalidate()
        timer = .scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            self?.cancel(); self?.onFinish?()
        }
    }
    func togglePause() {
        if let left = pausedLeft { start(left) } else if end != nil {
            pausedLeft = left(at: Date()); end = nil; timer?.invalidate()
        }
    }
    func cancel() { end = nil; pausedLeft = nil; timer?.invalidate() }
}

/// Decides what the island shows. Views and windows only read from it.
final class IslandModel: ObservableObject {
    let store = PrefStore.shared
    let media = NowPlaying()
    let battery = BatteryWatcher()
    let countdown = CountdownTimer()
    let claude = ClaudeUsage()
    var openSettings: () -> Void = {}

    @Published var geometry = NotchGeometry.current()
        ?? NotchGeometry(notch: CGRect(x: 0, y: 0, width: 180, height: 32), screen: .zero, hasNotch: false)
    @Published var hovering = false
    @Published var locked = false
    @Published private var hud: HUD?
    @Published private var note: Note?
    private var hudTimer: Timer?, noteTimer: Timer?
    private var pending: [Note] = []
    private var bag = Set<AnyCancellable>()

    init() {
        for p in [media.objectWillChange, battery.objectWillChange, countdown.objectWillChange, claude.objectWillChange, store.objectWillChange] {
            p.sink { [weak self] in self?.objectWillChange.send() }.store(in: &bag)
        }
        countdown.onFinish = { [weak self] in
            NSSound(named: "Glass")?.play()
            self?.show(Note(app: "Timer", title: "Time's up", body: "Your timer has finished."))
        }
    }

    /// The Claude numbers are part of the island itself, not a separate pill.
    func claudeInside(lock: Bool) -> Bool {
        store.p.claudePill && store.p.claudePlace == .island && (!lock || store.p.claudeOnLock)
    }

    var hasMedia: Bool { store.p.showMedia && media.track != nil }

    var mode: IslandMode {
        if hovering, store.p.expandOnHover, note == nil { return .expanded }
        if let hud { return .hud(hud) }
        if let note { return .note(note) }
        if (store.p.showMedia && media.recent && media.track != nil) || countdown.active { return .compact }
        return store.p.alwaysShow ? .rest : .idle
    }

    /// The lock screen never shows notifications, because anyone can read it.
    var lockMode: IslandMode {
        if let hud { return .hud(hud) }
        if store.p.lockScreenMedia, hasMedia, media.recent { return .expanded }
        return .compact
    }

    /// Height of the closed island. The pill is a little taller, so its colour runs under the notch.
    var rowHeight: CGFloat { geometry.notch.height + (store.p.islandPill ? 5 : 0) }

    func size(_ mode: IslandMode, lock: Bool) -> CGSize {
        let n = geometry.notch.size, row = rowHeight
        switch mode {
        case .idle: return n
        case .rest where claudeInside(lock: lock): return CGSize(width: n.width + 144, height: row)
        case .rest: return CGSize(width: n.width + store.p.restLeft.width(store.p) + store.p.restRight.width(store.p), height: row)
        case .compact:
            let extra: CGFloat = claudeInside(lock: lock) ? (lock ? 84 : 108) : 0
            return CGSize(width: n.width + (lock ? 160 : countdown.active ? 150 : 100) + extra, height: row)
        case .hud(let h):
            var wing: CGFloat = 96
            if case .device = h { wing = 130 }
            if case .unlocked = h { wing = 40 }
            return CGSize(width: n.width + wing * 2, height: row)
        case .note: return CGSize(width: max(400, n.width + 160), height: n.height + 70)
        case .expanded:
            let width = max(440, n.width + 220)
            if lock { return CGSize(width: width, height: n.height + 104) }
            return CGSize(width: width, height: n.height + (hasMedia ? 104 : 0) + 58)
        }
    }

    /// How far the island's centre sits from the notch's centre, when its two sides differ in width.
    func shift(_ mode: IslandMode) -> CGFloat {
        guard mode == .rest, !claudeInside(lock: false) else { return 0 }
        return (store.p.restRight.width(store.p) - store.p.restLeft.width(store.p)) / 2
    }

    func show(_ h: HUD, seconds: TimeInterval = 1.6) {
        hud = h
        hudTimer?.invalidate()
        hudTimer = .scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in self?.hud = nil }
    }

    func show(_ n: Note) {
        guard !locked else { return }
        if note != nil { pending.append(n); return }
        note = n
        scheduleNoteEnd()
    }

    private func scheduleNoteEnd() {
        noteTimer?.invalidate()
        noteTimer = .scheduledTimer(withTimeInterval: store.p.notificationSeconds, repeats: false) { [weak self] _ in
            guard let self else { return }
            // Keep it up while the pointer is on it.
            if self.hovering { self.scheduleNoteEnd() } else { self.dismissNote() }
        }
    }

    func dismissNote() {
        noteTimer?.invalidate()
        note = pending.isEmpty ? nil : pending.removeFirst()
        if note != nil { scheduleNoteEnd() }
    }

    func clearHUD() { hud = nil; hudTimer?.invalidate() }
    func clearNotes() { pending = []; note = nil; noteTimer?.invalidate() }
}
