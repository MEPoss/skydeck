import AppKit

/// Keeps an auto-hidden Dock on screen while the launcher is open.
/// Showing it shrinks the desktop for every app, and the Finder moves the icons on it. So it may
/// only change while the launcher covers the desktop: see AppDelegate.revealDock and hide.
/// Uses the private CoreDock functions: there is no public way to do it.
enum DockReveal {
    private typealias Get = @convention(c) () -> DarwinBoolean
    private typealias Set = @convention(c) (DarwinBoolean) -> Void
    private static let pending = "restoreDockAutoHide", measured = "dockHeight"

    private static func symbol<T>(_ name: String) -> T? {
        let path = "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices"
        guard let handle = dlopen(path, RTLD_LAZY), let pointer = dlsym(handle, name) else { return nil }
        return unsafeBitCast(pointer, to: T.self)
    }

    private static func setAutoHide(_ on: Bool) {
        let set: Set? = symbol("CoreDockSetAutoHideEnabled")
        set?(DarwinBoolean(on))
    }

    private static var autoHides: Bool {
        let get: Get? = symbol("CoreDockGetAutoHideEnabled")
        return get?().boolValue == true
    }

    /// Whether the Dock is on screen because of us.
    static var active: Bool { UserDefaults.standard.bool(forKey: pending) }

    /// The room an auto-hidden Dock takes at the bottom once shown, nil if it is always visible.
    static func height() -> CGFloat? {
        guard autoHides || active else { return nil }
        let dock = UserDefaults(suiteName: "com.apple.dock")
        guard dock?.string(forKey: "orientation") ?? "bottom" == "bottom" else { return 0 }
        // As it was last time: the Dock shrinks its icons when they do not fit.
        let last = UserDefaults.standard.double(forKey: measured)
        if last > 0 { return last }
        let tile = dock?.double(forKey: "tilesize") ?? 0
        return (tile > 0 ? tile : 64) + 26
    }

    private static var wanted = false
    private static var retry: Timer?

    static func show() { wanted = true; sync() }

    /// Also undoes a run that ended with the Dock still shown.
    static func restore() { wanted = false; sync() }

    /// Over an app in full screen macOS ignores the change, so it is tried again until the Dock has
    /// taken it: otherwise the user's own setting could stay changed for good.
    private static func sync() {
        if wanted, !active, autoHides {
            // Saved first, so a crash still gets undone at the next launch.
            UserDefaults.standard.set(true, forKey: pending)
            setAutoHide(false)
            if autoHides { UserDefaults.standard.removeObject(forKey: pending) }
        } else if !wanted, active {
            setAutoHide(true)
            if autoHides { UserDefaults.standard.removeObject(forKey: pending) }
        }
        let settled = wanted ? active || !autoHides : !active
        if settled {
            retry?.invalidate()
            retry = nil
        } else if retry == nil {
            retry = .scheduledTimer(withTimeInterval: 1, repeats: true) { _ in sync() }
        }
    }

    /// Call it once the Dock is on screen.
    static func measure(on screen: NSScreen) {
        let height = screen.visibleFrame.minY - screen.frame.minY
        if active, height > 0 { UserDefaults.standard.set(Double(height), forKey: measured) }
    }
}
