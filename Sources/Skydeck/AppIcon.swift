import AppKit

/// The icon of the app. The alternatives quote other apps by the same author, see Icons/, and the
/// Launchpad of the past, whose icons are Apple's and not covered by our license.
enum AppIcon: String, CaseIterable, Identifiable {
    case standard = "Skydeck", pathfinder = "Pathfinder", meda = "Meda", pantry = "Pantry",
         lexiGlass = "Lexi Glass",
         launchpadPreview = "Launchpad Preview", launchpadLion = "Launchpad Lion",
         launchpadYosemite = "Launchpad Yosemite", launchpadBigSur = "Launchpad Big Sur"
    var id: String { rawValue }

    static let own: [AppIcon] = [.standard, .pathfinder, .meda, .pantry, .lexiGlass]
    static let classic = [launchpadPreview, launchpadLion, launchpadYosemite, launchpadBigSur]

    /// Shown in the settings. The raw values stay as they are: they name the files and the saved choice.
    var name: String {
        switch self {
        case .lexiGlass: "Lexi"
        case .launchpadPreview: "Retro Mac 1"
        case .launchpadLion: "Retro Mac 2"
        case .launchpadYosemite: "Retro Mac 3"
        case .launchpadBigSur: "Retro Mac 4"
        default: rawValue
        }
    }

    /// The systems that had this icon.
    var system: String? {
        switch self {
        case .launchpadPreview: "OS X 10.7 beta"
        case .launchpadLion: "OS X 10.7–10.9"
        case .launchpadYosemite: "10.10–10.15"
        case .launchpadBigSur: "macOS 11–15"
        default: nil
        }
    }

    var image: NSImage {
        if self != .standard, let url = Bundle.main.url(forResource: "icon-\(rawValue)", withExtension: "png"),
           let image = NSImage(contentsOf: url) { return image }
        // Not from NSWorkspace, which gives the chosen icon once it is on the file.
        return Bundle.main.image(forResource: "Skydeck") ?? NSApp.applicationIconImage
    }

    /// In the Dock, in the Finder and wherever else the app shows up.
    func apply() { MainActor.assumeIsolated { IconKeeper.shared.use(self == .standard ? nil : rawValue) } }
}
