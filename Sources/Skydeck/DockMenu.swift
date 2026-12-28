import AppKit

enum DockMenuContent: String, CaseIterable, Identifiable {
    case all = "All apps", folders = "Folders", recent = "Recent apps", none = "Nothing"
    var id: String { rawValue }
}

/// Right-clicking the Dock tile lists the apps by name, with the launcher's folders as submenus,
/// or only the folders, or the last apps opened.
enum DockMenu {
    static func make(_ content: DockMenuContent, slots: [Slot], recent: [String], app: (String) -> AppItem?, target: AnyObject, action: Selector) -> NSMenu? {
        func item(_ app: AppItem) -> NSMenuItem {
            let item = DockMenuItem(title: app.name, action: action, keyEquivalent: "")
            // Resolved, or Safari gets the alias arrow.
            item.icon = ["icon-path": app.url.resolvingSymlinksInPath().path]
            item.target = target
            item.representedObject = app.id
            return item
        }
        func sorted(_ items: [NSMenuItem]) -> [NSMenuItem] {
            items.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        }
        if content == .none { return nil }
        _ = DockMenuItem.passIcons
        let menu = NSMenu()
        if content == .recent {
            menu.items = recent.compactMap(app).map(item)   // newest first
            return menu
        }
        menu.items = sorted(slots.compactMap { slot in
            guard let folder = slot.folder else {
                return content == .all ? slot.app.flatMap(app).map(item) : nil
            }
            let entry = DockMenuItem(title: folder.name, action: nil, keyEquivalent: "")
            entry.icon = ["system-icon": NSNumber(value: 0x666C6472 as UInt32)]   // 'fldr', the Finder's folder
            let submenu = NSMenu()
            submenu.items = sorted(folder.apps.compactMap(app).map(item))
            entry.submenu = submenu
            return entry
        })
        return menu
    }
}

/// An item of the Dock menu with its icon, by path or by system code: the Dock draws it.
///
/// AppKit turns the menu into a list of dictionaries for the Dock and leaves the images out, although
/// the Dock reads an icon from there. So the icon is added to that dictionary, which takes a private
/// method: should it go away, the menu stays and only the icons are lost.
private final class DockMenuItem: NSMenuItem {
    var icon: [String: Any] = [:]

    static let passIcons: Void = {
        let selector = NSSelectorFromString("_flattenMenuItem:flatList:extraUpdateFlags:")
        guard let method = class_getInstanceMethod(NSApplication.self, selector),
              let types = method_getTypeEncoding(method),
              String(cString: types).hasPrefix("^{__CFDictionary=}40@0:8@16@24Q32") else { return }
        typealias Original = @convention(c) (NSApplication, Selector, NSMenuItem, AnyObject?, UInt) -> Unmanaged<AnyObject>?
        let original = unsafeBitCast(method_getImplementation(method), to: Original.self)
        let replacement: @convention(block) (NSApplication, NSMenuItem, AnyObject?, UInt) -> Unmanaged<AnyObject>? = {
            let result = original($0, selector, $1, $2, $3)
            // Changed in place, so who owns it stays the same.
            if let item = $1 as? DockMenuItem, let entry = result?.takeUnretainedValue() as? NSMutableDictionary {
                entry.addEntries(from: item.icon)
                entry["icon-enabled"] = true
            }
            return result
        }
        method_setImplementation(method, imp_implementationWithBlock(replacement))
    }()
}
