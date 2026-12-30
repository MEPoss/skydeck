import MetalKit

/// The moments of the intro, in seconds. Sounds/intro.swift follows the same ones.
enum IntroTime {
    static let night = 1.4      // the desktop is gone: from here on anything can change behind
    static let firstTile = 1.5, tileGap = 0.27
    static let icon = 4.0
    static let burst = 5.6
    static let landed = 6.95    // every icon is in its place
    static let end = 7.4
}

/// Where an icon of the grid ends up. Without a picture (a folder) it stays a glass tile.
struct IntroTarget {
    let center: CGPoint, side: CGFloat
    let picture: CGImage?
}

/// Draws the intro at any given moment: a star, eight tiles around it, the Skydeck icon, the grid.
final class IntroScene {
    let device: MTLDevice
    var targets: [IntroTarget] = [] { didSet { load(targets) } }

    private let queue: MTLCommandQueue
    private let back, tile, star: MTLRenderPipelineState
    private let wall: MTLTexture
    private let hasWall: Bool
    private var icons: MTLTexture?

    private struct Uniforms {
        var screen = SIMD4<Float>()   // width, height, pixels per point, time
        var light = SIMD4<Float>()    // night, launcher's background, has wallpaper, specks
        var star = SIMD4<Float>()     // x, y, radius, angle
        var glow = SIMD4<Float>()     // glow, ring radius, ring strength, star opacity
        var plate = SIMD4<Float>()    // half side, opacity, sheen position, sheen strength
    }
    private struct Tile {
        var place = SIMD4<Float>()    // x, y, half side, corner radius
        var look = SIMD4<Float>()     // solid, lit, opacity, picture instead of glass
        var icon = SIMD4<Float>()     // side of the picture, its layer, 0, 0
    }

    init?(wallpaper: CGImage?) {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = try? device.makeLibrary(source: Self.source, options: nil) else { return nil }
        func pipeline(_ vertex: String, _ fragment: String) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: vertex)
            d.fragmentFunction = library.makeFunction(name: fragment)
            let c = d.colorAttachments[0]!
            c.pixelFormat = .bgra8Unorm
            c.isBlendingEnabled = true   // colours are premultiplied
            c.sourceRGBBlendFactor = .one
            c.sourceAlphaBlendFactor = .one
            c.destinationRGBBlendFactor = .oneMinusSourceAlpha
            c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try? device.makeRenderPipelineState(descriptor: d)
        }
        guard let back = pipeline("fullVertex", "backFragment"), let tile = pipeline("tileVertex", "tileFragment"),
              let star = pipeline("starVertex", "starFragment") else { return nil }
        // It is all blur, a small copy is enough.
        let size = wallpaper.map { (512, max(1, 512 * $0.height / $0.width)) } ?? (1, 1)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: size.0, height: size.1, mipmapped: false)
        guard let wall = device.makeTexture(descriptor: d) else { return nil }
        if let wallpaper { Self.draw(wallpaper, in: wall, layer: 0) }
        self.device = device; self.queue = queue
        self.back = back; self.tile = tile; self.star = star
        self.wall = wall; hasWall = wallpaper != nil
    }

    private static func draw(_ image: CGImage, in texture: MTLTexture, layer: Int) {
        let w = texture.width, h = texture.height
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                          | CGBitmapInfo.byteOrder32Little.rawValue) else { return }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        texture.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, slice: layer,
                        withBytes: context.data!, bytesPerRow: w * 4, bytesPerImage: 0)
    }

    private func load(_ targets: [IntroTarget]) {
        guard !targets.isEmpty else { return icons = nil }
        let d = MTLTextureDescriptor()
        d.textureType = .type2DArray
        d.pixelFormat = .bgra8Unorm
        d.width = 256; d.height = 256
        d.arrayLength = targets.count
        d.mipmapLevelCount = 9
        guard let texture = device.makeTexture(descriptor: d) else { return }
        for (i, target) in targets.enumerated() {
            if let picture = target.picture { Self.draw(picture, in: texture, layer: i) }
        }
        if let commands = queue.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: texture)
            blit.endEncoding()
            commands.commit()
        }
        icons = texture
    }

    // MARK: Movement

    private static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = min(max((x - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// 0 to 1 with a small bounce, `time` being about when it first arrives.
    private static func spring(_ t: Double, time: Double, damping: Double = 0.72) -> Double {
        guard t > 0 else { return 0 }
        let w = 2.6 / time, wd = w * (1 - damping * damping).squareRoot()
        return 1 - exp(-damping * w * t) * (cos(wd * t) + damping * w / wd * sin(wd * t))
    }

    /// Fast out, long glide, no bounce.
    private static func glide(_ x: Double) -> Double { x <= 0 ? 0 : x >= 1 ? 1 : 1 - pow(1 - x, 4) }

    /// The tiles around the star, clockwise from the top left, in steps of the icon's own grid.
    private static let ring: [(x: Double, y: Double)] = [(-1, -1), (0, -1), (1, -1), (1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0)]

    private func frame(at t: Double, size: CGSize, scale: CGFloat) -> (Uniforms, [Tile]) {
        typealias T = IntroTime
        let smooth = Self.smooth, w = Double(size.width), h = Double(size.height)
        let cx = w / 2, cy = h / 2
        let since = t - T.burst
        // Proportions of the icon, from Skydeck.icon.
        let forming = Self.spring(t - T.icon + 0.12, time: 0.42)
        let breath = 1 - 0.09 * smooth(T.burst - 0.55, T.burst - 0.02, t)   // drawn in before opening
        let side = min(w, h) * 0.36 * breath
        let half = side * 0.1016
        let spread = 1 + 0.34 * (1 - forming)   // looser, until they become the icon
        let step = side * 0.2383 * spread

        var u = Uniforms()
        u.screen = SIMD4(Float(w), Float(h), Float(scale), Float(t))
        u.light = SIMD4(Float(smooth(0, T.night, t)), Float(smooth(T.burst - 0.05, T.burst + 0.95, t)), hasWall ? 1 : 0,
                        Float(smooth(0.5, 2, t) * (1 - smooth(T.burst, T.burst + 0.5, t))))

        // The star: lit, then a beat for every tile it sends out, then the flash that opens the grid.
        var beat = 0.0
        for i in 0..<8 {
            let s = t - T.firstTile - T.tileGap * Double(i)
            if s > -0.08 { beat += s < 0 ? 1 + s / 0.08 : exp(-s / 0.16) }
        }
        let born = Self.spring(t - 0.45, time: 0.7, damping: 0.6)
        let leaving = smooth(0, 0.42, since)
        let turn = -2.4 * (1 - Self.glide((t - 0.45) / 3.4)) + 1.6 * pow(max(0, t - T.burst + 0.55), 2)
        // A tile among the others until they become the icon, then it grows over them.
        let starSize = half * (1.36 + 0.44 * forming) * born * (1 + 0.10 * beat) * (1 + 0.9 * smooth(0, 0.2, since)) * (1 - leaving)
        let calm = 1 - 0.62 * smooth(T.icon - 0.1, T.icon + 0.7, t)
        let flash = since < 0 ? pow(smooth(T.burst - 0.5, T.burst, t), 2) * 0.9 : 1.9 * exp(-since / 0.2)
        u.star = SIMD4(Float(cx), Float(cy), Float(starSize), Float(turn))
        u.glow = SIMD4(Float((smooth(0.4, 1.3, t) * (0.72 + 0.30 * beat) * calm + flash) * (1 - smooth(0.4, 1.0, since))),
                       Float(max(0, since) * max(w, h) * 0.85), Float(since > 0 ? exp(-since / 0.32) : 0),
                       Float(1 - smooth(0.15, 0.42, since)))
        // The dark plate of the icon.
        let plateScale = (0.72 + 0.28 * forming) * (1 + 0.8 * Self.glide(since / 0.5))
        u.plate = SIMD4(Float(side / 2 * plateScale), Float(smooth(T.icon - 0.1, T.icon + 0.25, t) * (1 - smooth(0, 0.28, since))),
                        Float(-1.5 + 3 * smooth(T.icon + 0.35, T.icon + 1.35, t)), 1)

        var tiles: [Tile] = []
        let solid = 0.12 + 0.76 * smooth(T.icon - 0.15, T.icon + 0.45, t)
        if since < 0 {
            for (i, spot) in Self.ring.enumerated() {
                let s = t - T.firstTile - T.tileGap * Double(i)
                guard s > 0 else { continue }
                let out = Self.spring(s, time: 0.36, damping: 0.66), grown = Self.spring(s, time: 0.42, damping: 0.7)
                let float = (1 - forming) * smooth(0.3, 1.2, s) * half * 0.07   // barely adrift
                var tile = Tile()
                tile.place = SIMD4(Float(cx + spot.x * step * out + float * sin(t * 1.7 + Double(i) * 2.2)),
                                   Float(cy + spot.y * step * out + float * cos(t * 1.4 + Double(i) * 1.3)),
                                   Float(half * max(0.05, grown)), Float(1 - 0.423 * smooth(0.12, 0.6, s)))
                tile.look = SIMD4(Float(solid), Float(exp(-s / 0.45) + 0.8 * exp(-abs(t - T.icon - 0.08) / 0.16)), Float(smooth(0, 0.1, s)), 0)
                tiles.append(tile)
            }
        } else {
            tiles = flight(since, center: (cx, cy), half: half, step: (step, step))
        }
        return (u, tiles)
    }

    /// Every icon of the grid leaves from the tile on its side of the star.
    private func flight(_ since: Double, center c: (x: Double, y: Double), half: Double, step: (x: Double, y: Double)) -> [Tile] {
        var tiles: [Tile] = []
        var used = Set<Int>()
        let reach = targets.map { hypot($0.center.x - c.x, $0.center.y - c.y) }.max() ?? 1
        // Farthest first, so the nearer ones are drawn on top.
        for (layer, target) in targets.enumerated().sorted(by: {
            hypot($0.element.center.x - c.x, $0.element.center.y - c.y) > hypot($1.element.center.x - c.x, $1.element.center.y - c.y)
        }) {
            let dx = target.center.x - c.x, dy = target.center.y - c.y
            let from = Self.ring.indices.max { a, b in
                func along(_ i: Int) -> Double { (Self.ring[i].x * dx + Self.ring[i].y * dy) / hypot(Self.ring[i].x, Self.ring[i].y) }
                return along(a) < along(b)
            }!
            let far = hypot(dx, dy) / max(1, reach)
            let s = since - 0.20 * far - 0.012 * Double(layer % 3)
            let p = Self.glide(s / (IntroTime.landed - IntroTime.burst - 0.24))
            let sx = Self.ring[from].x * step.x, sy = Self.ring[from].y * step.y
            // Not a straight line: they open like a fan.
            let bend = 0.55 * p * (1 - p) * (1 - 0.4 * far)
            let x = sx + (dx - sx) * p, y = sy + (dy - sy) * p
            let end = target.side * 0.4025, first = used.insert(from).inserted
            var tile = Tile()
            tile.place = SIMD4(Float(c.x + x * cos(bend) - y * sin(bend)), Float(c.y + x * sin(bend) + y * cos(bend)),
                               Float(half + (end - half) * p), Float(0.577 - 0.127 * p))
            let landing = Self.smooth(0.42, 0.93, p)
            tile.look = SIMD4(Float(0.88 - 0.55 * Self.smooth(0, 0.4, p)), Float(1.1 * exp(-max(0, s) / 0.25)),
                              Float(first ? 1 : Self.smooth(0.06, 0.32, p)), Float(target.picture == nil ? 0 : landing))
            tile.icon = SIMD4(Float(target.side * (half + (end - half) * p) / end), Float(layer), 0, 0)
            tiles.append(tile)
        }
        for (i, spot) in Self.ring.enumerated() where !used.contains(i) {   // no icon on that side
            let p = Self.glide(since / 0.8)
            var tile = Tile()
            tile.place = SIMD4(Float(c.x + spot.x * step.x * (1 + 3 * p)), Float(c.y + spot.y * step.y * (1 + 3 * p)), Float(half), 0.577)
            tile.look = SIMD4(0.6, 0, Float(1 - Self.smooth(0.1, 0.6, p)), 0)
            tiles.append(tile)
        }
        return tiles
    }

    // MARK: Drawing

    func draw(at time: Double, size: CGSize, scale: CGFloat, pass: MTLRenderPassDescriptor, present: MTLDrawable? = nil) -> MTLCommandBuffer? {
        guard let commands = queue.makeCommandBuffer(), let e = commands.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        var (u, tiles) = frame(at: time, size: size, scale: scale)
        let length = MemoryLayout<Uniforms>.stride
        e.setVertexBytes(&u, length: length, index: 0)
        e.setFragmentBytes(&u, length: length, index: 0)
        e.setFragmentTexture(wall, index: 0)
        e.setRenderPipelineState(back)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        if !tiles.isEmpty, let buffer = device.makeBuffer(bytes: &tiles, length: MemoryLayout<Tile>.stride * tiles.count) {
            e.setRenderPipelineState(tile)
            e.setVertexBuffer(buffer, offset: 0, index: 1)
            e.setFragmentBuffer(buffer, offset: 0, index: 1)
            e.setFragmentTexture(icons ?? blank, index: 1)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: tiles.count)
        }
        e.setRenderPipelineState(star)
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        e.endEncoding()
        if let present { commands.present(present) }
        commands.commit()
        return commands
    }

    private lazy var blank: MTLTexture? = {
        let d = MTLTextureDescriptor()
        d.textureType = .type2DArray
        d.pixelFormat = .bgra8Unorm
        return device.makeTexture(descriptor: d)
    }()

    // Compiled when the intro starts: SwiftPM's command line build does not compile .metal files.
    private static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms { float4 screen, light, star, glow, plate; };
    struct Tile { float4 place, look, icon; };
    constexpr sampler smp(filter::linear, mip_filter::linear, address::clamp_to_edge);

    static float hash(float2 p) {
        float3 q = fract(float3(p.xyx) * 0.1031);
        q += dot(q, q.yzx + 33.33);
        return fract((q.x + q.y) * q.z);
    }
    static float box(float2 p, float h, float r) {
        float2 q = abs(p) - h + r;
        return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
    }
    static float2 spin(float2 v, float a) { float c = cos(a), s = sin(a); return float2(c * v.x - s * v.y, s * v.x + c * v.y); }
    // The star of the icon: four round points, leaning a little to the left.
    static float starShape(float2 p, float r, float angle) {
        const float an = 0.785398, tip = 0.93, soft = 0.07;
        const float2 a = float2(0.707107), e = float2(cos(1.14), sin(1.14));
        p = spin(p, 0.26 - angle);
        float b = fmod(atan2(p.x, p.y) + 6.283185, 2.0 * an) - an;
        p = length(p) * float2(cos(b), abs(sin(b))) - r * tip * a;
        p += e * clamp(-dot(p, e), 0.0, r * tip * a.y / e.y);
        return length(p) * sign(p.x) - r * soft;
    }

    constant float3 lilac = float3(0.79, 0.71, 0.97);

    // Everything behind the tiles. Glass asks for it again, at bent coordinates.
    static float3 behind(float2 p, constant Uniforms& u, texture2d<float> wall, thread float3& glow) {
        float2 size = u.screen.xy, c = u.star.xy, from = p - c;
        float d = length(from), px = 1.0 / u.screen.z;
        // The ring of light that opens the grid pushes the picture outwards as it passes.
        float band = (d - u.glow.y) / (size.y * 0.075);
        float ring = u.glow.z * exp(-band * band);
        float2 q = p - from / max(d, 1.0) * ring * size.y * 0.05;

        float3 w = u.light.z > 0.5 ? wall.sample(smp, q / size).rgb : float3(0.16, 0.15, 0.22);
        float fall = smoothstep(0.0, 0.75, d / size.x);
        float3 night = mix(float3(0.066, 0.056, 0.128), float3(0.014, 0.011, 0.034), fall) + w * 0.07;
        float3 col = mix(night, w * 0.55, u.light.y);

        // Specks in the dark.
        float2 cell = p / 74.0, id = floor(cell);
        float2 at = (float2(hash(id), hash(id + 41.0)) * 0.8 + 0.1 - fract(cell)) * 74.0;
        float k = hash(id + 7.0);
        float speck = smoothstep(1.3, 0.2, length(at) / (0.5 + 0.7 * k)) * step(0.45, k);
        col += speck * u.light.w * (0.16 + 0.22 * sin(u.screen.w * (1.0 + k * 2.0) + k * 40.0)) * float3(0.85, 0.82, 1.0);

        // The plate of the icon.
        if (u.plate.y > 0.001) {
            float h = u.plate.x, s = box(from, h, h * 0.45);
            col *= 1.0 - 0.5 * u.plate.y * exp(-max(s, 0.0) / (h * 0.16)) * step(0.0, s);
            float in = clamp(0.5 - s / px, 0.0, 1.0) * u.plate.y;
            if (in > 0.0) {
                float2 v = from / h;
                float3 plate = mix(float3(0.320, 0.281, 0.487), float3(0.041, 0.033, 0.157), saturate(v.y * 0.5 + 0.5));
                float2 g = v * 6.5, gi = floor(g);   // a few small stars, only around the tiles
                float2 off = float2(hash(gi + 3.0), hash(gi + 19.0)) * 0.4 - 0.2;
                float2 mid = abs(gi + 0.5 + off) / 6.5;
                float far = max(mid.x, mid.y);
                float little = starShape(fract(g) - 0.5 - off, 0.07 + 0.07 * hash(gi + 31.0), 0.0) * h / 6.5;
                plate += clamp(0.5 - little / px, 0.0, 1.0) * step(0.55, hash(gi + 61.0)) * step(0.77, far) * step(far, 0.92)
                       * (0.18 + 0.32 * hash(gi + 83.0));
                float edge = exp(s / (h * 0.022));
                plate += edge * (0.16 + 0.30 * saturate(-v.y)) * lilac;
                float sweep = dot(v, normalize(float2(0.8, 0.6))) - u.plate.z;
                plate += exp(-sweep * sweep / 0.05) * 0.16 * u.plate.w * lilac;
                col = mix(col, plate, in);
            }
        }
        float r = d / size.y, g = u.glow.x;
        float2 f = abs(spin(from, 0.26 - u.star.w)) / size.y;
        float rays = exp(-f.x * 420.0 - f.y * 13.0) + exp(-f.y * 420.0 - f.x * 13.0);
        glow = g * (0.62 * exp(-r * 21.0) + 0.13 * exp(-r * 5.0)) * lilac + g * 0.34 * rays * float3(0.95, 0.92, 1.0)
             + ring * 0.16 * lilac;
        return col;
    }

    struct Full { float4 position [[position]]; };
    vertex Full fullVertex(uint i [[vertex_id]]) {
        return { float4(i == 1 ? 3.0 : -1.0, i == 2 ? 3.0 : -1.0, 0, 1) };
    }
    fragment float4 backFragment(Full in [[stage_in]], constant Uniforms& u [[buffer(0)]], texture2d<float> wall [[texture(0)]]) {
        float3 glow;
        float3 col = behind(in.position.xy / u.screen.z, u, wall, glow);
        // A little noise, or the dark gradients would show steps.
        float grain = (hash(in.position.xy + fract(u.screen.w) * 91.0) - 0.5) / 160.0;
        float a = u.light.x;
        col = col * a + glow + grain * a;
        return float4(col, saturate(max(a, max(glow.r, max(glow.g, glow.b)))));
    }

    struct TileOut { float4 position [[position]]; float2 local, point; uint id [[flat]]; };
    vertex TileOut tileVertex(uint i [[vertex_id]], uint n [[instance_id]], constant Uniforms& u [[buffer(0)]],
                              constant Tile* tiles [[buffer(1)]]) {
        float2 corner = float2(i & 1, i >> 1) * 2.0 - 1.0;
        TileOut o;
        o.local = corner * tiles[n].place.z * 1.7;   // room for the shadow
        o.point = tiles[n].place.xy + o.local;
        o.position = float4(o.point / u.screen.xy * float2(2, -2) + float2(-1, 1), 0, 1);
        o.id = n;
        return o;
    }
    fragment float4 tileFragment(TileOut in [[stage_in]], constant Uniforms& u [[buffer(0)]], constant Tile* tiles [[buffer(1)]],
                                 texture2d<float> wall [[texture(0)]], texture2d_array<float> icons [[texture(1)]]) {
        constant Tile& t = tiles[in.id];
        float h = t.place.z, r = h * t.place.w, px = 1.0 / u.screen.z;
        float2 p = in.local;
        // Read here: inside an if the graphics chip can only guess the size, and draws thin lines.
        float2 uv = p / max(t.icon.x, 1.0) + 0.5;
        float4 picture = icons.sample(smp, uv, uint(t.icon.y));
        float d = box(p, h, r);
        float solid = t.look.x, lit = t.look.y, glass = t.look.z * (1.0 - t.look.w);
        float4 out = float4(0);

        float in_ = clamp(0.5 - d / px, 0.0, 1.0);
        if (glass > 0.001) {
            // Shadow, and the light a tile throws around when its note plays.
            float around = exp(-max(d, 0.0) / (h * 0.20)) * (1.0 - in_) * smoothstep(1.68, 1.2, max(abs(p.x), abs(p.y)) / h);
            float3 halo = lilac * around * lit * 0.34;
            out = float4(halo, around * 0.20 * (1.0 - lit * 0.6));
            if (in_ > 0.0) {
                float e = 0.6;
                float2 n = float2(box(p + float2(e, 0), h, r) - box(p - float2(e, 0), h, r),
                                  box(p + float2(0, e), h, r) - box(p - float2(0, e), h, r));
                n /= max(length(n), 1e-4);
                float x = saturate(-d / (h * 0.42)), rim = 1.0 - x;
                // A thick slab with a round edge: the rim looks far inwards, each colour a little differently.
                float bend = h * (0.95 * rim * rim * rim + 0.10 * rim);
                float3 g, glowR, glowG, glowB;
                float3 cr = behind(in.point - n * bend * 0.86, u, wall, glowR);
                float3 cg = behind(in.point - n * bend, u, wall, glowG);
                float3 cb = behind(in.point - n * bend * 1.16, u, wall, glowB);
                g = float3(cr.r + glowR.r, cg.g + glowG.g, cb.b + glowB.b);
                g = g * 1.12 + 0.035;

                // One gradient runs down all the tiles, as in the icon.
                float down = saturate((in.point.y - u.star.y) / max(u.plate.x, 1.0) / 1.36 + 0.5);
                float3 paint = mix(mix(float3(0.815, 0.762, 0.935), float3(0.608, 0.559, 0.762), saturate(down * 2.0)),
                                   float3(0.330, 0.288, 0.500), saturate(down * 2.0 - 1.0));
                g = mix(g, paint, solid * 0.92);
                // Lit from above, and by the star, which is what the inner edges face.
                float2 toStar = u.star.xy - in.point;
                float facing = saturate(dot(n, toStar / max(length(toStar), 1.0)));
                float near = exp(-length(toStar) / (u.screen.y * 0.16)) * u.glow.x;
                float line = exp(d / (h * 0.030 + px)), soft = pow(rim, 3.0);
                float top = saturate(-n.y * 0.85 - n.x * 0.35);
                g += (line * (0.10 + 0.50 * top + 0.16 * saturate(n.y)) + soft * 0.10 * top) * float3(0.93, 0.91, 1.0) * mix(1.0, 0.65, solid);
                g += (line * 0.9 + soft * 0.35) * facing * near * float3(0.95, 0.9, 1.0) * (1.0 - solid * 0.75);
                g += lit * (0.20 + 0.45 * soft) * lilac;
                out = mix(out, float4(saturate(g), 1.0), in_);
            }
            out *= glass;
        }
        if (t.look.w > 0.001) {
            if (all(uv > 0.0) && all(uv < 1.0)) {
                float4 icon = picture * t.look.w * t.look.z;
                icon.rgb += lit * 0.2 * icon.a;
                out = icon + out * (1.0 - icon.a);
            }
        }
        return out;
    }

    vertex TileOut starVertex(uint i [[vertex_id]], constant Uniforms& u [[buffer(0)]]) {
        TileOut o;
        o.local = (float2(i & 1, i >> 1) * 2.0 - 1.0) * (u.star.z * 1.3 + 2.0);
        o.point = u.star.xy + o.local;
        o.position = float4(o.point / u.screen.xy * float2(2, -2) + float2(-1, 1), 0, 1);
        o.id = 0;
        return o;
    }
    fragment float4 starFragment(TileOut in [[stage_in]], constant Uniforms& u [[buffer(0)]]) {
        float r = u.star.z;
        if (r < 0.2) { return float4(0); }
        float d = starShape(in.local, r, u.star.w), px = 1.0 / u.screen.z;
        float a = clamp(0.5 - d / px, 0.0, 1.0) * u.glow.w, shine = saturate(u.glow.x * 1.5 - 0.35);
        // White while it shines, the soft lilac of the icon when it calms down.
        float3 calm = mix(float3(0.99, 0.99, 1.0), float3(0.74, 0.70, 0.84), saturate(in.local.y / r * 0.5 + 0.5));
        float3 col = mix(calm, float3(1.0, 0.985, 1.0), shine);
        col += exp(d / (r * 0.05)) * 0.12;
        // Its shadow on the tiles, once it is above them.
        float under = starShape(in.local - float2(0, r * 0.07), r, u.star.w);
        float shade = 0.34 * exp(-max(under, 0.0) / (r * 0.10)) * (1.0 - shine) * u.glow.w * u.plate.y
                    * smoothstep(1.3, 1.05, max(abs(in.local.x), abs(in.local.y)) / r);
        return float4(saturate(col) * a, a + shade * (1.0 - a));
    }
    """
}
