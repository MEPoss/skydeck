import AppKit

struct AppItem: Identifiable, Hashable {
    let id: String      // path
    let name: String
    let url: URL
}

enum AppScanner {
    static let roots: [URL] = [
        URL(fileURLWithPath: "/Applications"),
        URL(fileURLWithPath: "/System/Applications"),
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
    ]

    static func scan() -> [AppItem] {
        let fm = FileManager.default
        var seen = Set<String>()
        var result: [AppItem] = []
        for root in roots {
            guard let en = fm.enumerator(
                at: root,
                includingPropertiesForKeys: [.isApplicationKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }
            for case let url as URL in en {
                if en.level > 2 { en.skipDescendants(); continue }
                guard url.pathExtension == "app" else { continue }
                let path = url.path
                guard seen.insert(path).inserted else { continue }
                let name = fm.displayName(atPath: path).replacingOccurrences(of: ".app", with: "")
                result.append(AppItem(id: path, name: name, url: url))
            }
        }
        // Safari is a hidden link into a system volume, so the loop above skips it.
        let safari = "/Applications/Safari.app"
        if fm.fileExists(atPath: safari), seen.insert(safari).inserted {
            result.append(AppItem(id: safari, name: "Safari", url: URL(fileURLWithPath: safari)))
        }
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

enum IconCache {
    private static let cache = NSCache<NSString, NSImage>()
    static func icon(for item: AppItem) -> NSImage {
        if let hit = cache.object(forKey: item.id as NSString) { return hit }
        // Safari is a link: asked for the link itself, macOS adds the alias arrow.
        let img = NSWorkspace.shared.icon(forFile: item.url.resolvingSymlinksInPath().path)
        img.size = NSSize(width: 128, height: 128)
        cache.setObject(img, forKey: item.id as NSString)
        return img
    }
}
