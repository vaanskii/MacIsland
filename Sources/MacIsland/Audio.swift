import AudioToolbox
import CoreAudio
import Foundation

/// Watches and sets the volume of the default output device.
final class AudioWatcher {
    var onVolume: ((Float, Bool) -> Void)?
    var onDevice: ((String) -> Void)?

    private var device = AudioObjectID(kAudioObjectUnknown)
    private var last: (Float, Bool)?
    private lazy var volumeListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.volumeChanged() }
    private var quietUntil = Date.distantPast

    private static func address(_ s: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput)
        -> AudioObjectPropertyAddress {
        .init(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private var volumeAddr = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
    private var muteAddr = address(kAudioDevicePropertyMute)

    func start() {
        var addr = Self.address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main) { [weak self] _, _ in
            self?.attach(announce: true)
        }
        attach(announce: false)
    }

    var volume: Float? {
        var v: Float32 = 0, size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(device, &volumeAddr, 0, nil, &size, &v) == noErr ? v : nil
    }

    var muted: Bool {
        var m: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(device, &muteAddr, 0, nil, &size, &m) == noErr && m != 0
    }

    /// False for outputs with fixed volume, such as many HDMI displays.
    var canSetVolume: Bool {
        var settable: DarwinBoolean = false
        return AudioObjectIsPropertySettable(device, &volumeAddr, &settable) == noErr && settable.boolValue
    }

    func setVolume(_ value: Float) {
        var v = min(max(value, 0), 1)
        AudioObjectSetPropertyData(device, &volumeAddr, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
    }

    func setMuted(_ on: Bool) {
        var m: UInt32 = on ? 1 : 0
        AudioObjectSetPropertyData(device, &muteAddr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &m)
    }

    private func attach(announce: Bool) {
        if device != kAudioObjectUnknown {
            AudioObjectRemovePropertyListenerBlock(device, &volumeAddr, .main, volumeListener)
            AudioObjectRemovePropertyListenerBlock(device, &muteAddr, .main, volumeListener)
        }
        var id = AudioObjectID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = Self.address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        let changed = id != device
        device = id
        guard id != kAudioObjectUnknown else { return }
        AudioObjectAddPropertyListenerBlock(id, &volumeAddr, .main, volumeListener)
        AudioObjectAddPropertyListenerBlock(id, &muteAddr, .main, volumeListener)
        last = volume.map { ($0, muted) }
        quietUntil = Date().addingTimeInterval(1) // a new device reports its own level; that is not a user change
        if announce, changed { onDevice?(name) }
    }

    private var name: String {
        var addr = Self.address(kAudioObjectPropertyName, kAudioObjectPropertyScopeGlobal)
        var cf: Unmanaged<CFString>?, size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &cf) == noErr else { return "Speakers" }
        return cf?.takeRetainedValue() as String? ?? "Speakers"
    }

    private func volumeChanged() {
        guard let v = volume else { return }
        let m = muted
        if let last, abs(last.0 - v) < 0.001, last.1 == m { return }
        last = (v, m)
        if Date() > quietUntil { onVolume?(v, m) }
    }
}
