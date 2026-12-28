import AppKit
import Carbon
import Combine
import SwiftUI

final class LauncherPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = LauncherModel()
    private var panel: LauncherPanel!
    private var menuBarCover: NSPanel?   // see coverMenuBar
    private var statusItem: NSStatusItem?
    private var hotKeyRef: EventHotKeyRef?
    private var visible = false
    private let settings = Settings.shared
    private let corner = HotCornerWatcher()
    private var settingsWindow: SettingsWindow?
    private var idleTimer: Timer?
    private var changes: AnyCancellable?
    private var openedBefore = false
    private var terminateSignal: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // In case the last run ended while the Dock was forced on screen.
        DockReveal.restore()
        // pkill sends SIGTERM, which would skip applicationWillTerminate.
        signal(SIGTERM, SIG_IGN)
        terminateSignal = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        terminateSignal?.setEventHandler { NSApp.terminate(nil) }
        terminateSignal?.resume()
        model.onClose = { [weak self] in self?.hide() }
        buildPanel()
        installHotKeyHandler()
        installMonitors()
        model.onSettings = { [weak self] in self?.openSettings() }
        corner.action = { [weak self] in self?.show() }
        corner.start()
        PinchWatcher.shared.action = { [weak self] in self?.show() }
        PinchWatcher.shared.spreading = { [weak self] in self?.follow(spread: $0) }
        PinchWatcher.shared.spreadEnded = { [weak self] in self?.endSpread(close: $0) }
        apply()
        // objectWillChange fires before the value changes, so apply on the next turn.
        changes = settings.objectWillChange.receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.apply() }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.hide() }
        Updates.shared.busy = { [weak self] in
            self?.visible == true || self?.settingsWindow?.isVisible == true
        }
        Updates.shared.start()
        // Opening the app shows the launcher, otherwise nothing visible happens.
        if !Updates.relaunchedQuietly() { DispatchQueue.main.async { self.show() } }
    }

    func applicationWillTerminate(_ notification: Notification) {
        DockReveal.restore()
    }

    // Double-clicking the icon again while already running.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return false
    }

    private func buildPanel() {
        panel = LauncherPanel(contentRect: .zero, styleMask: [.borderless],
                              backing: .buffered, defer: false)
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let blur = NSVisualEffectView()
        blur.material = .fullScreenUI
        blur.blendingMode = .behindWindow
        blur.state = .active
        let host = NSHostingView(rootView: LauncherView(model: model))
        host.translatesAutoresizingMaskIntoConstraints = false
        blur.addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: blur.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: blur.trailingAnchor),
            host.topAnchor.constraint(equalTo: blur.topAnchor),
            host.bottomAnchor.constraint(equalTo: blur.bottomAnchor),
        ])
        panel.contentView = blur
    }

    /// With the Dock visible the launcher sits below it, so below the menu bar too, and macOS
    /// cannot hide the menu bar while keeping the Dock. The same background is drawn over it.
    private func coverMenuBar(on screen: NSScreen) {
        guard settings.showDock else { return }
        let cover = menuBarCover ?? NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                            backing: .buffered, defer: false)
        menuBarCover = cover
        cover.level = .popUpMenu
        cover.isOpaque = false
        cover.backgroundColor = .clear
        cover.hasShadow = false
        cover.ignoresMouseEvents = true
        cover.collectionBehavior = panel.collectionBehavior
        let height = max(screen.frame.maxY - screen.visibleFrame.maxY, NSStatusBar.system.thickness,
                         screen.safeAreaInsets.top)
        cover.contentView = NSHostingView(rootView: MenuBarCover(model: model, size: screen.frame.size, height: height))
        cover.setFrame(CGRect(x: screen.frame.minX, y: screen.frame.maxY - height,
                              width: screen.frame.width, height: height), display: true)
        cover.alphaValue = 0
        cover.orderFront(nil)
    }

    private func buildStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.isVisible = true   // macOS remembers an earlier "hidden"
        item.button?.image = NSImage(systemSymbolName: "square.grid.3x3.fill",
                                           accessibilityDescription: "Skydeck")
        let menu = NSMenu()
        let show = NSMenuItem(title: "Show Skydeck", action: #selector(toggle), keyEquivalent: "")
        show.target = self
        menu.addItem(show)
        let prefs = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        prefs.target = self
        menu.addItem(prefs)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    private func installHotKeyHandler() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            let d = Unmanaged<AppDelegate>.fromOpaque(userData!).takeUnretainedValue()
            DispatchQueue.main.async { d.toggle() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
    }

    private func registerHotKey(_ shortcut: Shortcut?) {
        if let ref = hotKeyRef { UnregisterEventHotKey(ref); hotKeyRef = nil }
        guard let shortcut else { return }
        RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers,
                            EventHotKeyID(signature: OSType(0x53444B31), id: 1),
                            GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    private func apply() {
        registerHotKey(settings.shortcut)
        if !settings.hideMenuBarIcon {
            if statusItem == nil { buildStatusItem() }
        } else if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
        let policy: NSApplication.ActivationPolicy = settings.dockTile ? .regular : .accessory
        if NSApp.activationPolicy() != policy {
            NSApp.setActivationPolicy(policy)
            // Changing policy can drop focus; bring the settings window back.
            if settingsWindow?.isVisible == true { NSApp.activate(ignoringOtherApps: true) }
        }
        PinchWatcher.shared.setEnabled(settings.pinch)
    }

    @objc func openSettings() {
        hide()
        if settingsWindow == nil {
            settingsWindow = SettingsWindow.make(model: model) { [weak self] recording in
                guard let self else { return }
                self.registerHotKey(recording ? nil : self.settings.shortcut)
            }
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func installMonitors() {
        NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
            guard let self, self.visible else { return e }
            if Settings.shared.bigFolders && self.model.openFolder != nil { return e }
            self.model.scroll(e)
            return nil
        }
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, self.visible else { return e }
            if e.modifierFlags.contains(.command), e.charactersIgnoringModifiers == "z" {
                self.model.undo(); return nil
            }
            // There is no Edit menu in this app, so Cmd+A has to be sent by hand
            // to the search field or the folder name.
            if e.modifierFlags.contains(.command), e.charactersIgnoringModifiers == "a" {
                NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
                return nil
            }
            if self.model.openFolder != nil {
                // Inside a folder only Esc is ours; the rest goes to the name field.
                if Int(e.keyCode) == kVK_Escape { self.model.openFolder = nil; return nil }
                return e
            }
            if e.modifierFlags.contains(.command), e.charactersIgnoringModifiers == "," {
                self.openSettings(); return nil
            }
            switch Int(e.keyCode) {
            case kVK_Escape:
                if !self.model.selection.isEmpty { self.model.selection = [] }
                else if self.model.query.isEmpty { self.hide() } else { self.model.query = "" }
                return nil
            case kVK_LeftArrow:  self.model.go(-1); return nil
            case kVK_RightArrow: self.model.go(1); return nil
            case kVK_Return, kVK_ANSI_KeypadEnter: self.model.launchFirst(); return nil
            default: return e
            }
        }
    }

    @objc func toggle() { visible ? hide() : show() }

    private func show() {
        guard !visible else { return }
        visible = true
        model.refresh()
        model.spread = 0
        model.query = ""
        model.page = 0
        model.openFolder = nil
        let mouse = NSEvent.mouseLocation
        let pointed = NSScreen.screens.first { $0.frame.contains(mouse) }
        let screen = (settings.openOn == .pointer ? pointed : NSScreen.screens.first) ?? NSScreen.main!
        // Below the Dock's window level when the Dock should stay visible.
        panel.level = settings.showDock
            ? NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1) : .popUpMenu
        let revealed = settings.showDock ? DockReveal.show() : nil
        model.dockInset = revealed
            ?? (settings.showDock ? screen.visibleFrame.minY - screen.frame.minY : 0)
        model.zoom = settings.flyIn == .always || (settings.flyIn == .firstOpen && !openedBefore)
        openedBefore = true
        model.wallpaper = Wallpaper.blurred(for: screen)
        panel.setFrame(screen.frame, display: true)
        panel.alphaValue = 0
        coverMenuBar(on: screen)
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        fade(to: 1, duration: 0.15)
        // A short delay lets the zoomed-out state be drawn before it animates.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            if self.visible { self.model.shown = true }
        }
        idleTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            guard let self, self.settings.closeAfter > 0 else { return }
            let idle = CGEventSource.secondsSinceLastEventType(
                .combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
            if idle > Double(self.settings.closeAfter) { self.hide() }
        }
    }

    private func fade(to alpha: CGFloat, duration: TimeInterval) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            panel.animator().alphaValue = alpha
            menuBarCover?.animator().alphaValue = alpha
        }
    }

    /// The launcher comes apart under the fingers.
    private func follow(spread: CGFloat) {
        guard visible else { return }
        model.spread = spread
        panel.alphaValue = 1 - 0.7 * spread
        menuBarCover?.alphaValue = panel.alphaValue
    }

    private func endSpread(close: Bool) {
        guard visible else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) { model.spread = close ? 1 : 0 }
        if close { return hide() }   // fades out from where the fingers left it
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.2
            panel.animator().alphaValue = 1
            menuBarCover?.animator().alphaValue = 1
        }
    }

    private func hide() {
        guard visible else { return }
        visible = false
        idleTimer?.invalidate()
        model.zoom = false
        model.shown = false
        DockReveal.restore()
        fade(to: 0, duration: 0.3)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) { [weak self] in
            guard let self, !self.visible else { return }
            self.panel.orderOut(nil)
            self.menuBarCover?.orderOut(nil)
        }
    }
}
