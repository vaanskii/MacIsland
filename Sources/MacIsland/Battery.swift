import Foundation
import IOKit.ps

struct BatteryState: Equatable {
    var percent = 100
    var pluggedIn = false
    var charging = false
}

final class BatteryWatcher: ObservableObject {
    @Published var state: BatteryState?
    /// Called when the charger is connected or removed, and when the charge falls to 20 % or 10 %.
    var onEvent: ((BatteryState) -> Void)?

    func start() {
        state = Self.read()
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        guard let src = IOPSNotificationCreateRunLoopSource({ ctx in
            Unmanaged<BatteryWatcher>.fromOpaque(ctx!).takeUnretainedValue().update()
        }, ctx)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
    }

    private func update() {
        guard let new = Self.read(), new != state else { return }
        let old = state
        state = new
        guard let old else { return }
        let low = !new.pluggedIn && [20, 10].contains { old.percent > $0 && new.percent <= $0 }
        if old.pluggedIn != new.pluggedIn || low { onEvent?(new) }
    }

    private static func read() -> BatteryState? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for item in list {
            guard let d = IOPSGetPowerSourceDescription(info, item)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let cur = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0
            else { continue }
            return BatteryState(percent: cur * 100 / max,
                                pluggedIn: d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
                                charging: d[kIOPSIsChargingKey] as? Bool ?? false)
        }
        return nil
    }
}
