import AppKit
import Combine
import SwiftUI

/// A transparent panel at the top of the screen. It never becomes the active app.
final class IslandPanel: NSPanel {
    static let size = CGSize(width: 820, height: 260) // room for the Claude pill on either side

    init(_ view: IslandView) {
        super.init(contentRect: CGRect(origin: .zero, size: Self.size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isMovable = false
        level = .init(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        contentView = ClickThroughHost(rootView: view)
    }
    override var canBecomeKey: Bool { false }
    // AppKit would otherwise push the panel below the menu bar.
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }

    func place(_ g: NotchGeometry) {
        setFrame(CGRect(x: (g.notch.midX - Self.size.width / 2).rounded(), y: g.screen.maxY - Self.size.height,
                        width: Self.size.width, height: Self.size.height), display: true)
    }
}

/// Buttons work on the first click although the app is never active.
final class ClickThroughHost: NSHostingView<IslandView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var safeAreaInsets: NSEdgeInsets { .init() }
}

final class IslandWindows {
    private let model: IslandModel
    private let main: IslandPanel
    private let lock: IslandPanel
    private var monitors: [Any] = []
    private var follow: Timer?
    private var openDelay: Timer?
    private var bag = Set<AnyCancellable>()

    init(model: IslandModel) {
        self.model = model
        main = IslandPanel(IslandView(model: model))
        lock = IslandPanel(IslandView(model: model, lock: true))
        main.ignoresMouseEvents = true
        main.place(model.geometry)
        main.orderFrontRegardless()

        // Watch the pointer so the panel takes clicks only when the pointer is on the island itself.
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: moves, handler: { [weak self] _ in self?.track() }) {
            monitors.append(m)
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.relayout() }
        let d = DistributedNotificationCenter.default()
        d.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            self?.didLock()
        }
        d.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            self?.didUnlock()
        }
        // Started while the screen is already locked, for example after an update.
        if (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true { didLock() }
    }

    private func relayout() {
        guard let g = NotchGeometry.current() else { return }
        model.geometry = g
        main.place(g)
        lock.place(g)
        main.orderFrontRegardless()
    }

    // MARK: Pointer

    private var hitRect: CGRect {
        let g = model.geometry, s = model.size(model.mode, lock: false)
        return CGRect(x: g.notch.midX + model.shift(model.mode) - s.width / 2, y: g.screen.maxY - s.height, width: s.width, height: s.height + 1)
    }

    private func track() {
        guard !model.locked else { return }
        let inside = hitRect.contains(NSEvent.mouseLocation)
        if main.ignoresMouseEvents == inside { main.ignoresMouseEvents = !inside }
        if inside {
            if !model.hovering, openDelay == nil {
                // A short delay, so passing over the notch does not open the island.
                openDelay = .scheduledTimer(withTimeInterval: 0.14, repeats: false) { [weak self] _ in
                    guard let self else { return }
                    self.openDelay = nil
                    if self.hitRect.contains(NSEvent.mouseLocation) { self.model.hovering = true }
                }
            }
            // The global monitor is silent while the pointer is over our own window.
            if follow == nil {
                follow = .scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in self?.track() }
            }
        } else {
            openDelay?.invalidate(); openDelay = nil
            follow?.invalidate(); follow = nil
            if model.hovering { model.hovering = false }
        }
    }

    // MARK: Lock screen

    private func didLock() {
        Log.write("lock screen: locked")
        model.locked = true
        model.hovering = false
        follow?.invalidate(); follow = nil
        model.clearNotes()
        guard model.store.p.lockScreen, SkyLight.shared.available else { return }
        lock.place(model.geometry)
        lock.alphaValue = 1
        lock.orderFrontRegardless()
        SkyLight.shared.raise(lock)
    }

    private func didUnlock() {
        Log.write("lock screen: unlocked, panel visible \(lock.isVisible)")
        model.locked = false
        if model.store.p.lockScreen { model.show(.unlocked, seconds: 1.4) }
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.35; lock.animator().alphaValue = 0 },
                                             completionHandler: { [weak self] in
            if self?.model.locked == false { self?.lock.orderOut(nil) }
        })
    }
}
