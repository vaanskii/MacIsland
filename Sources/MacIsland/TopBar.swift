import AppKit
import Combine
import SwiftUI

struct TopBarView: View {
    @ObservedObject var store: PrefStore
    @ObservedObject var model: IslandModel

    var body: some View {
        let p = store.p
        GeometryReader { g in
            ZStack {
                switch p.barShape {
                case .full: piece(Rectangle(), p)
                case .rounded:
                    piece(UnevenRoundedRectangle(bottomLeadingRadius: 12, bottomTrailingRadius: 12, style: .continuous), p)
                case .floating: piece(Capsule(), p).padding(.horizontal, 6).padding(.vertical, 2)
                case .split:
                    let gap = model.geometry.notch.width + 24
                    HStack(spacing: gap) { piece(Capsule(), p); piece(Capsule(), p) }
                        .padding(.horizontal, 6).padding(.vertical, 2)
                }
            }
            .frame(width: g.size.width, height: model.geometry.barHeight)
        }
    }

    @ViewBuilder private func piece<S: InsettableShape>(_ shape: S, _ p: Prefs) -> some View {
        Group {
            switch p.barFill {
            case .off: Color.clear
            case .solid: shape.fill(p.barColor.color).opacity(p.barOpacity)
            case .gradient:
                shape.fill(LinearGradient(colors: [p.barColor.color, p.barColor2.color], startPoint: .leading, endPoint: .trailing))
                    .opacity(p.barOpacity)
            case .glass:
                Blur().clipShape(shape).overlay(shape.fill(p.barColor.color.opacity(0.25 * p.barOpacity)))
            }
        }
        .overlay { if p.barBorder { shape.strokeBorder(p.barBorderColor.color, lineWidth: 1) } }
        .shadow(color: .black.opacity(p.barShadow ? 0.4 : 0), radius: 6, y: 2)
    }
}

private struct Blur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow; v.blendingMode = .behindWindow; v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

extension NotchGeometry {
    /// Menu bar height; one point taller than the notch on notched Macs.
    var barHeight: CGFloat { hasNotch ? notch.height + 1 : notch.height }
}

/// Paints behind the menu bar and adds our own menu bar items. It changes nothing in macOS itself,
/// so quitting the app puts everything back.
final class TopBar {
    private let model: IslandModel
    private var panel: NSPanel?
    private var song: NSStatusItem?, stats: NSStatusItem?
    private var statsTimer: Timer?
    private var lastTicks: (busy: Double, total: Double)?
    private var bag = Set<AnyCancellable>()

    init(model: IslandModel) {
        self.model = model
        model.objectWillChange.debounce(for: .milliseconds(60), scheduler: RunLoop.main)
            .sink { [weak self] in self?.update() }.store(in: &bag)
        update()
    }

    private func update() {
        let p = model.store.p
        if p.barFill == .off && !p.barBorder {
            panel?.orderOut(nil); panel = nil
        } else {
            let w = panel ?? makePanel()
            panel = w
            let s = model.geometry.screen, h = model.geometry.barHeight + 12 // room for the shadow
            let f = CGRect(x: s.minX, y: s.maxY - h, width: s.width, height: h)
            if w.frame != f { w.setFrame(f, display: true) }
            if !w.isVisible { w.orderFrontRegardless() }
        }

        let track = model.media.track
        if p.barSongTitle, let track, model.media.recent {
            let item = song ?? NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            song = item
            let text = track.artist.isEmpty ? track.title : "\(track.title) – \(track.artist)"
            let short = text.count > 32 ? text.prefix(31) + "…" : Substring(text)
            if item.button?.title != "♪ \(short)" { item.button?.title = "♪ \(short)" }
        } else if let song { NSStatusBar.system.removeStatusItem(song); self.song = nil }

        if p.barStats, stats == nil {
            stats = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            stats?.button?.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
            statsTimer = .scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.refreshStats() }
            refreshStats()
        } else if !p.barStats, let stats {
            NSStatusBar.system.removeStatusItem(stats); self.stats = nil
            statsTimer?.invalidate(); statsTimer = nil; lastTicks = nil
        }
    }

    private func makePanel() -> NSPanel {
        let w = BarPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = false
        w.ignoresMouseEvents = true; w.hidesOnDeactivate = false; w.isReleasedWhenClosed = false
        w.level = .init(rawValue: NSWindow.Level.mainMenu.rawValue - 1)
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        let host = NSHostingView(rootView: TopBarView(store: model.store, model: model))
        host.safeAreaRegions = []
        w.contentView = host
        return w
    }

    private final class BarPanel: NSPanel {
        override var canBecomeKey: Bool { false }
        override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
    }

    private func refreshStats() {
        let host = mach_host_self()
        var cpu = host_cpu_load_info(), n = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / 4)
        _ = withUnsafeMutablePointer(to: &cpu) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &n) }
        }
        let t = cpu.cpu_ticks, busy = Double(t.0) + Double(t.1) + Double(t.3), total = busy + Double(t.2)
        var load = 0.0
        if let l = lastTicks, total > l.total { load = (busy - l.busy) / (total - l.total) }
        lastTicks = (busy, total)

        var vm = vm_statistics64(), m = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / 4)
        _ = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(m)) { host_statistics64(host, HOST_VM_INFO64, $0, &m) }
        }
        let pages = Double(vm.active_count) + Double(vm.wire_count) + Double(vm.compressor_page_count)
        let used = pages * Double(vm_kernel_page_size) / Double(ProcessInfo.processInfo.physicalMemory)
        stats?.button?.title = String(format: "CPU %d%%  RAM %d%%", Int(load * 100), Int(used * 100))
    }
}
