import AppKit

/// Catches the volume and brightness keys so the island replaces the system pop-up.
/// Needs the Accessibility permission. It listens to media keys only, never to typing.
final class MediaKeys {
    enum Key: Int { case volumeUp = 0, volumeDown = 1, brightnessUp = 2, brightnessDown = 3, mute = 7 }
    /// Return true when the key was handled and macOS should not see it.
    var handler: ((Key, _ fine: Bool) -> Bool)?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var consumed = Set<Int>()
    private var logged = Set<Int>()

    var running: Bool { tap != nil }

    func start() {
        guard tap == nil, AXIsProcessTrusted() else { return }
        let systemDefined = CGEventMask(1 << 14)
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                eventsOfInterest: systemDefined, callback: { _, type, event, ctx in
            let me = Unmanaged<MediaKeys>.fromOpaque(ctx!).takeUnretainedValue()
            return me.receive(type, event) ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap else { Log.write("media keys: could not start"); return }
        source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        Log.write("media keys: started")
    }

    func stop() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        CFMachPortInvalidate(tap)
        self.tap = nil
    }

    private func receive(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard let e = NSEvent(cgEvent: event), e.type == .systemDefined, e.subtype.rawValue == 8 else { return false }
        let code = (e.data1 & 0xFFFF_0000) >> 16
        let down = (e.data1 & 0xFF00) >> 8 == 0x0A
        guard let key = Key(rawValue: code) else { return false }
        guard down else { return consumed.remove(code) != nil }
        let mods = e.modifierFlags.intersection([.option, .shift, .control, .command])
        // Option alone opens System Settings; leave that and other shortcuts to macOS.
        guard mods.isEmpty || mods == [.option, .shift] else { return false }
        let taken = handler?(key, mods == [.option, .shift]) == true
        if logged.insert(code).inserted { Log.write("media keys: first \(key), \(taken ? "shown on the island only" : "left to macOS")") }
        guard taken else { return false }
        consumed.insert(code)
        return true
    }
}
