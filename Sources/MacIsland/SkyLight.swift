import AppKit

/// Puts a window above the lock screen by moving it to its own high-level space.
/// Private API: every symbol is looked up at run time and a missing one just disables the feature.
/// Call signatures and levels follow github.com/Lakr233/SkyLightWindow.
final class SkyLight {
    static let shared = SkyLight()
    private typealias Main = @convention(c) () -> Int32
    private typealias Create = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias Level = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias Show = @convention(c) (Int32, CFArray) -> Int32
    private typealias Add = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32
    private static let aboveLockScreen: Int32 = 400

    private var connection: Int32 = 0
    private var space: Int32 = 0
    private var addFn: Add?

    private init() {
        let lib = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
        func sym<T>(_ name: String, _ type: T.Type) -> T? { dlsym(lib, name).map { unsafeBitCast($0, to: type) } }
        guard let main = sym("SLSMainConnectionID", Main.self), let create = sym("SLSSpaceCreate", Create.self),
              let level = sym("SLSSpaceSetAbsoluteLevel", Level.self), let show = sym("SLSShowSpaces", Show.self),
              let add = sym("SLSSpaceAddWindowsAndRemoveFromSpaces", Add.self) else {
            Log.write("lock screen: private symbols missing, feature off"); return
        }
        connection = main()
        space = create(connection, 1, 0)
        let l = level(connection, space, Self.aboveLockScreen)
        let s = show(connection, [space] as CFArray)
        Log.write("lock screen: space \(space), set level \(l), show \(s)")
        if space != 0 { addFn = add }
    }

    var available: Bool { addFn != nil }

    func raise(_ window: NSWindow) {
        guard let addFn else { return }
        let r = addFn(connection, space, [window.windowNumber] as CFArray, 7)
        Log.write("lock screen: add window \(window.windowNumber) returned \(r)")
    }
}
