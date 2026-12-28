import Foundation

/// Brings an auto-hidden Dock on screen while the launcher is open.
/// Uses the private CoreDock functions: there is no public way to do it.
enum DockReveal {
    private typealias Get = @convention(c) () -> DarwinBoolean
    private typealias Set = @convention(c) (DarwinBoolean) -> Void
    private static let pending = "restoreDockAutoHide"

    private static func symbol<T>(_ name: String) -> T? {
        let path = "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices"
        guard let handle = dlopen(path, RTLD_LAZY), let pointer = dlsym(handle, name) else { return nil }
        return unsafeBitCast(pointer, to: T.self)
    }

    private static func setAutoHide(_ on: Bool) {
        let set: Set? = symbol("CoreDockSetAutoHideEnabled")
        set?(DarwinBoolean(on))
    }

    /// Returns the space the Dock takes at the bottom, nil if it was not auto-hidden.
    static func show() -> CGFloat? {
        let get: Get? = symbol("CoreDockGetAutoHideEnabled")
        // Already shown by us, when going from the launcher to its settings.
        guard get?().boolValue == true || UserDefaults.standard.bool(forKey: pending) else { return nil }
        // Saved first, so a crash still gets undone at the next launch.
        UserDefaults.standard.set(true, forKey: pending)
        setAutoHide(false)
        let dock = UserDefaults(suiteName: "com.apple.dock")
        guard dock?.string(forKey: "orientation") ?? "bottom" == "bottom" else { return 0 }
        let tile = dock?.double(forKey: "tilesize") ?? 0
        return (tile > 0 ? tile : 64) + 20
    }

    static func restore() {
        guard UserDefaults.standard.bool(forKey: pending) else { return }
        setAutoHide(true)
        UserDefaults.standard.removeObject(forKey: pending)
    }
}
