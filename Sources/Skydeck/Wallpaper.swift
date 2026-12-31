import AppKit
import CoreImage.CIFilterBuiltins

/// The launcher background: the desktop picture of that screen, heavily blurred.
/// Unlike a system material it shows only the wallpaper, not the windows behind.
enum Wallpaper {
    private static var cache: (key: String, image: NSImage)?

    static func blurred(for screen: NSScreen) -> NSImage? {
        guard let url = animated(on: screen) ?? NSWorkspace.shared.desktopImageURL(for: screen) else { return nil }
        let size = screen.frame.size
        let key = "\(url.path) \(size)"
        if cache?.key == key { return cache?.image }
        guard let source = CIImage(contentsOf: url) else { return nil }

        let scale = max(size.width / source.extent.width, size.height / source.extent.height)
        let scaled = source.transformed(by: .init(scaleX: scale, y: scale))
        let frame = CGRect(x: scaled.extent.midX - size.width / 2,
                           y: scaled.extent.midY - size.height / 2,
                           width: size.width, height: size.height)
        let blur = CIFilter.gaussianBlur()
        blur.inputImage = scaled.clampedToExtent()
        blur.radius = 36
        let color = CIFilter.colorControls()
        color.inputImage = blur.outputImage
        color.saturation = 1.3
        guard let output = color.outputImage,
              let cg = CIContext().createCGImage(output, from: frame) else { return nil }
        let image = NSImage(cgImage: cg, size: size)
        cache = (key, image)
        return image
    }

    /// For the animated wallpapers of macOS the system can answer with another picture. Which one is
    /// chosen, and a small image of it (enough, under the blur), are in the wallpaper's own files.
    /// They are not documented: if they change, nil, and the system's answer is used.
    private static func animated(on screen: NSScreen) -> URL? {
        let folder = URL.applicationSupportDirectory.appending(path: "com.apple.wallpaper")
        guard let data = try? Data(contentsOf: folder.appending(path: "Store/Index.plist")),
              let index = plist(data),
              let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        else { return nil }
        let uuid = CGDisplayCreateUUIDFromDisplayID(id).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String }
        let display = uuid.flatMap { (index["Displays"] as? [String: Any])?[$0] }
        guard let asset = asset(in: display ?? index["AllSpacesAndDisplays"] ?? index["SystemDefault"]) else { return nil }
        let picture = folder.appending(path: "aerials/thumbnails/\(asset).png")
        return FileManager.default.fileExists(atPath: picture.path) ? picture : nil
    }

    /// "Linked" when the screen saver is the same as the wallpaper.
    private static func asset(in entry: Any?) -> String? {
        let entry = entry as? [String: Any]
        let content = ((entry?["Desktop"] ?? entry?["Linked"]) as? [String: Any])?["Content"] as? [String: Any]
        guard let choice = (content?["Choices"] as? [[String: Any]])?.first,
              choice["Provider"] as? String == "com.apple.wallpaper.choice.aerials",
              let data = choice["Configuration"] as? Data else { return nil }
        return plist(data)?["assetID"] as? String
    }

    private static func plist(_ data: Data) -> [String: Any]? {
        try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    }
}
