import AppKit
import SwiftUI

/// Hands an icon over to the system drag and drop when it reaches the Dock:
/// only a real drag session can drop an app there.
final class DockDrag: NSObject, NSDraggingSource {
    static let shared = DockDrag()
    private var overlay: NSPanel?
    private var starting = false   // the system has not drawn its own icon yet

    /// The launcher sits below the Dock, so an icon on its way there would pass under it.
    /// This draws a copy of it above the Dock, in the same place.
    func lift(_ icon: some View, visible: Bool) {
        guard let launcher = NSApp.windows.first(where: { $0 is LauncherPanel }) else { return }
        let panel = overlay ?? NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                       backing: .buffered, defer: false)
        if overlay == nil {
            overlay = panel
            panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.ignoresMouseEvents = true
            panel.hidesOnDeactivate = false
            panel.collectionBehavior = launcher.collectionBehavior
        }
        // Laid out like the launcher, so the same coordinates fall on the same point.
        let root = AnyView(GeometryReader { _ in ZStack { Color.clear; icon } })
        if let host = panel.contentView as? NSHostingView<AnyView> { host.rootView = root }
        else { panel.contentView = NSHostingView(rootView: root) }
        if panel.frame != launcher.frame { panel.setFrame(launcher.frame, display: true) }
        panel.alphaValue = visible ? 1 : 0
        if !panel.isVisible { panel.orderFront(nil) }
    }

    /// While the system takes over, the copy waits for the system's icon.
    func lower() {
        guard !starting, let panel = overlay else { return }
        panel.orderOut(nil)
        panel.contentView = NSView()
    }

    private var onEnd: (_ trashed: Bool) -> Void = { _ in }

    /// `inset` is the height of an auto-hidden Dock, which `visibleFrame` does not account for.
    static func pointerIsOnDock(inset: CGFloat) -> Bool {
        let p = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(p, $0.frame, false) }) else { return false }
        let all = screen.frame, free = screen.visibleFrame
        return p.y < max(free.minY, all.minY + inset) || p.x < free.minX || p.x > free.maxX
    }

    /// `offset` goes from the pointer to the centre of the icon, y down.
    func begin(_ urls: [URL], size: CGFloat, offset: CGSize, onEnd: @escaping (_ trashed: Bool) -> Void) -> Bool {
        guard !urls.isEmpty, let event = NSApp.currentEvent, event.type == .leftMouseDragged,
              let view = event.window?.contentView else { return false }
        self.onEnd = onEnd
        let at = view.convert(event.locationInWindow, from: nil)
        let items = urls.map { url in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            item.setDraggingFrame(NSRect(x: at.x + offset.width - size / 2,
                                         y: at.y - offset.height - size / 2, width: size, height: size),
                                  contents: NSWorkspace.shared.icon(forFile: url.path))
            return item
        }
        starting = true
        view.beginDraggingSession(with: items, event: event, source: self)
        return true
    }

    // .delete lets the Trash accept the drop, and leaves the removal to us: the user confirms first.
    // Never .move: the app would leave its place without asking.
    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        [.copy, .link, .generic, .delete]
    }

    func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint) {
        guard starting else { return }
        starting = false
        lower()
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        starting = false
        lower()
        onEnd(operation == .delete)
    }
}
