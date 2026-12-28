import AppKit

/// The icon of the Dock tile. The alternatives quote other apps by the same author: see Icons/.
enum AppIcon: String, CaseIterable, Identifiable {
    case standard = "Skydeck", pathfinder = "Pathfinder", meda = "Meda", pantry = "Pantry",
         lexiGlass = "Lexi Glass"
    var id: String { rawValue }

    var image: NSImage {
        if self != .standard, let url = Bundle.main.url(forResource: "icon-\(rawValue)", withExtension: "png"),
           let image = NSImage(contentsOf: url) { return image }
        return NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
    }

    /// Lasts while the app runs: changing the file on disk would break its signature.
    func apply() { NSApp.applicationIconImage = self == .standard ? nil : image }
}
