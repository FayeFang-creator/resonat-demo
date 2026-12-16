import RealityKit
import UIKit

/// The balloon dog's finishes. Textures are drawn in code once and cached.
@MainActor
enum BalloonSkin {
    /// Milky frosted latex you can see the flowers through.
    static func frosted() -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: UIColor(red: 0.93, green: 0.96, blue: 1.0, alpha: 1))
        m.roughness = 0.23
        m.clearcoat = 0.55
        m.clearcoatRoughness = 0.15
        m.blending = .transparent(opacity: 0.31)
        m.writesDepth = false
        return m
    }

    /// Glossy latex: saturated colour under a mirror-like clear coat (the long white highlights).
    static func glossy(_ colour: UIColor) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: colour)
        m.roughness = 0.18
        m.specular = 1.0
        m.clearcoat = 1.0
        m.clearcoatRoughness = 0.02
        m.emissiveColor = .init(color: colour)
        m.emissiveIntensity = 0.12   // keeps the orange rich in a dim room
        return m
    }

    /// Fuzzy cream terry that glows from inside; the head gets orange glitter.
    static func fuzzy(glitter: Bool) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        if glitter {
            m.baseColor = .init(tint: .white, texture: tex(glitterColour, .color).map { .init($0) })
            m.emissiveColor = .init(color: UIColor(hex: "#FF8A1E"), texture: tex(glitterGlow, .color).map { .init($0) })
            m.emissiveIntensity = 1.4
        } else {
            m.baseColor = .init(tint: .white, texture: tex(terryColour, .color).map { .init($0) })
            m.emissiveColor = .init(color: UIColor(hex: "#FFD27A"))
            m.emissiveIntensity = 0.35
        }
        m.normal = .init(texture: tex(terryNormal, .normal).map { .init($0) })
        m.roughness = 1.0
        m.sheen = .init(tint: UIColor(hex: "#FFF1C9"))
        return m
    }

    /// Holographic: a soft green / pink / cyan / yellow sheen, very glossy.
    static func holo() -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        let t = tex(holoColour, .color).map { MaterialParameters.Texture($0) }
        // the colour is all in the base texture (an emissive glow on top washed it to pastel);
        // the clear coat adds the wet highlights
        m.baseColor = .init(tint: .white, texture: t)
        m.roughness = 0.15
        m.clearcoat = 1.0
        m.clearcoatRoughness = 0.05
        return m
    }

    static func lobe(radius r: Float, length: Float) -> MeshResource? {
        let h = length / 2
        let half: [SIMD2<Float>] = [[1.035 * r, 0], [r, h], [0.91 * r, h + 0.42 * r],
                                    [0.68 * r, h + 0.72 * r], [0.32 * r, h + 0.92 * r], [0, h + r]]
        let lower = half.dropFirst().reversed().map { SIMD2<Float>($0.x, -$0.y) }
        return lathe(lower + half, ring: 40, steps: 4)
    }

    /// A capsule (spine along y, centred) whose surface is pushed in and out by tiny random
    /// amounts, so it reads as terry / chenille: real bumps on the silhouette, not just shading.
    static func bumpyCapsule(radius r: Float, length: Float, bump: Float = 0.0016, seed: UInt32) -> MeshResource? {
        let ring = 72, rows = 64
        let arc = Float.pi * r + length          // bottom cap, side, top cap
        var rng = Rng(s: seed &+ 1)
        var pos = [SIMD3<Float>](), uv = [SIMD2<Float>]()
        var grid = [Float](repeating: 0, count: (rows + 1) * ring)
        for i in grid.indices { grid[i] = rng.next() }
        func profile(_ v: Float) -> (y: Float, rho: Float, ny: Float) {
            let d = v * arc
            if d < Float.pi * r / 2 {                       // bottom cap
                let phi = -Float.pi / 2 + d / r
                return (-length / 2 + r * sin(phi), r * cos(phi), sin(phi))
            } else if d < Float.pi * r / 2 + length {       // side
                return (-length / 2 + (d - .pi * r / 2), r, 0)
            } else {                                        // top cap
                let phi = (d - .pi * r / 2 - length) / r
                return (length / 2 + r * sin(phi), r * cos(phi), sin(phi))
            }
        }
        for j in 0...rows {
            let v = Float(j) / Float(rows)
            let (y, rho, ny) = profile(v)
            let nr = (1 - ny * ny).squareRoot()
            let pole = j == 0 || j == rows
            for k in 0..<ring {
                let a = Float(k) / Float(ring) * 2 * .pi
                let n = SIMD3<Float>(cos(a) * nr, ny, sin(a) * nr)
                let push = pole ? 0 : (grid[j * ring + k] - 0.5) * 2 * bump
                pos.append(SIMD3(cos(a) * rho, y, sin(a) * rho) + n * push)
                uv.append([Float(k) / Float(ring), v])
            }
        }
        // normals from the bumped grid
        var normals = [SIMD3<Float>](repeating: [0, 1, 0], count: pos.count)
        for j in 0...rows {
            for k in 0..<ring {
                let i = j * ring + k
                let e = pos[j * ring + (k + 1) % ring] - pos[j * ring + (k + ring - 1) % ring]
                let up = pos[min(j + 1, rows) * ring + k] - pos[max(j - 1, 0) * ring + k]
                let n = simd_cross(e, up)
                let len = simd_length(n)
                normals[i] = len > 1e-9 ? -n / len : (j == 0 ? [0, -1, 0] : [0, 1, 0])
            }
        }
        var idx = [UInt32]()
        for j in 0..<rows {
            for k in 0..<ring {
                let a = UInt32(j * ring + k), b = UInt32(j * ring + (k + 1) % ring)
                let c = UInt32((j + 1) * ring + k), d = UInt32((j + 1) * ring + (k + 1) % ring)
                idx += [a, c, b, b, c, d]
            }
        }
        var desc = MeshDescriptor(name: "terry")
        desc.positions = MeshBuffers.Positions(pos)
        desc.normals = MeshBuffers.Normals(normals)
        desc.textureCoordinates = MeshBuffers.TextureCoordinates(uv)
        desc.primitives = .triangles(idx)
        return try? MeshResource.generate(from: [desc])
    }

    // MARK: Textures (256², drawn once)

    private static var cache: [String: TextureResource] = [:]


    static func texture(_ pattern: Pattern, _ semantic: TextureResource.Semantic) -> TextureResource? {
        tex(pattern, semantic)
    }

    /// A surface of revolution around y from (radius, y) points, bottom to top; open ends.
    /// u runs around (so texture stripes run up and down), v runs up.
    static func lathe(_ profile: [SIMD2<Float>], ring: Int = 64, steps: Int = 8) -> MeshResource? {
        // smooth the profile (Catmull-Rom between the given points)
        var pts = [SIMD2<Float>]()
        for i in 0..<(profile.count - 1) {
            let p0 = profile[max(i - 1, 0)], p1 = profile[i], p2 = profile[i + 1], p3 = profile[min(i + 2, profile.count - 1)]
            for s in 0..<steps {
                let t = Float(s) / Float(steps), t2 = t * t, t3 = t2 * t
                pts.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2
                                  + (-p0 + 3 * p1 - 3 * p2 + p3) * t3))
            }
        }
        pts.append(profile.last!)
        let rows = pts.count - 1
        var pos = [SIMD3<Float>](), uv = [SIMD2<Float>]()
        for j in 0...rows {
            for k in 0...ring {
                let a = Float(k) / Float(ring) * 2 * .pi
                pos.append([cos(a) * pts[j].x, pts[j].y, sin(a) * pts[j].x])
                uv.append([Float(k) / Float(ring), Float(j) / Float(rows)])
            }
        }
        let w = ring + 1
        var normals = [SIMD3<Float>]()
        for j in 0...rows {
            for k in 0...ring {
                let e = pos[j * w + min(k + 1, ring)] - pos[j * w + max(k - 1, 0)]
                let up = pos[min(j + 1, rows) * w + k] - pos[max(j - 1, 0) * w + k]
                let n = simd_cross(e, up)
                normals.append(simd_length(n) > 1e-9 ? -simd_normalize(n) : [0, 1, 0])
            }
        }
        // seam column: average the normals so it doesn't show
        for j in 0...rows {
            let n = simd_normalize(normals[j * w] + normals[j * w + ring])
            normals[j * w] = n; normals[j * w + ring] = n
        }
        var idx = [UInt32]()
        for j in 0..<rows {
            for k in 0..<ring {
                let a = UInt32(j * w + k), b = UInt32(j * w + k + 1)
                let c = UInt32((j + 1) * w + k), d = UInt32((j + 1) * w + k + 1)
                idx += [a, c, b, b, c, d]
            }
        }
        var desc = MeshDescriptor(name: "lathe")
        desc.positions = MeshBuffers.Positions(pos)
        desc.normals = MeshBuffers.Normals(normals)
        desc.textureCoordinates = MeshBuffers.TextureCoordinates(uv)
        desc.primitives = .triangles(idx)
        return try? MeshResource.generate(from: [desc])
    }

    /// A tube through a list of elliptical rings, each (centre x, centre y, radius x, radius z),
    /// bottom to top, smoothed between them; open ends. u runs around, v runs up. Used for the
    /// trousers: legs that narrow at the knee and flare at the hem, and the seat above them.
    static func sweep(_ keys: [SIMD4<Float>], ring: Int = 64, steps: Int = 8, centreZ: Float = 0,
                      surface: ((SIMD4<Float>, Float) -> SIMD3<Float>)? = nil) -> MeshResource? {
        var rows = [SIMD4<Float>]()
        for i in 0..<(keys.count - 1) {
            let p0 = keys[max(i - 1, 0)], p1 = keys[i], p2 = keys[i + 1], p3 = keys[min(i + 2, keys.count - 1)]
            for s in 0..<steps {
                let t = Float(s) / Float(steps), t2 = t * t, t3 = t2 * t
                rows.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2
                                   + (-p0 + 3 * p1 - 3 * p2 + p3) * t3))
            }
        }
        rows.append(keys.last!)
        let n = rows.count - 1, w = ring + 1
        var pos = [SIMD3<Float>](), uv = [SIMD2<Float>]()
        for j in 0...n {
            let r = rows[j]
            for k in 0...ring {
                let a = Float(k) / Float(ring) * 2 * .pi
                pos.append(surface?(r, a) ?? [r.x + cos(a) * r.z, r.y, centreZ + sin(a) * r.w])
                uv.append([Float(k) / Float(ring), Float(j) / Float(n)])
            }
        }
        var normals = [SIMD3<Float>]()
        for j in 0...n {
            for k in 0...ring {
                let e = pos[j * w + min(k + 1, ring)] - pos[j * w + max(k - 1, 0)]
                let up = pos[min(j + 1, n) * w + k] - pos[max(j - 1, 0) * w + k]
                let c = simd_cross(e, up)
                normals.append(simd_length(c) > 1e-9 ? -simd_normalize(c) : [0, 1, 0])
            }
        }
        for j in 0...n {
            let m = simd_normalize(normals[j * w] + normals[j * w + ring])
            normals[j * w] = m; normals[j * w + ring] = m
        }
        var idx = [UInt32]()
        for j in 0..<n {
            for k in 0..<ring {
                let a = UInt32(j * w + k), b = UInt32(j * w + k + 1)
                let c = UInt32((j + 1) * w + k), d = UInt32((j + 1) * w + k + 1)
                idx += [a, c, b, b, c, d]
            }
        }
        var desc = MeshDescriptor(name: "sweep")
        desc.positions = MeshBuffers.Positions(pos)
        desc.normals = MeshBuffers.Normals(normals)
        desc.textureCoordinates = MeshBuffers.TextureCoordinates(uv)
        desc.primitives = .triangles(idx)
        return try? MeshResource.generate(from: [desc])
    }

    /// A ring (torus) around the y axis: `major` = ring radius, `minor` = tube radius.
    static func torus(major R: Float, minor r: Float, around: Int = 28, tube: Int = 14) -> MeshResource? {
        var pos = [SIMD3<Float>](), nor = [SIMD3<Float>](), idx = [UInt32]()
        for i in 0...around {
            let a = Float(i) / Float(around) * 2 * .pi
            let c = SIMD3<Float>(cos(a) * R, 0, sin(a) * R)
            for j in 0...tube {
                let b = Float(j) / Float(tube) * 2 * .pi
                let n = SIMD3<Float>(cos(a) * cos(b), sin(b), sin(a) * cos(b))
                pos.append(c + n * r); nor.append(n)
            }
        }
        let w = tube + 1
        for i in 0..<around {
            for j in 0..<tube {
                let a = UInt32(i * w + j), b = UInt32(i * w + j + 1)
                let c = UInt32((i + 1) * w + j), d = UInt32((i + 1) * w + j + 1)
                idx += [a, b, c, b, d, c]
            }
        }
        var desc = MeshDescriptor(name: "torus")
        desc.positions = MeshBuffers.Positions(pos)
        desc.normals = MeshBuffers.Normals(nor)
        desc.primitives = .triangles(idx)
        return try? MeshResource.generate(from: [desc])
    }

    private static func tex(_ pattern: Pattern, _ semantic: TextureResource.Semantic) -> TextureResource? {
        let key = "\(pattern)"
        if let t = cache[key] { return t }
        let n = 256
        var px = [UInt8](repeating: 255, count: n * n * 4)
        let pixels = pattern.pixels(n)
        for i in 0..<(n * n) {
            let c = simd_clamp(pixels[i], .zero, .one)
            px[i * 4] = UInt8(c.x * 255); px[i * 4 + 1] = UInt8(c.y * 255); px[i * 4 + 2] = UInt8(c.z * 255)
        }
        guard let provider = CGDataProvider(data: Data(px) as CFData),
              let image = CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent),
              let t = try? TextureResource(image: image, options: .init(semantic: semantic)) else { return nil }
        cache[key] = t
        return t
    }

    private static let terryColour = Pattern.terryColour
    private static let terryNormal = Pattern.terryNormal
    private static let glitterColour = Pattern.glitterColour
    private static let glitterGlow = Pattern.glitterGlow
    private static let holoColour = Pattern.holo

    struct Rng {
        var s: UInt32
        mutating func next() -> Float { s = s &* 1_103_515_245 &+ 12_345; return Float((s >> 8) % 10_000) / 10_000 }
    }

    enum Pattern: CustomStringConvertible {
        case terryColour, terryNormal, glitterColour, glitterGlow, holo, pearl, stripes, sprayLabel, petal
        var description: String {
            switch self {
            case .terryColour: "terryColour"
            case .terryNormal: "terryNormal"
            case .glitterColour: "glitterColour"
            case .glitterGlow: "glitterGlow"
            case .holo: "holo"
            case .pearl: "pearl"
            case .stripes: "stripes"
            case .sprayLabel: "sprayLabel"
            case .petal: "petal"
            }
        }

        func pixels(_ n: Int) -> [SIMD3<Float>] {
            var rng = Rng(s: 21)
            switch self {
            case .terryColour, .terryNormal:
                // little loops of yarn: bumpy noise, blurred once, so the surface reads as terry
                var h = (0..<(n * n)).map { _ in rng.next() }
                h = blur(h, n)
                if self == .terryColour {
                    let warm = SIMD3<Float>(1.0, 0.93, 0.70), deep = SIMD3<Float>(0.98, 0.78, 0.42)
                    return h.map { deep + (warm - deep) * min(1, $0 * 1.4) }
                }
                return (0..<(n * n)).map { i in
                    let x = i % n, y = i / n
                    let dx = h[y * n + (x + 1) % n] - h[y * n + (x + n - 1) % n]
                    let dy = h[((y + 1) % n) * n + x] - h[((y + n - 1) % n) * n + x]
                    let v = normalize(SIMD3<Float>(-dx * 6, -dy * 6, 1))
                    return v * 0.5 + 0.5
                }
            case .glitterColour, .glitterGlow:
                // orange with tiny square sparkles (the pixelated glitter on the head)
                let orange = SIMD3<Float>(1.0, 0.55, 0.12)
                var out = [SIMD3<Float>](repeating: self == .glitterGlow ? orange * 0.6 : orange, count: n * n)
                for _ in 0..<1800 {
                    let x = Int(rng.next() * Float(n - 2)), y = Int(rng.next() * Float(n - 2))
                    let b = rng.next()
                    let c: SIMD3<Float> = b > 0.6 ? [1, 0.95, 0.4] : [1, 0.75, 0.2]
                    for dy in 0..<2 { for dx in 0..<2 { out[(y + dy) * n + x + dx] = c } }
                }
                return out
            case .pearl:
                // pearly white leather with a lilac / cyan / pink iridescent drift
                let stops: [SIMD3<Float>] = [[0.86, 0.84, 1.0], [0.70, 0.88, 1.0], [1.0, 0.80, 0.95],
                                             [0.82, 0.76, 1.0], [0.86, 0.84, 1.0]]
                return (0..<(n * n)).map { i in
                    let x = Float(i % n) / Float(n), y = Float(i / n) / Float(n)
                    var t = x * 0.8 + y * 0.6 + 0.1 * sin(y * 6.28 * 2)
                    t = t - floor(t)
                    let f = t * Float(stops.count - 1)
                    let k = min(Int(f), stops.count - 2)
                    let u = f - Float(k)
                    return stops[k] + (stops[k + 1] - stops[k]) * (u * u * (3 - 2 * u))
                }
            case .stripes:
                // From outside seam to fly, mirrored around the back of the leg.
                let cols: [SIMD3<Float>] = [[0.15,0.31,0.59], [0.08,0.7,0.78], [0.88,0.2,0.08],
                                            [1,0.87,0.09], [0.97,0.33,0.08], [0.72,0.86,0.22],
                                            [1,0.82,0.1], [0.91,0.23,0.09]]
                return (0..<(n * n)).map { i in
                    let x = abs(2 * Float(i % n) / Float(n) - 1)
                    let band = min(cols.count - 1, Int(x * Float(cols.count)))
                    let yarn = Float((i &* 2_654_435_761) % 100) / 100
                    let seam = (i / n == n - 4 || i / n == n - 5) && i % 4 < 3
                    return cols[band] * (seam ? 0.64 : 0.9 + 0.1 * yarn)
                }
            case .sprayLabel:
                // red over white like a soup-can label, a red band with gold stars near the
                // bottom, and blue paint flicked all over it with a few long runs (no lettering)
                let red = SIMD3<Float>(0.70, 0.12, 0.10), white = SIMD3<Float>(0.96, 0.95, 0.93)
                let band = SIMD3<Float>(0.62, 0.12, 0.12), gold = SIMD3<Float>(0.85, 0.65, 0.25)
                let blue = SIMD3<Float>(0.18, 0.60, 0.85)
                var out = (0..<(n * n)).map { i -> SIMD3<Float> in
                    let x = Float(i % n) / Float(n), y = Float(i / n) / Float(n)   // y: 0 = top
                    if y < 0.5 { return red * (0.92 + 0.08 * sin(x * 40)) }
                    if (0.80..<0.815).contains(y) || (0.885..<0.9).contains(y) { return band }
                    if (0.83..<0.87).contains(y) {
                        let cx = (x * 18).truncatingRemainder(dividingBy: 1) - 0.5, cy = (y - 0.85) / 0.02
                        let r = (cx * cx * 4 + cy * cy).squareRoot()
                        let a = atan2(cy, cx * 2) * 5 / 2
                        if r < 0.55 + 0.35 * cos(a * 2) { return gold }
                    }
                    return white
                }
                for _ in 0..<2600 {          // splatter
                    let cx = Int(rng.next() * Float(n)), cy = Int(rng.next() * Float(n))
                    let s = rng.next() < 0.85 ? 0 : 1
                    for dy in -s...s { for dx in -s...s {
                        out[((cy + dy + n) % n) * n + (cx + dx + n) % n] = blue
                    } }
                }
                for _ in 0..<5 {             // runs
                    let x0 = Int(rng.next() * Float(n)), len = Int(Float(n) * (0.3 + rng.next() * 0.6))
                    let wid = rng.next() < 0.5 ? 1 : 3
                    for y in 0..<len { for dx in 0..<wid { out[y * n + (x0 + dx) % n] = blue } }
                }
                return out
            case .petal:
                // a shade map multiplied into the petal's colour (u across, v from base to tip):
                // deeper toward the base, paler at the rim and tip, fine veins fanning out from
                // the base, and a faint mottle so it isn't flat
                return (0..<(n * n)).map { i in
                    let u = Float(i % n) / Float(n), v = Float(i / n) / Float(n)
                    let across = abs(u - 0.5) * 2
                    var k: Float = 0.74 + 0.22 * v + 0.12 * across * across
                    let fan = (u - 0.5) / (0.25 + 0.75 * v)            // veins spread toward the tip
                    let vein = pow(abs(sin(fan * 26 + 0.4 * sin(v * 7))), 10)
                    k -= 0.13 * vein * (1 - 0.6 * v)
                    k += 0.035 * sin(u * 57 + v * 31) * sin(v * 43 - u * 23)
                    k = min(max(k, 0), 1)
                    return [k, k * 0.98, k * 0.97]
                }
            case .holo:
                // smooth bands that wander through green, pink, cyan and yellow
                let stops: [SIMD3<Float>] = [[0.15, 1.0, 0.45], [1.0, 0.25, 0.80], [0.10, 0.80, 1.0],
                                             [0.95, 1.0, 0.25], [0.15, 1.0, 0.45]]
                return (0..<(n * n)).map { i in
                    let x = Float(i % n) / Float(n), y = Float(i / n) / Float(n)
                    var t = y * 0.9 + x * 0.35 + 0.08 * sin(x * 6.28)
                    t = t - floor(t)
                    let f = t * Float(stops.count - 1)
                    let k = min(Int(f), stops.count - 2)
                    let u = f - Float(k)
                    let s = u * u * (3 - 2 * u)
                    return stops[k] + (stops[k + 1] - stops[k]) * s
                }
            }
        }

        private func blur(_ h: [Float], _ n: Int) -> [Float] {
            (0..<(n * n)).map { i in
                let x = i % n, y = i / n
                var s: Float = 0
                for dy in -1...1 { for dx in -1...1 { s += h[((y + dy + n) % n) * n + (x + dx + n) % n] } }
                return s / 9
            }
        }
    }
}
