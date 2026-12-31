import AppKit
import Carbon
import Combine
import SwiftUI

final class LauncherPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// The launcher drawn as a window.
enum LauncherWindow {
    static let radius: CGFloat = 32
    static func frame(on screen: NSScreen) -> CGRect {
        let room = screen.visibleFrame
        let size = CGSize(width: min(960, room.width - 60), height: min(740, room.height - 40))
        return CGRect(x: room.midX - size.width / 2, y: room.midY - size.height / 2,
                      width: size.width, height: size.height).integral
    }
    /// Rounds the blur: the middle stretches, the corners do not.
    static let mask: NSImage = {
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }()
}

/// The gesture that opens the launcher can take the focus away from it right after: a pinch that
/// also presses the trackpad ends as a click for the Finder, and a swipe between desktops ends by
/// activating the app found there. Neither means that the user wants to leave.
private struct Opening {
    private let time = Date()

    /// Times only: counting the clicks fails, as utilities that remap the trackpad add their own.
    var explainsLosingFocus: Bool {
        func since(_ event: CGEventType) -> Double {
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: event)
        }
        let age = Date().timeIntervalSince(time)
        // The Finder cannot be clicked: the launcher covers it.
        let finder = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder"
        let pressedAfter = since(.leftMouseDown) < age - 0.3   // a click of its own, not the pinch's
        if age < 1.2 { return finder || !pressedAfter }
        return finder && !pressedAfter && since(.leftMouseUp) < 0.5   // a pinch held down for long
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = LauncherModel()
    private var intro: Intro?
    private var panel: LauncherPanel!
    private let blur = NSVisualEffectView()
    private var screen: NSScreen?
    private var placed: (mode: DisplayMode, dock: Bool)?   // what place() last used
    private var menuBarCover: NSPanel?   // see coverMenuBar
    private static let behindSettings = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 2)
    private var statusItem: NSStatusItem?
    private var hotKeyRef: EventHotKeyRef?
    private var visible = false
    private var opening: Opening?
    private var closing = 0   // counts hide(), so a stale one does nothing
    private let settings = Settings.shared
    private let corner = HotCornerWatcher()
    private var settingsWindow: SettingsWindow?
    private var idleTimer: Timer?
    private var changes: AnyCancellable?
    private var openedBefore = false
    private var restarting = false
    private var shownIcon: AppIcon?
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
        model.onTrashed = { [weak self] in
            if !NSApp.isActive { self?.takeFocusBack() }
        }
        model.onRestart = { [weak self] in self?.restart() }
        model.onReplayIntro = { [weak self] in self?.replayIntro() }
        model.onPreviewClick = { [weak self] in self?.settingsWindow?.close() }
        Updates.shared.makeRoom = { [weak self] in self?.hide() }
        Updates.shared.finished = { [weak self] in
            guard let self, !self.visible, NSApp.isActive, self.settingsWindow?.isVisible == true else { return }
            self.openSettings()
        }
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
        ) { [weak self] _ in
            // A password request takes the focus: the launcher waits behind it.
            guard let self, !self.model.trashing else { return }
            if self.intro != nil, !self.visible { return }   // the intro is about to open the launcher
            if self.opening?.explainsLosingFocus == true, !self.model.previewing { self.takeFocusBack() } else { self.hide() }
        }
        Updates.shared.busy = { [weak self] in
            self?.visible == true || self?.settingsWindow?.isVisible == true || self?.intro != nil
        }
        Updates.shared.start()
        // Opening the app shows the launcher, otherwise nothing visible happens.
        if !Updates.relaunchedQuietly() { DispatchQueue.main.async { self.show() } }
    }

    private func playIntro() {
        intro = Intro(on: chosenScreen(), openLauncher: { [weak self] in
            guard let self else { return }
            self.openedBefore = true   // the icons have already flown in
            self.present(preview: false)
        }, targets: { [weak self] in
            guard let self else { return [] }
            return self.model.places().map { slot, center, side in
                IntroTarget(app: slot.app.flatMap(self.model.app), center: center, side: side)
            }
        }, finished: { [weak self] in
            self?.intro = nil
            if self?.visible == true, self?.model.previewing == false { self?.panel.makeKeyAndOrderFront(nil) }
        })
        intro?.play()
    }

    /// From the settings: they close with the launcher behind them, then it starts from the desktop.
    private func replayIntro() {
        settingsWindow?.close()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self, !self.visible, self.intro == nil, NSApp.modalWindow == nil else { return }
            self.playIntro()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // On a restart hide() already did, and by now the Dock may be the new copy's.
        if !restarting { DockReveal.restore() }
    }

    // Double-clicking the icon again while already running.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return false
    }

    // Only asked for when the Dock tile is on.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        model.refresh()
        return DockMenu.make(settings.dockMenu, slots: model.slots, recent: model.recent, app: model.app,
                             target: self, action: #selector(openFromDock))
    }

    @objc private func openFromDock(_ item: NSMenuItem) {
        guard let id = item.representedObject as? String, let app = model.app(id) else { return }
        model.launch(app)
    }

    private func buildPanel() {
        panel = LauncherPanel(contentRect: .zero, styleMask: [.borderless],
                              backing: .buffered, defer: false)
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        // Panels vanish at once when another app comes forward, even for a moment: hide() decides.
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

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
    private func coverMenuBar(on screen: NSScreen, level: NSWindow.Level) {
        let cover = menuBarCover ?? NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                            backing: .buffered, defer: false)
        menuBarCover = cover
        cover.level = level
        cover.isOpaque = false
        cover.backgroundColor = .clear
        cover.hasShadow = false
        cover.ignoresMouseEvents = true
        cover.hidesOnDeactivate = false
        cover.collectionBehavior = panel.collectionBehavior
        let height = max(screen.frame.maxY - screen.visibleFrame.maxY, NSStatusBar.system.thickness,
                         screen.safeAreaInsets.top)
        cover.contentView = NSHostingView(rootView: MenuBarCover(model: model, size: screen.frame.size, height: height))
        cover.setFrame(CGRect(x: screen.frame.minX, y: screen.frame.maxY - height,
                              width: screen.frame.width, height: height), display: true)
        cover.alphaValue = panel.alphaValue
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
        if shownIcon != settings.appIcon {
            shownIcon = settings.appIcon
            settings.appIcon.apply()
        }
        PinchWatcher.shared.setEnabled(settings.pinch)
        if visible, let placed, placed != (settings.displayMode, settings.showDock) {
            place()
            panel.alphaValue = 1
            menuBarCover?.alphaValue = 1
            revealDock(after: 0)
        }
    }

    /// Shows an auto-hidden Dock, only once the launcher covers the desktop: the Finder moves the
    /// desktop icons to make room for it, and that must not be seen.
    private func revealDock(after delay: TimeInterval) {
        func wanted() -> Bool { visible && model.spread == 0 && settings.showDock && settings.displayMode == .full }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, wanted() else { return }
            // On a busy Mac the fade can take longer than the delay.
            guard self.panel.alphaValue >= 1 else { return self.revealDock(after: 0.05) }
            DockReveal.show()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let screen = self?.screen, wanted() else { return }
                DockReveal.measure(on: screen)
            }
        }
    }

    /// The launcher stays open behind, so every change shows at once.
    @objc func openSettings() {
        intro?.cancel()
        if settingsWindow == nil {
            let window = SettingsWindow.make(model: model) { [weak self] recording in
                guard let self else { return }
                self.registerHotKey(recording ? nil : self.settings.shortcut)
            }
            settingsWindow = window
            let center = NotificationCenter.default
            center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
                self?.hide()
            }
            center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
                // Between one update window and the next the settings become key for a moment:
                // raising them then would leave the next one behind.
                if !Updates.shared.showing { self?.present(preview: true) }
            }
        }
        if Updates.shared.showing { hide() } else { present(preview: true) }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func restart() {
        hide()
        restarting = true
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            DispatchQueue.main.async {
                // If it failed, better the old one than none.
                if error == nil { NSApp.terminate(nil) } else { self.restarting = false }
            }
        }
    }

    private func installMonitors() {
        NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .keyDown]) { [weak self] e in
            guard let intro = self?.intro else { return e }
            if e.type == .keyDown {
                if e.modifierFlags.contains(.command), e.charactersIgnoringModifiers == "q" { NSApp.terminate(nil) }
                if [kVK_Escape, kVK_Space, kVK_Return, kVK_ANSI_KeypadEnter].contains(Int(e.keyCode)) { intro.skip() }
            }
            return nil
        }
        NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
            guard let self, self.intro == nil, self.visible, !self.model.previewing else { return e }
            if self.model.prompt != nil { return nil }
            if self.model.openFolder != nil ? self.settings.bigFolders : self.settings.browsing == .scroll { return e }
            self.model.scroll(e)
            return nil
        }
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, self.intro == nil, self.visible, !self.model.previewing else { return e }
            if self.model.prompt != nil, !(e.modifierFlags.contains(.command) && e.charactersIgnoringModifiers == "q") {
                switch Int(e.keyCode) {
                case kVK_Escape: self.model.prompt = nil
                case kVK_Return, kVK_ANSI_KeypadEnter: self.model.confirmPrompt()
                default: break
                }
                return nil
            }
            if e.modifierFlags.contains(.command), e.charactersIgnoringModifiers == "z" {
                self.model.undo(); return nil
            }
            if e.modifierFlags.contains(.command), e.charactersIgnoringModifiers == "q" {
                NSApp.terminate(nil); return nil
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

    @objc func toggle() {
        if let intro { intro.skip() } else if visible { hide() } else { show() }
    }

    private func chosenScreen() -> NSScreen {
        let mouse = NSEvent.mouseLocation
        let pointed = NSScreen.screens.first { $0.frame.contains(mouse) }
        return (settings.openOn == .pointer ? pointed : NSScreen.screens.first) ?? NSScreen.main!
    }

    private func show() {
        // An update alert would leave the launcher open but deaf to clicks.
        guard !visible, intro == nil, NSApp.modalWindow == nil else { return }
        if Intro.isDue, settings.displayMode == .full { playIntro() } else { present(preview: false) }
    }

    /// Opens the launcher, or shows it behind the settings.
    private func present(preview: Bool) {
        guard !visible || model.previewing != preview else { return }
        let opening = !visible
        visible = true
        model.previewing = preview
        model.openFolder = nil
        model.selection = []
        model.query = ""
        if opening {
            self.opening = Opening()
            model.refresh()
            model.spread = 0
            model.page = 0
            screen = intro?.screen ?? chosenScreen()
            model.zoom = !preview && (settings.flyIn == .always || (settings.flyIn == .firstOpen && !openedBefore))
            if !preview { openedBefore = true }
            panel.alphaValue = 0
        }
        place()
        if preview {
            panel.orderFront(nil)
        } else {
            panel.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        fade(to: 1, duration: 0.15)
        revealDock(after: 0.2)
        // A short delay lets the zoomed-out state be drawn before it animates.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            if self.visible { self.model.shown = true }
        }
        idleTimer?.invalidate()
        guard !preview else { return }
        idleTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            guard let self, self.settings.closeAfter > 0, !self.model.trashing else { return }
            let idle = CGEventSource.secondsSinceLastEventType(
                .combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
            if idle > Double(self.settings.closeAfter) { self.hide() }
        }
    }

    /// Frame, level and background, for the whole screen or the window.
    private func place() {
        guard let screen else { return }
        let windowed = settings.displayMode == .window, preview = model.previewing
        placed = (settings.displayMode, settings.showDock)
        let overDock = settings.showDock && !windowed
        // Above everything, or just below the Dock when that should stay visible.
        // Behind the settings it leaves room above for them and their pop-up menus.
        let top = preview ? Self.behindSettings : .popUpMenu
        panel.level = overDock ? NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1) : top
        settingsWindow?.level = preview ? NSWindow.Level(rawValue: top.rawValue + 1) : .normal
        if !overDock { DockReveal.restore() }
        model.dockInset = !overDock ? 0 : DockReveal.height() ?? screen.visibleFrame.minY - screen.frame.minY
        model.windowed = windowed
        model.wallpaper = windowed ? nil : Wallpaper.blurred(for: screen)
        blur.material = windowed ? .popover : .fullScreenUI
        blur.maskImage = windowed ? LauncherWindow.mask : nil
        panel.hasShadow = windowed
        panel.setFrame(windowed ? LauncherWindow.frame(on: screen) : screen.frame, display: true)
        panel.invalidateShadow()
        if overDock { coverMenuBar(on: screen, level: top) } else { menuBarCover?.orderOut(nil) }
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
        guard visible, intro == nil else { return }
        DockReveal.restore()   // the desktop is about to show through
        model.spread = spread
        panel.alphaValue = 1 - 0.7 * spread
        menuBarCover?.alphaValue = panel.alphaValue
    }

    private func endSpread(close: Bool) {
        guard visible, intro == nil else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) { model.spread = close ? 1 : 0 }
        if close { return hide() }   // fades out from where the fingers left it
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.2
            panel.animator().alphaValue = 1
            menuBarCover?.animator().alphaValue = 1
        }
        revealDock(after: 0.25)
    }

    private func takeFocusBack() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.visible, !self.model.previewing else { return }
            NSApp.activate(ignoringOtherApps: true)
            self.panel.makeKeyAndOrderFront(nil)
        }
    }

    private func hide() {
        guard visible else { return }
        intro?.cancel()
        visible = false
        model.prompt = nil
        settingsWindow?.level = .normal
        idleTimer?.invalidate()
        model.zoom = false
        model.shown = false
        // The desktop icons go back to their places before the launcher uncovers them.
        let wait = DockReveal.active ? 0.2 : 0
        DockReveal.restore()
        closing += 1
        let turn = closing
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self, !self.visible, turn == self.closing else { return }
            self.fade(to: 0, duration: 0.3)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + wait + 0.32) { [weak self] in
            guard let self, !self.visible, turn == self.closing else { return }
            self.panel.orderOut(nil)
            self.menuBarCover?.orderOut(nil)
            self.model.previewing = false
        }
    }
}
