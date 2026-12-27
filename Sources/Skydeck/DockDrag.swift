import AppKit

/// Hands an icon over to the system drag and drop when it reaches the Dock:
/// only a real drag session can drop an app there.
final class DockDrag: NSObject, NSDraggingSource {
    static let shared = DockDrag()
    private var onEnd: () -> Void = {}

    /// `inset` is the height of a Dock the launcher revealed itself, which
    /// `visibleFrame` does not account for.
    static func pointerIsOnDock(inset: CGFloat) -> Bool {
        let p = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(p, $0.frame, false) }) else { return false }
        let all = screen.frame, free = screen.visibleFrame
        return p.y < max(free.minY, all.minY + inset) || p.x < free.minX || p.x > free.maxX
    }

    func begin(_ urls: [URL], onEnd: @escaping () -> Void) -> Bool {
        guard !urls.isEmpty, let event = NSApp.currentEvent, event.type == .leftMouseDragged,
              let view = event.window?.contentView else { return false }
        self.onEnd = onEnd
        let at = view.convert(event.locationInWindow, from: nil)
        let items = urls.map { url in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            item.setDraggingFrame(NSRect(x: at.x - 48, y: at.y - 48, width: 96, height: 96),
                                  contents: NSWorkspace.shared.icon(forFile: url.path))
            return item
        }
        view.beginDraggingSession(with: items, event: event, source: self)
        return true
    }

    // Never .move or .delete: dropping on the Trash must not remove the app.
    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        [.copy, .link, .generic]
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        onEnd()
    }
}
