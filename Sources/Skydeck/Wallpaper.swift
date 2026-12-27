import AppKit
import CoreImage.CIFilterBuiltins

/// The launcher background: the desktop picture of that screen, heavily blurred.
/// Unlike a system material it shows only the wallpaper, not the windows behind.
enum Wallpaper {
    private static var cache: (key: String, image: NSImage)?

    static func blurred(for screen: NSScreen) -> NSImage? {
        guard let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return nil }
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
}
