import AVFoundation
import MetalKit
import SwiftUI

/// The first opening: a full screen animation with its sound, which ends by turning into the launcher.
/// The launcher opens underneath as soon as the picture covers the desktop.
final class Intro: NSObject, MTKViewDelegate {
    private static let seenKey = "introSeen"
    /// Once for everyone, whether Skydeck is new or was updated from a version without it.
    static var isDue: Bool { always || !UserDefaults.standard.bool(forKey: seenKey) }
    /// Only in the test copy: plays every time.
    static let always = Bundle.main.object(forInfoDictionaryKey: "SkydeckAlwaysPlaysIntro") as? Bool == true

    let screen: NSScreen
    private let openLauncher: () -> Void
    private let targets: () -> [IntroTarget]
    private let finished: () -> Void

    private let panel: LauncherPanel
    private let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    private var scene: IntroScene?
    private var sound: AVAudioPlayer?
    private var start: CFTimeInterval?
    private var opened = false, aimed = false, leaving = false

    init(on screen: NSScreen, openLauncher: @escaping () -> Void, targets: @escaping () -> [IntroTarget],
         finished: @escaping () -> Void) {
        self.screen = screen
        self.openLauncher = openLauncher
        self.targets = targets
        self.finished = finished
        panel = LauncherPanel(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        super.init()
        // Above the launcher and its strip over the menu bar.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }

    func play() {
        let wallpaper = Wallpaper.blurred(for: screen)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        // The shaders take a moment to compile.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let scene = IntroScene(wallpaper: wallpaper)
            let sound = Bundle.main.url(forResource: "intro", withExtension: "m4a").flatMap { try? AVAudioPlayer(contentsOf: $0) }
            sound?.prepareToPlay()
            DispatchQueue.main.async { self?.begin(scene, sound) }
        }
    }

    private func begin(_ scene: IntroScene?, _ sound: AVAudioPlayer?) {
        guard !leaving else { return }
        UserDefaults.standard.set(true, forKey: Self.seenKey)
        guard let scene else {   // no Metal: straight to the launcher
            leaving = true
            openLauncher()
            return finished()
        }
        self.scene = scene
        self.sound = sound
        let view = IntroView(frame: CGRect(origin: .zero, size: screen.frame.size), device: scene.device)
        view.skip = { [weak self] in self?.skip() }
        view.colorPixelFormat = .bgra8Unorm
        view.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        view.clearColor = MTLClearColorMake(0, 0, 0, 0)
        view.layer?.isOpaque = false
        view.preferredFramesPerSecond = max(60, screen.maximumFramesPerSecond)
        view.delegate = self
        panel.contentView = view
        panel.setFrame(screen.frame, display: true)
        if still { panel.alphaValue = 0 }
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        NSCursor.setHiddenUntilMouseMoves(true)
        if still { fade(to: 1, duration: 0.6) }
    }

    /// Click, Esc, Space, Return, or the launcher's own shortcut.
    func skip() {
        guard !leaving, scene != nil else { return }
        open()
        // The launcher takes 0.15 s to appear.
        leave(after: 0.2, duration: 0.35)
        sound?.setVolume(0, fadeDuration: 0.6)
    }

    /// The user went to another app.
    func cancel() {
        guard !leaving else { return }
        sound?.setVolume(0, fadeDuration: 0.3)
        leave(after: 0, duration: 0.3)
    }

    private func open() {
        guard !opened else { return }
        opened = true
        openLauncher()
    }

    private func fade(to alpha: CGFloat, duration: TimeInterval) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            panel.animator().alphaValue = alpha
        }
    }

    private func leave(after delay: TimeInterval, duration: TimeInterval) {
        leaving = true
        panel.ignoresMouseEvents = true
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self.fade(to: 0, duration: duration) }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay + duration + 0.05) {
            self.panel.orderOut(nil)
            self.panel.contentView = nil
            self.scene = nil
            self.finished()
            // The last chord rings on after the picture is gone.
            if let sound = self.sound, sound.isPlaying {
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { sound.stop() }
            }
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let scene, let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable else { return }
        // Picture and sound start together, on the first frame that can be seen.
        if start == nil {
            start = CACurrentMediaTime()
            if still { sound?.currentTime = IntroTime.icon - 0.4 }   // from the chord of the icon
            sound?.play()
        }
        let time = CACurrentMediaTime() - start!
        if still {   // the icon, still, then the launcher
            if time > 0.7 { open() }
            _ = scene.draw(at: IntroTime.icon + 0.98, size: view.bounds.size, scale: scale(of: view), pass: pass, present: drawable)
            if time > 2, !leaving { leave(after: 0, duration: 0.7) }
            return
        }
        if time > IntroTime.night + 0.1 { open() }
        // By now the launcher has settled, the Dock included.
        if time > IntroTime.burst - 0.9, !aimed, !leaving {
            aimed = true
            scene.targets = targets()
        }
        _ = scene.draw(at: time, size: view.bounds.size, scale: scale(of: view), pass: pass, present: drawable)
        if time > IntroTime.landed, !leaving { leave(after: 0, duration: IntroTime.end - IntroTime.landed) }
    }

    private func scale(of view: MTKView) -> CGFloat { view.drawableSize.width / max(1, view.bounds.width) }
}

private final class IntroView: MTKView {
    var skip: () -> Void = {}
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { skip() }
}

extension IntroTarget {
    /// The picture as the grid draws it, live icons included.
    init(app: AppItem?, center: CGPoint, side: CGFloat) {
        var picture: CGImage?
        if let app {
            if Settings.shared.liveIcons, ["com.apple.iCal", "com.apple.clock"].contains(Bundle(url: app.url)?.bundleIdentifier) {
                picture = MainActor.assumeIsolated {
                    let renderer = ImageRenderer(content: IconView(app: app, size: 128))
                    renderer.scale = 2
                    return renderer.cgImage
                }
            } else {
                var rect = CGRect(x: 0, y: 0, width: 256, height: 256)
                picture = IconCache.icon(for: app).cgImage(forProposedRect: &rect, context: nil, hints: nil)
            }
        }
        self.init(center: center, side: side, picture: picture)
    }
}
