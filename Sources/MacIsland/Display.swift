import AppKit

/// Built-in display brightness, through the private DisplayServices framework.
enum Brightness {
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private static let lib = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private static let getFn = dlsym(lib, "DisplayServicesGetBrightness").map { unsafeBitCast($0, to: Get.self) }
    private static let setFn = dlsym(lib, "DisplayServicesSetBrightness").map { unsafeBitCast($0, to: Set.self) }

    private static var display: CGDirectDisplayID? {
        NSScreen.screens.compactMap {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
        }.first { CGDisplayIsBuiltin($0) != 0 }
    }

    static var value: Float? {
        guard let display, let getFn else { return nil }
        var v: Float = 0
        return getFn(display, &v) == 0 ? v : nil
    }

    static func set(_ v: Float) -> Bool {
        guard let display, let setFn else { return false }
        return setFn(display, min(max(v, 0), 1)) == 0
    }
}

struct NotchGeometry: Equatable {
    var notch: CGRect       // screen coordinates, touching the top edge
    var screen: CGRect
    var hasNotch: Bool

    static func current() -> NotchGeometry? {
        let notched = NSScreen.screens.first { $0.safeAreaInsets.top > 0 }
        guard let s = notched ?? NSScreen.screens.first else { return nil }
        if notched != nil, let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea {
            let h = s.safeAreaInsets.top
            return .init(notch: CGRect(x: l.maxX, y: s.frame.maxY - h, width: r.minX - l.maxX, height: h),
                         screen: s.frame, hasNotch: true)
        }
        let h = max(s.frame.maxY - s.visibleFrame.maxY, 24)
        return .init(notch: CGRect(x: s.frame.midX - 90, y: s.frame.maxY - h, width: 180, height: h),
                     screen: s.frame, hasNotch: false)
    }
}
