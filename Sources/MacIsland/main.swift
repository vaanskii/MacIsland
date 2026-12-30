import AppKit
import Combine
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = IslandModel()
    private let audio = AudioWatcher()
    private let keys = MediaKeys()
    private let notes = NotificationReader()
    private var windows: IslandWindows?
    private var topBar: TopBar?
    private var settings: NSWindow?
    private var statusItem: NSStatusItem?
    private var trustTimer: Timer?
    private var bag = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ n: Notification) {
        Log.write("started, notch \(model.geometry.notch), accessibility \(AXIsProcessTrusted())")
        model.openSettings = { [weak self] in self?.showSettings() }
        windows = IslandWindows(model: model)
        topBar = TopBar(model: model)
        if !SkyLight.shared.available { Log.write("lock screen: unavailable on this macOS") }
        makeMenu()

        audio.onVolume = { [weak self] v, m in
            guard let self, self.model.store.p.showVolume else { return }
            self.model.show(.volume(v, muted: m))
        }
        audio.onDevice = { [weak self] name in
            guard let self, self.model.store.p.showDevices else { return }
            self.model.show(.device(name), seconds: 2.5)
        }
        audio.start()
        model.battery.onEvent = { [weak self] s in
            guard let self, self.model.store.p.showBattery else { return }
            self.model.show(.battery(s), seconds: 3)
        }
        model.battery.start()
        notes.onNote = { [weak self] in self?.model.show($0) }
        keys.handler = { [weak self] key, fine in self?.handle(key, fine: fine) ?? false }

        model.store.$p.receive(on: RunLoop.main).sink { [weak self] in self?.apply($0) }.store(in: &bag)
        // Picks up the permission as soon as it is granted, without a restart.
        trustTimer = .scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.apply(self.model.store.p)
        }

        // Asks at every start until it is allowed or the features that need it are off.
        let p = model.store.p
        if p.showNotifications || (p.replaceSystemHUD && (p.showVolume || p.showBrightness)) { AccessGuide.shared.show() }
        if !UserDefaults.standard.bool(forKey: "welcomed") {
            UserDefaults.standard.set(true, forKey: "welcomed")
            showSettings()
        }
    }

    func applicationWillTerminate(_ n: Notification) { model.media.stop(); model.claude.stop() }

    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showSettings(); return false
    }

    private func apply(_ p: Prefs) {
        if p.showMedia { model.media.start() } else { model.media.stop() }
        if p.claudePill { model.claude.start() } else { model.claude.stop() }
        let trusted = AXIsProcessTrusted()
        if trusted { AccessGuide.shared.close() }
        if trusted && p.replaceSystemHUD && (p.showVolume || p.showBrightness) { keys.start() } else { keys.stop() }
        if trusted && p.showNotifications { notes.start() } else if notes.running { notes.stop() }
    }

    private func handle(_ key: MediaKeys.Key, fine: Bool) -> Bool {
        guard !model.locked else { return false }
        let p = model.store.p, step: Float = fine ? 1 / 64 : 1 / 16
        switch key {
        case .volumeUp, .volumeDown, .mute:
            guard p.showVolume, audio.canSetVolume, let v = audio.volume else { return false }
            if key == .mute { audio.setMuted(!audio.muted) } else {
                audio.setVolume(v + (key == .volumeUp ? step : -step))
                if key == .volumeUp, audio.muted { audio.setMuted(false) }
            }
            model.show(.volume(audio.volume ?? v, muted: audio.muted))
        case .brightnessUp, .brightnessDown:
            guard p.showBrightness, let b = Brightness.value else { return false }
            let new = min(max(b + (key == .brightnessUp ? step : -step), 0), 1)
            guard Brightness.set(new) else { return false }
            model.show(.brightness(new))
        }
        return true
    }

    private func makeMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "capsule.fill", accessibilityDescription: "MacIsland")
        let menu = NSMenu()
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit MacIsland", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    @objc private func showSettings() {
        if settings == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(claude: model.claude)))
            w.title = "MacIsland Settings"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.center()
            settings = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settings?.makeKeyAndOrderFront(nil)
    }
}

let app = NSApplication.shared
if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), CommandLine.arguments.count > i + 1 {
    MainActor.assumeIsolated { Snapshot.run(to: CommandLine.arguments[i + 1]) }
    exit(0)
}
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
