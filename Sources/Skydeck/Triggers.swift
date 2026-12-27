import AppKit

/// Opens the launcher when the pointer reaches the chosen screen corner.
final class HotCornerWatcher {
    private var monitors: [Any] = []
    private var inside = false
    var action: () -> Void = {}

    func start() {
        let check: () -> Void = { [weak self] in self?.check() }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: { _ in check() }) {
            monitors.append(m)
        }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved, handler: { check(); return $0 }) {
            monitors.append(m)
        }
    }

    private func check() {
        let corner = Settings.shared.hotCorner
        guard corner != .off else { return }
        let p = NSEvent.mouseLocation
        let hit = NSScreen.screens.contains { s in
            let f = s.frame
            let left = p.x <= f.minX + 2, right = p.x >= f.maxX - 3
            let bottom = p.y <= f.minY + 2, top = p.y >= f.maxY - 3
            switch corner {
            case .topLeft: return top && left
            case .topRight: return top && right
            case .bottomLeft: return bottom && left
            case .bottomRight: return bottom && right
            case .off: return false
            }
        }
        if hit && !inside { action() }
        inside = hit
    }
}

/// Thumb + three fingers pinch, read from Apple's private MultitouchSupport framework.
/// Private API: a macOS update can break it.
final class PinchWatcher {
    static let shared = PinchWatcher()
    var action: () -> Void = {}
    var spreadAction: () -> Void = {}   // the opposite gesture

    private typealias Callback = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32
    private typealias CreateList = @convention(c) () -> Unmanaged<CFArray>?
    private typealias Register = @convention(c) (UnsafeMutableRawPointer, Callback) -> Void
    private typealias Start = @convention(c) (UnsafeMutableRawPointer, Int32) -> Void
    private typealias Stop = @convention(c) (UnsafeMutableRawPointer) -> Void

    private var devices: [UnsafeMutableRawPointer] = []
    private var list: CFArray?
    private var running = false
    fileprivate var startSpread: Float = 0
    fileprivate var fired = false

    func setEnabled(_ on: Bool) {
        guard on != running,
              let lib = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW)
        else { return }
        func sym<T>(_ name: String, _ type: T.Type) -> T? {
            dlsym(lib, name).map { unsafeBitCast($0, to: T.self) }
        }
        if on {
            guard let create = sym("MTDeviceCreateList", CreateList.self),
                  let register = sym("MTRegisterContactFrameCallback", Register.self),
                  let start = sym("MTDeviceStart", Start.self),
                  let array = create()?.takeRetainedValue() else { return }
            list = array
            devices = (0..<CFArrayGetCount(array)).compactMap {
                CFArrayGetValueAtIndex(array, $0).map { UnsafeMutableRawPointer(mutating: $0) }
            }
            for device in devices {
                register(device, pinchFrame)
                start(device, 0)
            }
        } else if let stop = sym("MTDeviceStop", Stop.self) {
            devices.forEach(stop)
            devices = []
        }
        running = on
    }

    /// `touches` is an array of 96-byte records; normalized x/y sit at offsets 32 and 36.
    fileprivate func frame(_ touches: UnsafeMutableRawPointer?, _ count: Int) {
        guard let touches, count >= 4 else { startSpread = 0; fired = false; return }
        let points = (0..<count).map { i -> (Float, Float) in
            (touches.load(fromByteOffset: i * 96 + 32, as: Float.self),
             touches.load(fromByteOffset: i * 96 + 36, as: Float.self))
        }
        let cx = points.map(\.0).reduce(0, +) / Float(count)
        let cy = points.map(\.1).reduce(0, +) / Float(count)
        let spread = points.map { hypot($0.0 - cx, $0.1 - cy) }.reduce(0, +) / Float(count)
        if startSpread == 0 { startSpread = spread }
        // One gesture per touch: fingers closing opens, fingers opening closes.
        guard !fired else { return }
        if spread < startSpread * 0.7 {
            fired = true
            DispatchQueue.main.async { self.action() }
        } else if spread > startSpread * 1.3 {
            fired = true
            DispatchQueue.main.async { self.spreadAction() }
        }
    }
}

private func pinchFrame(_ device: UnsafeMutableRawPointer?, _ touches: UnsafeMutableRawPointer?,
                        _ count: Int32, _ time: Double, _ frame: Int32) -> Int32 {
    PinchWatcher.shared.frame(touches, Int(count))
    return 0
}
