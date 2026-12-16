import RealityKit
import UIKit

/// The snow globe (glass → ambient & seasonal) and its styles. Pick it up and shake it to change
/// the song.
///   classic    a turned red lacquer base, brass bands, a snowy mound with two pines and the snowman
///   beanie     a snowman in a knitted beanie, glass belly full of snow, puffing breath
///   cocoa      a red star mug of hot cocoa with marshmallows and candy canes, steaming
///   twenty7    a pearl-silver globe with a puffy green "27" under the snow
///   knit_tree  a cable-knit Christmas tree with pom-pom baubles
@MainActor
enum SnowGlobe {
    /// Glass sphere: centre and radius; it is cut flat where it sits in the base.
    static let centre: SIMD3<Float> = [0, 0.1018, 0]
    static let radius: Float = 0.072
    static let seat: Float = 0.05           // height of the cut (glass radius 0.05 there)
    static let groundTop: Float = 0.0625    // top of the snow mound

    static func make(style: String?) -> Entity {
        let model: Entity
        switch style {
        case "beanie": model = WinterScenes.beanieSnowman()
        case "cocoa": model = WinterScenes.cocoaMug()
        case "knit_tree": model = WinterScenes.knitTree()
        case "twenty7": model = twentySeven()
        default: return classic()
        }
        let exposure: Float = switch style {
        case "beanie": 2.45
        case "twenty7": 2.2
        default: 3
        }
        Craft.light(model, exposure: exposure)
        return model
    }

    private static func classic() -> Entity {
        let e = Entity()
        let wood = Craft.plastic("#B3241C", roughness: 0.3, clearcoat: 0.9)   // red lacquer
        let brass = Craft.metal("#C29A3A", roughness: 0.22)

        // Turned base: foot, a cove, a bead, then a collar that takes the glass.
        let base: [SIMD2<Float>] = [[0, 0], [0.063, 0], [0.068, 0.004], [0.068, 0.012], [0.063, 0.017],
                                    [0.058, 0.024], [0.059, 0.031], [0.061, 0.036], [0.057, 0.041],
                                    [0.0535, 0.047], [0.052, 0.051], [0.03, 0.052], [0, 0.052]]
        if let b = Craft.turned(base, wood, at: .zero, ring: 64, steps: 5) { e.addChild(b) }
        if let r = Craft.ring(major: 0.066, minor: 0.0016, brass, at: [0, 0.0145, 0]) { e.addChild(r) }
        if let r = Craft.ring(major: 0.0515, minor: 0.0022, brass, at: [0, 0.0505, 0]) { e.addChild(r) }

        let snowMat = addGround(to: e)
        // Two little pines behind the snowman, snow on each tier.
        let needle = Craft.plastic("#2F6B4C", roughness: 0.7, clearcoat: 0)
        let bark = Craft.rubber("#5A3A22")
        for (x, z, h) in [(-0.03, -0.018, 0.044), (0.027, -0.024, 0.036)] as [(Float, Float, Float)] {
            let tree = Entity()
            tree.position = [x, 0.057, z]
            tree.addChild(ObjectFactory.part(.generateCylinder(height: h * 0.2, radius: h * 0.06), bark, at: [0, h * 0.1, 0]))
            for (i, f) in [Float(0.0), 0.3, 0.56].enumerated() {
                let w = h * (0.34 - Float(i) * 0.08), th = h * 0.42
                tree.addChild(ObjectFactory.part(.generateCone(height: th, radius: w), needle, at: [0, h * 0.18 + f * h + th / 2, 0]))
                tree.addChild(ObjectFactory.part(.generateCone(height: th * 0.32, radius: w * 0.42), snowMat,
                                                 at: [0, h * 0.18 + f * h + th * 0.86, 0]))
            }
            e.addChild(tree)
        }
        // Snowman: placeholder until snowman.usdz replaces it. Dances while the globe plays.
        e.addChild(placeholderSnowman())
        addSnow(to: e, count: 200)
        addGlass(to: e)
        return e
    }

    /// A pearl-silver two-step base and a puffy lime "27" with snow settled on top.
    private static func twentySeven() -> Entity {
        let root = Entity()
        var silver = Craft.metal("#E6E5DF", roughness: 0.39)
        silver.metallic = 0.5
        let base: [SIMD2<Float>] = [[0, 0], [0.054, 0], [0.063, 0], [0.065, 0.0015], [0.065, 0.011],
                                    [0.064, 0.013], [0.059, 0.014], [0.0585, 0.016],
                                    [0.0585, 0.027], [0.057, 0.029], [0.054, 0.029], [0.047, 0.029], [0, 0.029]]
        if let b = Craft.turned(base, silver, at: .zero, ring: 80, steps: 4) { root.addChild(b) }
        // Lower the complete globe together so the snow bounds stay in glass-local coordinates.
        let e = Entity()
        e.position.y = 0.029 - seat
        root.addChild(e)
        let bank: [SIMD2<Float>] = [[0.05, seat], [0.052, 0.054], [0.049, 0.059],
                                    [0.041, 0.061], [0.018, 0.062], [0, groundTop]]
        let lime = WinterScenes.latex("#91EE37")
        let snow = WinterScenes.snowFrosting()
        if let mound = Craft.turned(bank, snow, at: .zero, ring: 72) { e.addChild(mound) }
        let digits: [(path: [SIMD2<Float>], snowOn: [ClosedRange<Int>], at: SIMD3<Float>, yaw: Float)] = [
            (WinterScenes.twoPath, WinterScenes.twoSnow, [-0.046, 0.064, 0.005], 0.11),
            (WinterScenes.sevenPath, WinterScenes.sevenSnow, [0.006, 0.064, -0.005], -0.12),
        ]
        for (i, d) in digits.enumerated() {
            let g = Entity()
            g.position = d.at
            g.orientation = simd_quatf(angle: d.yaw, axis: [0, 1, 0])
            let pts = d.path.map { SIMD3<Float>($0.x, $0.y, 0) }
            WinterScenes.addTube(pts, radius: 0.0114, lime, to: g, inflated: true)
            for r in d.snowOn {
                // A wavy lip overhangs the front edge of the plush stroke.
                let top = r.map { j in
                    pts[j] + SIMD3<Float>(0, 0.009 + 0.0013 * sin(Float(j) * 2.4), 0.002)
                }
                WinterScenes.addTube(top, radius: 0.0105, snow, to: g, flatten: 0.48)
            }
            g.components.set(PulseComponent(style: .dance, rate: 3.4, amplitude: 0.004, phase: Float(i) * 1.6))
            e.addChild(g)
        }
        addSnow(to: e, count: 300, size: 0.45)
        addGlass(to: e, opacity: 0.065)
        return root
    }

    /// The snowy mound inside the glass and a few soft drifts; returns the snow material.
    @discardableResult
    private static func addGround(to e: Entity) -> PhysicallyBasedMaterial {
        var snowMat = PhysicallyBasedMaterial()
        snowMat.baseColor = .init(tint: UIColor(white: 0.98, alpha: 1))
        snowMat.roughness = 0.92
        snowMat.sheen = .init(tint: UIColor(white: 1, alpha: 1))
        let ground: [SIMD2<Float>] = [[0.0495, seat + 0.001], [0.047, 0.0545], [0.04, 0.0585],
                                      [0.028, 0.061], [0.014, 0.0622], [0, groundTop]]
        if let g = Craft.turned(ground, snowMat, at: .zero, ring: 64, steps: 6) { e.addChild(g) }
        for (x, z, s) in [(-0.026, 0.022, 0.011), (0.031, 0.014, 0.009), (0.006, -0.03, 0.012)] as [(Float, Float, Float)] {
            let d = ObjectFactory.part(.generateSphere(radius: s), snowMat, at: [x, 0.057, z])
            d.scale = [1.3, 0.45, 1.1]
            e.addChild(d)
        }
        return snowMat
    }

    /// Snow, always drifting and kept inside the glass; a shake swirls it. Opaque: see-through
    /// flakes inside see-through glass have no stable draw order and blink.
    private static func addSnow(to e: Entity, count: Int, size: Float = 1) {
        let snow = Entity()
        snow.name = "snow"
        let flakeMat = ObjectFactory.unlit(.white, opacity: 1)
        let flakeMesh = MeshResource.generateSphere(radius: 0.001)   // one mesh for every flake
        let inner = radius - 0.006
        let low = groundTop, high = centre.y + radius * 0.78
        var seed: UInt32 = 11
        func rand() -> Float { seed = seed &* 1_103_515_245 &+ 12_345; return Float((seed >> 8) % 10_000) / 10_000 }
        for _ in 0..<count {
            let y = low + rand() * (high - low)
            let dy = y - centre.y
            let room = sqrt(max(0, inner * inner - dy * dy))
            let a = rand() * 2 * .pi, rad = sqrt(rand()) * room
            let flake = ObjectFactory.part(flakeMesh, flakeMat, at: [cos(a) * rad, y, sin(a) * rad])
            flake.scale = .init(repeating: (0.8 + rand() * 1.2) * size)
            var drift = DriftComponent(speed: 0.005 + rand() * 0.01, low: low, high: high)
            drift.bound = SIMD4(centre, inner)
            flake.components.set(drift)
            snow.addChild(flake)
        }
        e.addChild(snow)
    }

    /// Glass last so it draws over the inside: the sphere, cut where it meets the collar.
    private static func addGlass(to e: Entity, opacity: Float = 0.14) {
        var glass = Craft.glass("#EEF6FF", opacity: opacity)
        // no depth: the imported snowman is drawn as see-through too, and glass that wrote depth
        // first would hide it
        glass.writesDepth = false
        let start = asin((seat - centre.y) / radius)
        var shell: [SIMD2<Float>] = []
        for i in 0...24 {
            let t = start + (Float.pi / 2 - start) * Float(i) / 24
            shell.append([max(cos(t) * radius, 0.0001), centre.y + sin(t) * radius])
        }
        if let g = Craft.turned(shell, glass, at: .zero, ring: 72, steps: 2) { e.addChild(g) }
    }

    private static func placeholderSnowman() -> Entity {
        let snowman = Entity()
        snowman.name = "snowman"
        snowman.position = [0, groundTop - 0.003, 0.006]
        snowman.components.set(PulseComponent(style: .dance, rate: 4, amplitude: 0.005))
        let s: Float = 0.85
        let snowWhite = SimpleMaterial(color: UIColor(white: 0.97, alpha: 1), roughness: 0.9, isMetallic: false)
        let ink = ObjectFactory.solid(UIColor(hex: "#151515")), red = ObjectFactory.solid(UIColor(hex: "#C8202A"))
        func add(_ m: MeshResource, _ mat: any RealityKit.Material, _ p: SIMD3<Float>) -> ModelEntity {
            let part = ObjectFactory.part(m, mat, at: p * s)
            snowman.addChild(part)
            return part
        }
        _ = add(.generateSphere(radius: 0.024 * s), snowWhite, [0, 0.02, 0])
        _ = add(.generateSphere(radius: 0.018 * s), snowWhite, [0, 0.052, 0])
        _ = add(.generateSphere(radius: 0.0135 * s), snowWhite, [0, 0.077, 0])
        _ = add(.generateCylinder(height: 0.008 * s, radius: 0.0165 * s), red, [0, 0.066, 0])
        _ = add(.generateCylinder(height: 0.002 * s, radius: 0.016 * s), ink, [0, 0.088, 0])
        _ = add(.generateCylinder(height: 0.016 * s, radius: 0.0095 * s), ink, [0, 0.096, 0])
        let nose = add(.generateCone(height: 0.012 * s, radius: 0.0025 * s), ObjectFactory.solid(UIColor(hex: "#F07A1A")), [0, 0.077, 0.018])
        nose.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        for x: Float in [-0.005, 0.005] { _ = add(.generateSphere(radius: 0.0018 * s), ink, [x, 0.081, 0.012]) }
        return snowman
    }
}
