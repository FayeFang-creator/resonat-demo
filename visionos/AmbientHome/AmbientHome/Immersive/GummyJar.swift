import RealityKit
import UIKit

/// A glass jar of gummy bears (material "candy" → pop), with a few bears spilled on the counter.
/// The bears are clear, glossy jelly that glows a little in its own colour, like the reference
/// photo: one smooth moulded body (head, ears, snout, arms, legs and round foot pads melted into
/// each other), so you never see parts overlapping inside the jelly.
/// While the music plays the bears in the jar bounce and the loose ones wobble like jelly.
///   mixed   red, purple, blue, yellow, orange, green
///   berry   reds, pinks and purples → sweeter, love songs
///   ocean   blues, purples, a little green → cooler, synths
@MainActor
enum GummyJar {
    static func palette(_ style: String?) -> [String] {
        switch style {
        case "berry": ["#FF3B57", "#FF6F91", "#B23CFF", "#E0245E", "#FF8FB1", "#9B2CF0"]
        case "ocean": ["#1F5BFF", "#3FA0FF", "#7A3CFF", "#2CC7E0", "#1F5BFF", "#36D58A"]
        default: ["#FC5367", "#A535D9", "#155BFA", "#FFAF14", "#FF7630", "#29C887"]
        }
    }

    /// `clear`: see-through jelly, for the loose bears on the counter. The bears heaped in the
    /// jar are opaque (with an inner glow so they still read as jelly): a dozen
    /// overlapping see-through bodies behind glass have no stable front-to-back order, so they
    /// flicker as they bounce and as you move.
    static func jelly(_ hex: String, clear: Bool = true) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        let colour = UIColor(hex: hex)
        // The narrow edges transmit more light than the deep centre of the mould.
        let syrup = WinterScenes.texture("syrup", 128, { x,y,n in
            let edge = Float(x) / Float(n)
            let glow = 0.52 + 0.48 * edge + 0.04 * cos(Float(y) * 0.05)
            return SIMD3(repeating: glow)
        })
        m.baseColor = .init(tint: colour, texture: syrup.map { .init($0) })
        m.roughness = 0.15
        m.specular = 0.88
        m.clearcoat = 1.0
        m.clearcoatRoughness = 0.08
        // Bake the tint into the emission map so bright rims retain the candy colour.
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        colour.getRed(&red, green: &green, blue: &blue, alpha: nil)
        let rgb = SIMD3<Float>(Float(red), Float(green), Float(blue))
        let transmission = WinterScenes.texture("jelly-" + hex, 64, { x,_,n in
            let edge = Float(x) / Float(n - 1)
            return rgb * (0.54 + 0.46 * edge) + SIMD3(repeating: 0.15 * edge * edge)
        })
        m.emissiveColor = .init(color: .black, texture: transmission.map { .init($0) })
        m.emissiveIntensity = clear ? 0.94 : 0.56
        if clear {
            m.blending = .transparent(opacity: 0.78)
            m.writesDepth = false
        }
        return m
    }

    static func make(style: String?) -> Entity {
        let e = Entity()
        e.name = "gummy_jar"
        let colours = palette(style)
        guard let bear = bearMesh, let sweet = jarMesh else { return e }
        let size: Float = 0.028            // bear height ≈ 1.6 units → about 4.5 cm

        // [radius, height] in mm, from the inset foot to the mouth.
        let profile: [SIMD2<Float>]
        let tint: String
        switch style {
        case "berry":
            profile = [[0,2],[36,2],[47,0],[54,6],[62,29],[64,56],[60,84],[52,101],[41,110],[40,118]]
            tint = "#E95486"
        case "ocean":
            profile = [[0,2],[34,2],[44,0],[48,6],[49,23],[49,112],[46,126],[35,139],[33,147],[33,154]]
            tint = "#43B9DB"
        default:
            profile = [[0,2],[39,2],[49,0],[54,6],[55,17],[55,115],[53,127],[48,132],[48,138]]
            tint = "#FF96B4"
        }
        let mouth = profile.last! * 0.001
        var glass = Craft.glass("#FFF9F6", opacity: 0.105)
        glass.writesDepth = false
        if let body = Craft.turned(profile.map { $0 * 0.001 }, glass, at: .zero, ring: 80, steps: 4) {
            e.addChild(body)
        }
        for (r, y) in [(profile[2].x * 0.001, Float(0.003)), (mouth.x, mouth.y - 0.004)] {
            if let rim = Craft.ring(major: r, minor: 0.0026, glass, at: [0,y,0]) { e.addChild(rim) }
        }
        let lid = Craft.plastic(tint, roughness: 0.31, clearcoat: 0.65)
        let r = mouth.x + 0.003
        let cap: [SIMD2<Float>] = [[0,0],[r-0.005,0],[r,0.002],[r,0.014],[r-0.002,0.016],
                                    [r-0.006,0.017],[r-0.011,0.016],[0,0.016]]
        if let top = Craft.turned(cap, lid, at: [0,mouth.y,0], ring: 72, steps: 3) { e.addChild(top) }
        let grip: [SIMD2<Float>] = [[r,0.003],[r+0.0004,0.004],[r+0.0004,0.012],[r,0.013]]
        if let mesh = WinterScenes.ribbedLathe(grip, ribs: 72, depth: 0.018, ring: 288, steps: 2) {
            e.addChild(ObjectFactory.part(mesh, lid, at: [0,mouth.y,0]))
        }
        if let bead = Craft.ring(major: r - 0.006, minor: 0.0011, lid, at: [0,mouth.y + 0.017,0]) {
            e.addChild(bead)
        }
        Craft.light(e, exposure: 2.45)

        // bears heaped in the jar, in loose layers, each at its own tilt
        var rng = BalloonSkin.Rng(s: 7)
        var count = 0
        for layer in 0..<4 {
            let y = 0.026 + Float(layer) * (mouth.y - 0.06) / 3
            let n = layer == 3 ? 3 : 4
            for k in 0..<n {
                let a = Float(k) / Float(n) * 2 * .pi + Float(layer) * 0.8
                let rad: Float = layer == 3 ? 0.013 : (style == "berry" ? 0.026 : 0.021)
                let b = bearEntity(sweet, jelly(colours[count % colours.count], clear: false), size: size * (style == "berry" ? 0.94 : 0.98))
                b.position = [cos(a) * rad, y, sin(a) * rad]
                b.orientation = simd_quatf(angle: rng.next() * 6.28, axis: [0, 1, 0])
                    * simd_quatf(angle: (rng.next() - 0.5) * 2.6, axis: simd_normalize([rng.next() - 0.5, 0.2, rng.next() - 0.5]))
                // each style moves the heap its own way: rainbow hops at random, berry sways
                // slowly together, ocean ripples up the jar layer by layer
                let move: GummyComponent.Move = style == "berry" ? .jarSway : (style == "ocean" ? .jarRipple : .jarHop)
                let ph = style == "ocean" ? Float(layer) * 0.9 : (style == "berry" ? Float(layer) * 0.25 : rng.next() * 6.28)
                b.components.set(GummyComponent(base: b.position, move: move, phase: ph, pose: b.orientation))
                e.addChild(b)
                count += 1
            }
        }
        addLoose(to: e, style: style, bear: bear, colours: colours, size: size)
        return e
    }

    /// The bears out on the counter, different for each style:
    /// rainbow, four lying on their backs wobbling like jelly (as in the photo);
    /// berry, a pair standing face to face, slow-dancing and leaning in;
    /// ocean, five in an arc round the jar doing a wave.
    private static func addLoose(to e: Entity, style: String?, bear: MeshResource, colours: [String], size: Float) {
        let feet = -bear.bounds.min.y      // lift a standing bear so its feet touch the counter
        func stand(_ s: Float) -> Float { feet * s }
        switch style {
        case "berry":
            let pair: [(SIMD3<Float>, Float, Float)] = [([0.07, 0, 0.078], 1.0, 1), ([0.108, 0, 0.078], -1.0, -1)]
            for (i, (p, yaw, side)) in pair.enumerated() {
                let b = bearEntity(bear, jelly(colours[i == 0 ? 0 : 2]), size: size)
                b.position = p + [0, stand(size), 0]
                b.orientation = simd_quatf(angle: yaw, axis: [0, 1, 0])
                b.components.set(GummyComponent(base: b.position, move: .slowDance(side: side), phase: 0, pose: b.orientation))
                e.addChild(b)
            }
        case "ocean":
            let s = size * 0.82
            for i in 0..<5 {
                let a = -0.95 + Float(i) * 0.475
                let b = bearEntity(bear, jelly(colours[i % colours.count]), size: s)
                b.position = [sin(a) * 0.092, stand(s), cos(a) * 0.092]
                b.orientation = simd_quatf(angle: a, axis: [0, 1, 0])
                b.components.set(GummyComponent(base: b.position, move: .wave, phase: -Float(i) * 0.85, pose: b.orientation))
                e.addChild(b)
            }
        default:
            let loose: [(SIMD3<Float>, Float)] = [([0.078,0,0.015], 0.35), ([0.123,0,0.02], -0.27),
                                                  ([0.065,0,0.084], 0.14), ([0.114,0,0.09], -0.3)]
            for (i, (p, turn)) in loose.enumerated() {
                let b = bearEntity(bear, jelly(colours[i]), size: size)
                b.position = p + [0, 0.3 * size, 0]
                b.orientation = simd_quatf(angle: turn, axis: [0, 1, 0]) * simd_quatf(angle: -.pi / 2, axis: [1, 0, 0])
                b.components.set(GummyComponent(base: b.position, move: .wobble, phase: Float(i) * 2.1, pose: b.orientation))
                e.addChild(b)
            }
        }
    }

    private static func bearEntity(_ mesh: MeshResource, _ m: PhysicallyBasedMaterial, size: Float) -> ModelEntity {
        let b = ModelEntity(mesh: mesh, materials: [m])
        b.name = "gummy"
        b.scale = SIMD3(repeating: size)
        return b
    }

    // MARK: The moulded bear

    /// The bear as one smooth surface: a signed-distance blend of ellipsoids, meshed by casting
    /// rays out from the belly and keeping the outermost crossing. Built once and shared.
    static let bearMesh = mould(around: 96, polar: 72)
    private static let jarMesh = mould(around: 36, polar: 28)

    private static func mould(around: Int, polar: Int) -> MeshResource? {
        // (centre, radii) — x across, y up (head), z out of the belly
        let parts: [(SIMD3<Float>, SIMD3<Float>)] = [
            ([0, -0.12, 0], [0.42, 0.50, 0.29]),                                   // body
            ([0, 0.50, 0], [0.40, 0.35, 0.29]),                                    // head
            ([-0.30, 0.80, -0.02], [0.14, 0.13, 0.11]), ([0.30, 0.80, -0.02], [0.14, 0.13, 0.11]),   // ears
            ([0, 0.40, 0.24], [0.21, 0.15, 0.12]),                                 // snout
            ([0, 0.46, 0.34], [0.095, 0.07, 0.066]),
            ([-0.44, 0.08, 0.06], [0.15, 0.24, 0.15]), ([0.44, 0.08, 0.06], [0.15, 0.24, 0.15]),     // arms
            ([-0.25, -0.58, 0.10], [0.235, 0.255, 0.23]), ([0.25, -0.58, 0.10], [0.235, 0.255, 0.23]),   // legs
            ([-0.25, -0.60, 0.31], [0.165, 0.16, 0.09]), ([0.25, -0.60, 0.31], [0.165, 0.16, 0.09]),   // foot pads
            ([0, -0.1, 0.18], [0.29, 0.32, 0.15]),                                 // round belly
        ]
        func ellipsoid(_ p: SIMD3<Float>, _ c: SIMD3<Float>, _ r: SIMD3<Float>) -> Float {
            let q = (p - c) / r
            return (simd_length(q) - 1) * min(r.x, min(r.y, r.z))
        }
        func smin(_ a: Float, _ b: Float, _ k: Float) -> Float {
            let h = max(k - abs(a - b), 0) / k
            return min(a, b) - h * h * k * 0.25
        }
        func sdf(_ p: SIMD3<Float>) -> Float {
            var d = Float.greatestFiniteMagnitude
            for (c, r) in parts { d = d == .greatestFiniteMagnitude ? ellipsoid(p, c, r) : smin(d, ellipsoid(p, c, r), 0.09) }
            // the face: little dents for the eyes and a smile line on the snout
            for x: Float in [-0.14, 0.14] {
                d = max(d, -(simd_length(p - [x, 0.59, 0.27]) - 0.054))
            }
            d = max(d, -(simd_length((p - [0, 0.36, 0.33]) * [0.9, 3.0, 1]) - 0.07))
            let pad = SIMD3<Float>((abs(p.x) - 0.25) * 0.9, p.y + 0.60, p.z - 0.424)
            return max(d, 0.103 - simd_length(pad))
        }
        let centre = SIMD3<Float>(0, 0.05, 0)
        var pos = [SIMD3<Float>](), nor = [SIMD3<Float>](), uv = [SIMD2<Float>]()
        for j in 0...polar {
            let th = Float(j) / Float(polar) * .pi
            for i in 0...around {
                let ph = Float(i) / Float(around) * 2 * .pi
                let dir = SIMD3<Float>(sin(th) * cos(ph), cos(th), sin(th) * sin(ph))
                // march in from outside to the first (outermost) point inside, then refine
                var t: Float = 1.3, hit: Float = 0.05
                while t > 0 {
                    if sdf(centre + dir * t) < 0 {
                        var lo = t, hi = t + 0.01
                        for _ in 0..<8 { let m = (lo + hi) / 2; if sdf(centre + dir * m) < 0 { lo = m } else { hi = m } }
                        hit = lo
                        break
                    }
                    t -= 0.01
                }
                let p = centre + dir * hit
                let e: Float = 0.004
                var n = SIMD3<Float>(sdf(p + [e, 0, 0]) - sdf(p - [e, 0, 0]),
                                     sdf(p + [0, e, 0]) - sdf(p - [0, e, 0]),
                                     sdf(p + [0, 0, e]) - sdf(p - [0, 0, e]))
                n = simd_length(n) > 1e-6 ? simd_normalize(n) : dir
                pos.append(p); nor.append(n)
                // Brighter through thin rims and the compressed edge of each paw.
                let paw = simd_length(SIMD2<Float>(abs(p.x) - 0.25, p.y + 0.60))
                let rim = max(0, 1 - abs(paw - 0.115) * 24)
                let edge = 1 - abs(n.z) + 0.5 * rim + max(0, -p.y - 0.44)
                uv.append([min(0.98, 0.02 + edge), Float(j) / Float(polar)])
            }
        }
        let w = around + 1
        var idx = [UInt32]()
        for j in 0..<polar {
            for i in 0..<around {
                let a = UInt32(j * w + i), b = UInt32(j * w + i + 1)
                let c = UInt32((j + 1) * w + i), d = UInt32((j + 1) * w + i + 1)
                idx += [a, b, c, b, d, c]
            }
        }
        var desc = MeshDescriptor(name: "gummy_bear")
        desc.positions = MeshBuffers.Positions(pos)
        desc.normals = MeshBuffers.Normals(nor)
        desc.textureCoordinates = MeshBuffers.TextureCoordinates(uv)
        desc.primitives = .triangles(idx)
        return try? MeshResource.generate(from: [desc])
    }
}

/// Gummy bears moving: in the jar they hop a little, out of step; on the counter they wobble
/// like jelly (squash and stretch). Calm when idle, lively while the music plays.
struct GummyComponent: Component {
    enum Move {
        case jarHop, jarSway, jarRipple          // in the jar
        case wobble                              // lying on the counter
        case slowDance(side: Float)              // standing pair, +1 left / -1 right
        case wave                                // standing in a row, one after another
    }
    var base: SIMD3<Float>
    var move: Move
    var phase: Float
    var pose: simd_quatf
    var active = false
    var t: Float = 0
    var energy: Float = 0
    var rest: SIMD3<Float>? = nil   // the bear's own scale
}

@MainActor
struct GummySystem: System {
    static let query = EntityQuery(where: .has(GummyComponent.self))
    init(scene: RealityKit.Scene) {}

    func update(context: SceneUpdateContext) {
        let dt = Float(min(context.deltaTime, 1.0 / 30))
        for e in context.entities(matching: Self.query, updatingSystemWhen: .rendering) {
            guard var c = e.components[GummyComponent.self] else { continue }
            if c.rest == nil { c.rest = e.scale }
            c.t += dt
            c.energy += ((c.active ? 1 : 0.15) - c.energy) * min(dt * 2, 1)
            let k = c.energy
            func squashed(_ q: Float) -> SIMD3<Float> { c.rest! * SIMD3(1 / q.squareRoot(), q, 1 / q.squareRoot()) }
            switch c.move {
            case .jarHop:
                let beat = c.t * 7.5 + c.phase
                let hop = sin(beat) * sin(beat)
                e.position = c.base + [0, 0.006 * hop * k, 0]
                e.scale = squashed(1 - 0.12 * k * (1 - hop))
            case .jarSway:
                // the whole heap rocks together, slow and soft
                let s = sin(c.t * 2.6 + c.phase)
                e.position = c.base + [0.003 * s * k, 0.002 * s * s * k, 0]
                e.orientation = simd_quatf(angle: 0.12 * s * k, axis: [0, 0, 1]) * c.pose
            case .jarRipple:
                // a swell that runs up the jar, bottom layer first
                let w = sin(c.t * 5 - c.phase)
                let up = max(w, 0)
                e.position = c.base + [0, 0.007 * up * up * k, 0]
                e.scale = squashed(1 + 0.1 * k * w)
            case .wobble:
                let w = 0.1 * k * sin((c.t * 7.5 + c.phase) * 1.4)
                e.scale = c.rest! * SIMD3(1 + w * 0.6, 1 - w * 0.3, 1 - w)
            case .slowDance(let side):
                // step from foot to foot, leaning in toward the partner on every other beat
                let t = c.t * 2.2
                let rock = sin(t)
                let lean = 0.5 + 0.5 * sin(t * 0.5)
                e.position = c.base + [0, 0.0025 * rock * rock * k, 0]
                e.orientation = simd_quatf(angle: -side * 0.22 * lean * k, axis: [0, 0, 1]) * c.pose
                    * simd_quatf(angle: 0.14 * rock * k, axis: [0, 0, 1])
            case .wave:
                // each jumps in turn with a little spin at the top, then lands with a squash
                let cyc = c.t * 4.2 + c.phase
                let up = max(sin(cyc), 0)
                let jump = up * up
                e.position = c.base + [0, 0.014 * jump * k, 0]
                e.orientation = c.pose * simd_quatf(angle: 0.5 * jump * k, axis: [0, 1, 0])
                let land = max(-sin(cyc), 0)
                e.scale = squashed(1 - 0.16 * k * land * land + 0.08 * k * jump)
            }
            e.components.set(c)
        }
    }
}
