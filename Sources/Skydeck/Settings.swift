import AppKit
import Carbon
import ServiceManagement

enum HotCorner: String, CaseIterable, Identifiable {
    case off = "Off", topLeft = "Top left", topRight = "Top right",
         bottomLeft = "Bottom left", bottomRight = "Bottom right"
    var id: String { rawValue }
}

enum OpenOn: String, CaseIterable, Identifiable {
    case pointer = "Screen with pointer", main = "Main screen"
    var id: String { rawValue }
}

enum FlyIn: String, CaseIterable, Identifiable {
    case always = "Always", firstOpen = "First open only", never = "Never"
    var id: String { rawValue }
}

enum DisplayMode: String, CaseIterable, Identifiable {
    case full = "Full Screen", window = "Window"
    var id: String { rawValue }
}

enum SortBy: String, CaseIterable, Identifiable {
    case custom = "Custom", name = "Name"
    var id: String { rawValue }
}

enum Browsing: String, CaseIterable, Identifiable {
    case paged = "Paged", scroll = "Scroll"
    var id: String { rawValue }
}

struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32   // Carbon flags
    var label: String
    static let standard = Shortcut(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey), label: "⌥Space")
}

final class Settings: ObservableObject {
    static let shared = Settings()
    private let d = UserDefaults.standard

    @Published var hideMenuBarIcon: Bool { didSet { d.set(hideMenuBarIcon, forKey: "hideMenuBarIcon") } }
    @Published var openOn: OpenOn { didSet { d.set(openOn.rawValue, forKey: "openOn") } }
    @Published var closeAfter: Int { didSet { d.set(closeAfter, forKey: "closeAfter") } }  // seconds, 0 = never
    @Published var shortcut: Shortcut? {
        didSet {
            d.set(shortcut.flatMap { try? JSONEncoder().encode($0) } ?? Data(), forKey: "shortcut")
        }
    }
    @Published var hotCorner: HotCorner { didSet { d.set(hotCorner.rawValue, forKey: "hotCorner") } }
    @Published var pinch: Bool { didSet { d.set(pinch, forKey: "pinch") } }
    @Published var dockTile: Bool { didSet { d.set(dockTile, forKey: "dockTile") } }
    @Published var dockMenu: DockMenuContent { didSet { d.set(dockMenu.rawValue, forKey: "dockMenu") } }
    @Published var appIcon: AppIcon { didSet { d.set(appIcon.rawValue, forKey: "appIcon") } }
    @Published var displayMode: DisplayMode { didSet { d.set(displayMode.rawValue, forKey: "displayMode") } }
    @Published var sortBy: SortBy { didSet { d.set(sortBy.rawValue, forKey: "sortBy") } }
    @Published var browsing: Browsing { didSet { d.set(browsing.rawValue, forKey: "browsing") } }
    static let columnRange = 4...10, rowRange = 3...7
    @Published var columns: Int { didSet { d.set(columns, forKey: "columns") } }
    @Published var rows: Int { didSet { d.set(rows, forKey: "rows") } }
    @Published var flyIn: FlyIn { didSet { d.set(flyIn.rawValue, forKey: "flyInMode") } }
    @Published var dimBackground: Bool { didSet { d.set(dimBackground, forKey: "dimBackground") } }
    @Published var showDock: Bool { didSet { d.set(showDock, forKey: "showDock") } }
    @Published var liveIcons: Bool { didSet { d.set(liveIcons, forKey: "liveIcons") } }
    @Published var showNames: Bool { didSet { d.set(showNames, forKey: "showNames") } }
    @Published var bigFolders: Bool { didSet { d.set(bigFolders, forKey: "bigFolders") } }
    @Published var loginError: String?

    private init() {
        func flag(_ key: String, _ fallback: Bool) -> Bool {
            UserDefaults.standard.object(forKey: key) as? Bool ?? fallback
        }
        hideMenuBarIcon = flag("hideMenuBarIcon", false)
        openOn = OpenOn(rawValue: d.string(forKey: "openOn") ?? "") ?? .pointer
        closeAfter = d.object(forKey: "closeAfter") as? Int ?? 60
        if let data = d.data(forKey: "shortcut") {
            shortcut = try? JSONDecoder().decode(Shortcut.self, from: data)   // empty = cleared
        } else {
            shortcut = .standard
        }
        hotCorner = HotCorner(rawValue: d.string(forKey: "hotCorner") ?? "") ?? .off
        pinch = flag("pinch", false)
        dockTile = flag("dockTile", false)
        dockMenu = DockMenuContent(rawValue: d.string(forKey: "dockMenu") ?? "") ?? .all
        appIcon = AppIcon(rawValue: d.string(forKey: "appIcon") ?? "") ?? .standard
        displayMode = DisplayMode(rawValue: d.string(forKey: "displayMode") ?? "") ?? .full
        sortBy = SortBy(rawValue: d.string(forKey: "sortBy") ?? "") ?? .custom
        browsing = Browsing(rawValue: d.string(forKey: "browsing") ?? "") ?? .paged
        func count(_ key: String, _ fallback: Int, _ range: ClosedRange<Int>) -> Int {
            min(max(UserDefaults.standard.object(forKey: key) as? Int ?? fallback, range.lowerBound), range.upperBound)
        }
        columns = count("columns", 7, Self.columnRange)
        rows = count("rows", 5, Self.rowRange)
        // Before 0.3.5 this was an on/off switch: keep "off" as Never.
        flyIn = FlyIn(rawValue: d.string(forKey: "flyInMode") ?? "")
            ?? (d.object(forKey: "flyIn") as? Bool == false ? .never : .firstOpen)
        dimBackground = flag("dimBackground", false)
        showDock = flag("showDock", true)
        liveIcons = flag("liveIcons", true)
        showNames = flag("showNames", true)
        bigFolders = flag("bigFolders", false)
    }

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() }
                else { try SMAppService.mainApp.unregister() }
                loginError = nil
            } catch {
                loginError = error.localizedDescription
            }
            objectWillChange.send()
        }
    }
}
