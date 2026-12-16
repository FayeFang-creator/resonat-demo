import Metal
import RealityKit
import UIKit

/// The snow globe's cosy styles (see SnowGlobe), with the knit, latex, fluff and candy finishes
/// they share. Textures are drawn in code once and cached.
@MainActor
enum WinterScenes {

    // MARK: Beanie snowman: a fluffy head in a striped beanie on a glass belly full of snow

    static func beanieSnowman() -> Entity {
        let e = Entity()
        let fig = Entity()
        fig.components.set(PulseComponent(style: .dance, rate: 3, amplitude: 0.003))
        e.addChild(fig)

        // belly: a milky blush core seen through a glass bell, snow drifting in between
        let bell: [SIMD2<Float>] = [[0, 0], [0.052, 0], [0.059, 0.008], [0.064, 0.024],
                                    [0.063, 0.044], [0.054, 0.062], [0.047, 0.07],
                                    [0.037, 0.08], [0.036, 0.088], [0.03, 0.095]]
        var core = fluff("#FFE2D8")
        core.roughness = 0.72
        core.textureCoordinateTransform = .init(scale: [10, 10])
        core.emissiveColor = .init(color: UIColor(hex: "#FFDCCF"))
        core.emissiveIntensity = 0.06
        if let c = Craft.turned(bell.map { [$0.x * 0.8, $0.y * 0.96 + 0.002] }, core, at: .zero, ring: 64) { fig.addChild(c) }
        let specks = Entity()
        specks.name = "snow"
        let speckMat = ObjectFactory.unlit(.white, opacity: 1)
        var rng = BalloonSkin.Rng(s: 5)
        let bc: SIMD3<Float> = [0, 0.034, 0], br: Float = 0.057
        for _ in 0..<145 {
            let y = 0.006 + rng.next() * 0.064, dy = y - bc.y
            let room = sqrt(max(0, br * br - dy * dy))
            let fraction = 0.93 + 0.07 * rng.next()
            let a = rng.next() * 2 * .pi, rad = room * fraction
            let s = ObjectFactory.part(.generateSphere(radius: 0.00045 + rng.next() * 0.00095), speckMat,
                                       at: [cos(a) * rad, y, sin(a) * rad])
            var d = DriftComponent(speed: 0.003 + rng.next() * 0.006, low: 0.006, high: 0.07)
            d.bound = SIMD4(bc, br)
            d.shellFraction = fraction
            s.components.set(d)
            specks.addChild(s)
        }
        fig.addChild(specks)
        var glass = Craft.glass("#FFE6E0", opacity: 0.19)
        glass.writesDepth = false
        if let g = Craft.turned(bell, glass, at: .zero, ring: 72) { fig.addChild(g) }

        // head
        let c: SIMD3<Float> = [0, 0.112, 0], R: Float = 0.045
        fig.addChild(ObjectFactory.part(.generateSphere(radius: R), fluff("#FBF6F1"), at: c))
        let eye = BalloonSkin.glossy(UIColor(hex: "#1E1210"))
        for x: Float in [-0.4, 0.4] {
            let d = simd_normalize(SIMD3<Float>(x, 0.08, 0.9))
            fig.addChild(ObjectFactory.part(.generateSphere(radius: 0.0042), eye, at: c + d * (R - 0.001)))
        }
        let beakDir = simd_normalize(SIMD3<Float>(0, -0.14, 1))
        let carrot: [SIMD2<Float>] = [[0, 0], [0.009, 0.001], [0.0105, 0.005], [0.008, 0.014],
                                       [0.003, 0.029], [0.0018, 0.031], [0, 0.0315]]
        if let nose = Craft.turned(carrot, BalloonSkin.glossy(UIColor(hex: "#FF8416")),
                                   at: c + beakDir * (R - 0.004), axis: beakDir, ring: 32, steps: 3) {
            fig.addChild(nose)
        }

        // Tilt the whole hat about the centre of the head. Adjacent bands share edge rings.
        let hat = Entity()
        hat.position = c + [0, 0.005, 0]
        hat.orientation = simd_quatf(angle: 0.22, axis: [0, 0, 1]) * simd_quatf(angle: -0.17, axis: [1, 0, 0])
        fig.addChild(hat)
        func band(_ profile: [SIMD2<Float>], _ colour: String, rows: Int) {
            if let mesh = ribbedLathe(profile, ribs: 64, depth: 0.021, ring: 256, steps: 3) {
                hat.addChild(ModelEntity(mesh: mesh, materials: [knit(colour, cols: 128, rows: rows)]))
            }
        }
        let ivory = "#FFF5E7"
        let stripeBottom: SIMD2<Float> = [0.048, 0.024], stripeTop: SIMD2<Float> = [0.043, 0.036]
        band([[0.041, 0.005], [0.048, 0.003], [0.051, 0.006], [0.051, 0.013],
              [0.05, 0.02], stripeBottom], ivory, rows: 14)
        band([stripeBottom, [0.046, 0.03], stripeTop], "#FF7325", rows: 6)
        band([stripeTop, [0.036, 0.045], [0.025, 0.053], [0.013, 0.057], [0, 0.058]], ivory, rows: 24)
        hat.addChild(pom(radius: 0.019, "#FFF8F1", at: [-0.006, 0.071, 0], seed: 3))

        // breath: a soft puff from under the beak every couple of seconds, drifting forward
        let breath = Entity()
        breath.position = c + simd_normalize(SIMD3<Float>(0, -0.45, 1)) * (R + 0.002)
        var p = steam(rate: 70, life: 1.6, size: 0.007, alpha: 0.4)
        p.emissionDirection = [0, 0.25, 1]
        p.speed = 0.05
        p.mainEmitter.spreadingAngle = 0.35
        p.mainEmitter.acceleration = [0, 0.01, -0.01]
        p.timing = .repeating(warmUp: nil, emit: .init(duration: 0.5), idle: .init(duration: 1.6, variation: 0.3))
        breath.components.set(p)
        fig.addChild(breath)
        return e
    }

    // MARK: Hot cocoa: a red mug with gold stars, marshmallows, candy canes and steam

    static func cocoaMug() -> Entity {
        let e = Entity()
        let red = BalloonSkin.glossy(UIColor(hex: "#B92A13"))
        let deep = BalloonSkin.glossy(UIColor(hex: "#9E1F12"))
        let wall: [SIMD2<Float>] = [[0, 0], [0.028, 0], [0.041, 0.006], [0.048, 0.017],
                                    [0.05, 0.03], [0.05, 0.043], [0.05, 0.056], [0.05, 0.069],
                                    [0.05, 0.082], [0.0492, 0.0925]]
        var starry = PhysicallyBasedMaterial()
        starry.baseColor = .init(tint: UIColor(hex: "#C63216"))
        if let stars = texture("mugGold", 768, mugStars()) {
            starry.emissiveColor = .init(color: .black, texture: .init(stars))
            starry.emissiveIntensity = 2.2
        }
        starry.roughness = 0.29
        starry.clearcoat = 0.78
        starry.clearcoatRoughness = 0.19
        if let w = Craft.turned(wall, starry, at: .zero, ring: 96, steps: 4) { e.addChild(w) }
        if let r = Craft.ring(major: 0.0472, minor: 0.0023, red, at: [0, 0.0925, 0]) { e.addChild(r) }
        if let inner = Craft.turned([[0.0452, 0.0925], [0.0452, 0.076]], deep, at: .zero, ring: 72) {
            inner.model?.materials = [{ var m = deep; m.faceCulling = .none; return m }()]
            e.addChild(inner)
        }
        e.addChild(Craft.disc(radius: 0.0454, thickness: 0.002, Craft.plastic("#4A2416", roughness: 0.25, clearcoat: 0.9),
                              at: [0, 0.081, 0], axis: [0, 1, 0]))
        let handle: [SIMD3<Float>] = [[0.046, 0.08, 0], [0.062, 0.079, 0], [0.072, 0.069, 0],
                                       [0.074, 0.05, 0], [0.072, 0.032, 0], [0.062, 0.022, 0], [0.046, 0.022, 0]]
        addTube(handle, radius: 0.0052, red, to: e)

        // marshmallows heaped above the rim; they hop while it plays
        // Soft cut ends and a powdery skin, darker where the cocoa soaks in.
        let profile: [SIMD2<Float>] = [[0,-11],[8,-11],[12,-9],[13,-5],[13.2,3],
                                       [12.5,9],[10,11],[6,11.4],[0,11.5]]
        let puff = BalloonSkin.lathe(profile.map { $0 * 0.001 }, ring: 36, steps: 3)
            ?? .generateCylinder(height: 0.023, radius: 0.013)
        var mallow = PhysicallyBasedMaterial()
        mallow.baseColor = .init(tint: .white, texture: texture("powder", 256, { x, y, n in
            let v = Float(y) / Float(n)
            let grain = Float((x * 73856093 ^ y * 19349663) % 103) / 103
            let shade = min(1, v * 1.6) * (0.14 + grain * 0.14)
            return SIMD3<Float>(1, 0.975, 0.94) - SIMD3<Float>(0.32, 0.47, 0.6) * shade
        }).map { .init($0) })
        mallow.roughness = 0.86
        mallow.specular = 0.22
        var rng = BalloonSkin.Rng(s: 9)
        var spots: [SIMD3<Float>] = [[0, 0.094, 0.004]]
        for k in 0..<6 { let a = Float(k) / 6 * 2 * .pi + 0.3; spots.append([cos(a) * 0.032, 0.095, sin(a) * 0.032]) }
        spots += [[-0.015, 0.119, -0.008], [0.013, 0.113, -0.009], [0, 0.115, 0.017]]
        for p in spots {
            let m = ObjectFactory.part(puff, mallow, at: p)
            m.scale = [0.96 + rng.next() * 0.1, 0.92 + rng.next() * 0.2, 1]
            m.orientation = simd_quatf(angle: rng.next() * 6.28, axis: [0, 1, 0])
                * simd_quatf(angle: (rng.next() - 0.5) * 0.7, axis: simd_normalize([rng.next() - 0.5, 0, rng.next() - 0.5]))
            m.components.set(PulseComponent(style: .hop, rate: 5, amplitude: 0.005, phase: rng.next() * 6.28))
            e.addChild(m)
        }

        // two candy canes leaning out over the rim
        var hook: [SIMD3<Float>] = (0...4).map { [0, Float($0) * 0.021, 0] }
        for i in 1...10 {
            let t = Float.pi - Float(i) / 10 * (Float.pi * 1.12)
            hook.append([0.012 + cos(t) * 0.012, 0.084 + sin(t) * 0.012, 0])
        }
        hook.append(hook.last! + [0, -0.011, 0])
        let cane = candyStripes()
        for (p, tilt, yaw, s) in [(SIMD3<Float>(0.006, 0.056, -0.014), Float(-0.36), Float(0.35), Float(1)),
                                  (SIMD3<Float>(0.016, 0.052, 0.008), -0.38, -0.55, 0.88)] {
            let g = Entity()
            g.position = p
            g.orientation = simd_quatf(angle: yaw, axis: [0, 1, 0]) * simd_quatf(angle: tilt, axis: [0, 0, 1])
            g.scale = SIMD3(repeating: s)
            addTube(hook, radius: 0.0042, cane, to: g, cutEnds: true)
            e.addChild(g)
        }

        // steam curling up off the cocoa, always
        let steamer = Entity()
        steamer.position = [0, 0.1, 0]
        var st = steam(rate: 16, life: 2.8, size: 0.011, alpha: 0.24)
        st.emitterShape = .sphere
        st.emitterShapeSize = [0.024, 0.002, 0.024]
        steamer.components.set(st)
        e.addChild(steamer)
        return e
    }

    // MARK: Knitted tree: cable-knit tiers on a knitted pot, pom-pom baubles

    static func knitTree() -> Entity {
        let e = Entity()
        let tree = Entity()
        tree.components.set(PulseComponent(style: .dance, rate: 2.4, amplitude: 0.002))
        e.addChild(tree)
        let potProfile: [SIMD2<Float>] = [[0, 0], [0.03, 0], [0.034, 0.004], [0.035, 0.02], [0.034, 0.034],
                                          [0.025, 0.037], [0, 0.037]]
        if let m = ribbedLathe(potProfile, ribs: 40, depth: 0.015, ring: 160, steps: 3) {
            tree.addChild(ModelEntity(mesh: m, materials: [knit("#896C58", cols: 80, rows: 35)]))
        }
        let tiers: [(y: Float, r: Float, h: Float, cables: Int)] = [
            (0.025, 0.066, 0.054, 14), (0.072, 0.056, 0.049, 12),
            (0.112, 0.042, 0.045, 10), (0.148, 0.029, 0.047, 8)
        ]
        let colours = ["#DC446B", "#446783", "#F5B954"]
        for (i, t) in tiers.enumerated() {
            let tip = i == tiers.count - 1
            let profile: [SIMD2<Float>] = [
                [0, 0.08], [0.79, 0.015], [0.96, 0.06], [1, 0.19],
                [0.97, 0.36], [tip ? 0.81 : 0.86, 0.57], [tip ? 0.58 : 0.71, 0.78],
                [tip ? 0.29 : 0.53, 0.96], [0, 1]
            ]
            let points = profile.map { SIMD2<Float>($0.x * t.r, t.y + $0.y * t.h) }
            let yarn = knit("#93B76B", cols: t.cables * 10, rows: Int((2 * t.r + t.h) / 0.0026))
            if let mesh = ribbedLathe(points, ribs: t.cables, depth: 0.022, ring: t.cables * 16, steps: 4, cable: true) {
                tree.addChild(ModelEntity(mesh: mesh, materials: [yarn]))
            }
            // Stagger the baubles between two known points on the curved surface.
            let count = 9 - i * 2
            for j in 0..<count {
                let a = Float(j) * 2 * .pi / Float(count) + (tip ? 1.65 : Float(i) * 0.82 + 0.38)
                let p = points[4 + (j + i) % 2]
                let u = a * Float(t.cables) / (2 * .pi)
                let relief = cableLift(u, (j + i) % 2 == 0 ? 0.5 : 0.625) * min(0.0042, p.x * 0.13)
                let r = p.x + relief + 0.005
                let wool = knit(colours[(i + j) % 3], cols: 20, rows: 10)
                tree.addChild(ObjectFactory.part(.generateSphere(radius: 0.0065), wool,
                                                 at: [cos(a) * r, p.y, sin(a) * r]))
            }
        }
        return e
    }

    // MARK: The puffy "27" (in SnowGlobe): strokes on a 4 × 5.8 cm grid, and which runs carry snow

    static let twoPath: [SIMD2<Float>] = {
        var p: [SIMD2<Float>] = [160, 135, 110, 85, 60, 35, 10, -15, -40].map { d in
            let a = Float(d) * .pi / 180
            return [0.02 + cos(a) * 0.0165, 0.04 + sin(a) * 0.0165]
        }
        p += [[0.02, 0.019], [0.004, 0.005], [0.022, 0.003], [0.04, 0.003]]
        return p
    }()
    static let twoSnow: [ClosedRange<Int>] = [0...5, 9...10, 11...12]
    static let sevenPath: [SIMD2<Float>] = [[0, 0.055], [0.018, 0.056], [0.037, 0.055], [0.025, 0.031], [0.014, 0.003]]
    static let sevenSnow: [ClosedRange<Int>] = [0...2]

    // MARK: Finishes

    /// Thick yarn: colour with a knitted-stitch normal map, tiled `cols` round and `rows` up.
    static func knit(_ hex: String, cols: Int, rows: Int) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: UIColor(hex: hex), texture: texture("knitShade", 64, knitPixels(normal: false)).map { repeating($0) })
        m.normal = .init(texture: texture("knitNormal", 64, knitPixels(normal: true), semantic: .normal).map { repeating($0) })
        m.textureCoordinateTransform = .init(scale: [Float(cols), Float(rows)])
        m.roughness = 0.68
        m.specular = 0.62
        m.sheen = .init(tint: UIColor(hex: hex))   // a white sheen washed the yarn out to grey-white
        return m
    }

    /// Satin latex with a broad highlight and a tighter reflection along the edge.
    static func latex(_ hex: String) -> PhysicallyBasedMaterial {
        var m = Craft.plastic(hex, roughness: 0.27, clearcoat: 0.78)
        m.clearcoatRoughness = 0.16
        m.specular = 0.76
        m.emissiveColor = .init(color: UIColor(hex: hex))
        m.emissiveIntensity = 0.05
        return m
    }

    /// Settled snow: bright, soft.
    static func snowFrosting() -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: UIColor(white: 0.99, alpha: 1))
        m.roughness = 0.85
        m.sheen = .init(tint: .white)
        m.emissiveColor = .init(color: .white)
        m.emissiveIntensity = 0.08
        return m
    }

    /// Fluffy: the snowman's head, pom-poms, marshmallows.
    static func fluff(_ hex: String) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: UIColor(hex: hex))
        m.normal = .init(texture: BalloonSkin.texture(.terryNormal, .normal).map { repeating($0) })
        m.textureCoordinateTransform = .init(scale: [4, 4])
        m.roughness = 0.74
        m.sheen = .init(tint: UIColor(hex: hex))
        m.emissiveColor = .init(color: UIColor(hex: hex))
        m.emissiveIntensity = 0.1
        return m
    }

    /// Red and white diagonal stripes; the tube's uv makes them wind round the cane.
    static func candyStripes() -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: .white, texture: texture("cane", 256, { x, y, n in
            let t = Float(x + y) / Float(n)
            let phase = t - floor(t)
            let red: SIMD3<Float> = [0.82, 0.075, 0.035]
            let cream: SIMD3<Float> = [1, 0.965, 0.89]
            let stripe = min(abs(phase - 0.28) - 0.125, abs(phase - 0.54) - 0.035)
            let edge = min(1, max(0, 0.5 + stripe * 85))
            return red + (cream - red) * edge
        }).map { repeating($0) })
        m.normal = .init(texture: texture("sugarTwist", 128, { x, y, n in
            let t = Float(x + y) / Float(n) * 2 * .pi
            let slope = 0.07 * sin(t * 3) + 0.025 * sin(t * 19)
            return SIMD3<Float>(0.5 + slope, 0.5 - slope, 1)
        }, semantic: .normal).map { repeating($0) })
        m.roughness = 0.21
        m.clearcoat = 0.82
        m.clearcoatRoughness = 0.12
        return m
    }

    // MARK: Pieces

    /// A fuzzy pom-pom: a lumpy ball of fluff.
    static func pom(radius: Float, _ hex: String, at p: SIMD3<Float>, seed: UInt32) -> ModelEntity {
        let mesh = BalloonSkin.bumpyCapsule(radius: radius, length: 0.0001, bump: radius * 0.08, seed: seed)
            ?? .generateSphere(radius: radius)
        return ObjectFactory.part(mesh, fluff(hex), at: p)
    }

    /// Steam / breath: soft white wisps that widen and fade.
    static func steam(rate: Float, life: Double, size: Float, alpha: CGFloat) -> ParticleEmitterComponent {
        var p = ParticleEmitterComponent()
        p.emitterShape = .point
        p.emissionDirection = [0, 1, 0]
        p.speed = 0.03
        p.speedVariation = 0.01
        p.mainEmitter.birthRate = rate
        p.mainEmitter.lifeSpan = life
        p.mainEmitter.lifeSpanVariation = life * 0.25
        p.mainEmitter.spreadingAngle = 0.2
        p.mainEmitter.size = size
        p.mainEmitter.sizeVariation = size * 0.35
        p.mainEmitter.sizeMultiplierAtEndOfLifespan = 5
        p.mainEmitter.acceleration = [0, 0.02, 0]
        p.mainEmitter.noiseStrength = 0.025
        p.mainEmitter.noiseScale = 2
        p.mainEmitter.noiseAnimationSpeed = 0.5
        p.mainEmitter.angleVariation = .pi
        p.mainEmitter.angularSpeedVariation = 0.8
        p.mainEmitter.blendMode = .alpha
        p.mainEmitter.isLightingEnabled = false
        p.mainEmitter.color = .evolving(start: .single(UIColor(white: 1, alpha: alpha)),
                                        end: .single(UIColor(white: 1, alpha: 0)))
        return p
    }

    // Keep the joins to the round end caps smooth. Pinch three bands along each inflated stroke.
    private static func inflation(_ u: Float, _ v: Float) -> Float {
        let angle = u * 2 * Float.pi
        let band = sin(4 * .pi * v + 0.28 * sin(3 * angle))
        let crease = exp(-band * band * 35)
        let fullness = 0.067 - crease * (0.138 + 0.045 * cos(7 * angle))
        return 1 + sin(.pi * v) * fullness
    }

    /// A round tube through `points` (smoothed), with round ends. `flatten` squashes its height
    /// (snow lying on a stroke). uv: u round the tube, v along it in units of its circumference.
    static func addTube(_ points: [SIMD3<Float>], radius r: Float, _ m: PhysicallyBasedMaterial, to parent: Entity,
                        flatten: Float = 1, inflated: Bool = false, cutEnds: Bool = false) {
        guard points.count >= 2 else { return }
        var pts = [SIMD3<Float>]()
        for i in 0..<(points.count - 1) {
            let p0 = points[max(i - 1, 0)], p1 = points[i], p2 = points[i + 1], p3 = points[min(i + 2, points.count - 1)]
            let steps = inflated ? 16 : 6
            for s in 0..<steps {
                let t = Float(s) / Float(steps), t2 = t * t, t3 = t2 * t
                pts.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3))
            }
        }
        pts.append(points.last!)
        let ring = inflated ? 40 : 20
        var pos = [SIMD3<Float>](), nor = [SIMD3<Float>](), uv = [SIMD2<Float>]()
        var normal = SIMD3<Float>(0, 0, 1)
        var along: Float = 0
        let squash = SIMD3<Float>(1, flatten, 1)
        for j in 0..<pts.count {
            let tan = simd_normalize(pts[min(j + 1, pts.count - 1)] - pts[max(j - 1, 0)])
            normal = simd_normalize(normal - tan * simd_dot(normal, tan))   // carried along, never flips
            let bin = simd_cross(tan, normal)
            if j > 0 { along += simd_length(pts[j] - pts[j - 1]) }
            for k in 0...ring {
                let a = Float(k) / Float(ring) * 2 * .pi
                let n = normal * cos(a) + bin * sin(a)
                let u = Float(k) / Float(ring), v = Float(j) / Float(pts.count - 1)
                let radius = inflated ? r * inflation(u, v) : r
                pos.append(pts[j] + n * radius * squash)
                nor.append(simd_normalize(n / squash))
                uv.append([Float(k) / Float(ring), along / (2 * .pi * r)])
            }
        }
        if inflated {
            let stride = ring + 1
            for j in 1..<(pts.count - 1) {
                for k in 0...ring {
                    let i = j * stride + k
                    let across = pos[j * stride + (k + 1) % ring] - pos[j * stride + (k + ring - 1) % ring]
                    let normal = simd_cross(across, pos[i + stride] - pos[i - stride])
                    if simd_length_squared(normal) > 1e-16 && simd_dot(normal, nor[i]) > 0 {
                        nor[i] = simd_normalize(normal)
                    }
                }
            }
        }
        var idx = [UInt32]()
        let w = ring + 1
        for j in 0..<(pts.count - 1) {
            for k in 0..<ring {
                let a = UInt32(j * w + k), b = UInt32(j * w + k + 1), c = UInt32((j + 1) * w + k), d = UInt32((j + 1) * w + k + 1)
                idx += [a, b, c, b, d, c]
            }
        }
        var desc = MeshDescriptor(name: "tube")
        desc.positions = MeshBuffers.Positions(pos)
        desc.normals = MeshBuffers.Normals(nor)
        desc.textureCoordinates = MeshBuffers.TextureCoordinates(uv)
        desc.primitives = .triangles(idx)
        guard let mesh = try? MeshResource.generate(from: [desc]) else { return }
        var mat = m
        mat.faceCulling = .none
        parent.addChild(ModelEntity(mesh: mesh, materials: [mat]))
        if cutEnds {
            // End the spiral at a flat sugar cross-section instead of restarting it on a sphere.
            let sugar = Craft.plastic("#FFF3DE", roughness: 0.32)
            for i in [0, pts.count - 1] {
                let neighbour = i == 0 ? 1 : i - 1
                let axis = simd_normalize(pts[i] - pts[neighbour])
                parent.addChild(Craft.disc(radius: r, thickness: 0.0004, sugar, at: pts[i], axis: axis))
            }
            return
        }
        for end in [pts.first!, pts.last!] {
            let cap = ObjectFactory.part(.generateSphere(radius: r), m, at: end)
            cap.scale = squash
            parent.addChild(cap)
        }
    }

    // Two strands trade places, with alternating over/under crossings above the ribbed hem.
    private static func cableLift(_ u: Float, _ v: Float) -> Float {
        let x = u - floor(u) - 0.5
        let phase = v * 8 * Float.pi
        let shift = 0.17 * sin(phase)
        func strand(_ d: Float) -> Float { max(0, 1 - 52 * d * d) }
        let twist = 0.35 * cos(phase)
        let braid = max(strand(x - shift) * (1 + twist), strand(x + shift) * (1 - twist))
        return braid * min(1, max(0, (v - 0.36) * 9))
    }

    /// Like BalloonSkin.lathe, but the radius swells into `ribs` rounded ridges (knit ribs, cables).
    static func ribbedLathe(_ profile: [SIMD2<Float>], ribs: Int, depth: Float, ring: Int = 132, steps: Int = 6, cable: Bool = false) -> MeshResource? {
        var pts = [SIMD2<Float>]()
        for i in 0..<(profile.count - 1) {
            let p0 = profile[max(i - 1, 0)], p1 = profile[i], p2 = profile[i + 1], p3 = profile[min(i + 2, profile.count - 1)]
            for s in 0..<steps {
                let t = Float(s) / Float(steps), t2 = t * t, t3 = t2 * t
                pts.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3))
            }
        }
        pts.append(profile.last!)
        let rows = pts.count - 1
        // Measure the profile so stitches stay the same height over the rolled edges.
        var distance: [Float] = [0]
        for j in 1...rows { distance.append(distance[j - 1] + simd_distance(pts[j], pts[j - 1])) }
        var pos = [SIMD3<Float>](), uv = [SIMD2<Float>]()
        for j in 0...rows {
            let v = Float(j) / Float(rows)
            for k in 0...ring {
                let u = Float(k) / Float(ring), a = u * 2 * .pi
                let frequency = Float(ribs) * (cable ? 4 : 1)
                let rib = pow(0.5 + 0.5 * cos(frequency * a), 0.7)
                let lift = cable ? cableLift(u * Float(ribs), v) * min(0.0042, pts[j].x * 0.13) : 0
                let r = pts[j].x * (1 + depth * rib) + lift
                pos.append([cos(a) * r, pts[j].y, sin(a) * r])
                // Pull the stitch columns along the strand that crosses on top.
                let bend = lift * 0.85 * sin(v * 8 * .pi) * cos(v * 8 * .pi)
                uv.append([u - bend / max(0.08, pts[j].x * 2 * .pi), distance[j] / distance[rows]])
            }
        }
        let w = ring + 1
        var normals = [SIMD3<Float>]()
        for j in 0...rows {
            for k in 0...ring {
                let e = pos[j * w + min(k + 1, ring)] - pos[j * w + max(k - 1, 0)]
                let up = pos[min(j + 1, rows) * w + k] - pos[max(j - 1, 0) * w + k]
                let n = simd_cross(e, up)
                normals.append(simd_length(n) > 1e-12 ? -simd_normalize(n) : [0, 1, 0])
            }
        }
        for j in 0...rows {
            let n = simd_normalize(normals[j * w] + normals[j * w + ring])
            normals[j * w] = n; normals[j * w + ring] = n
        }
        var idx = [UInt32]()
        for j in 0..<rows {
            for k in 0..<ring {
                let a = UInt32(j * w + k), b = UInt32(j * w + k + 1), c = UInt32((j + 1) * w + k), d = UInt32((j + 1) * w + k + 1)
                idx += [a, c, b, b, c, d]
            }
        }
        var desc = MeshDescriptor(name: "ribbed")
        desc.positions = MeshBuffers.Positions(pos)
        desc.normals = MeshBuffers.Normals(normals)
        desc.textureCoordinates = MeshBuffers.TextureCoordinates(uv)
        desc.primitives = .triangles(idx)
        return try? MeshResource.generate(from: [desc])
    }

    // MARK: Textures

    /// One knitted stitch per tile: a V of two plump loops. Shade (darker between loops) or normal.
    private static func knitPixels(normal: Bool) -> (Int, Int, Int) -> SIMD3<Float> {
        func h(_ x: Float, _ y: Float) -> Float {
            let fy = y - floor(y), fx = x - floor(x)
            var best: Float = 0
            for side: Float in [-1, 1] {
                let cx = 0.5 + side * (0.075 + 0.24 * fy)
                let dx = min(abs(fx - cx), 1 - abs(fx - cx))
                let loop = exp(-dx * dx / (2 * 0.115 * 0.115)) * pow(max(sin(.pi * fy), 0), 0.6)
                let ply = cos(2 * .pi * (3 * fy + side * (fx - cx) * 4))
                best = max(best, loop * (0.92 + 0.08 * ply))
            }
            return best
        }
        return { x, y, n in
            let u = Float(x) / Float(n), v = Float(y) / Float(n), e = 1 / Float(n)
            if !normal { let s = h(u, v); return SIMD3(repeating: 0.56 + 0.44 * s) }
            let dx = h(u + e, v) - h(u - e, v), dy = h(u, v + e) - h(u, v - e)
            return simd_normalize(SIMD3<Float>(-dx * 4, dy * 4, 1)) * 0.5 + 0.5
        }
    }

    /// Five bands of gilded snowflakes. Only the flecks and the rays emit light.
    private static func mugStars() -> (Int, Int, Int) -> SIMD3<Float> {
        return { x, y, n in
            let u = Float(x) / Float(n) * 26
            let v = Float(y) / Float(n) * 9 - 2.5
            let row = v.rounded()
            guard abs(row) <= 2 else { return .zero }
            let dx = u - u.rounded(), dy = v - row
            let r = sqrt(dx * dx + dy * dy)
            let hash = UInt32(truncatingIfNeeded: x &* 73856093 ^ y &* 19349663) &* 1103515245
            let grain = Float(hash >> 24) / 255
            let small = abs(row) == 1
            let angle = atan2(dy, dx)
            let ray = abs(sin(angle * (small ? 2 : 3)))
            let width: Float = small ? 0.079 : 0.095
            let arm = max(0, 1 - r * ray / width) * max(0, 1 - r * 2.15)
            let halo = exp(-r * r * 24)
            let dust: Float = grain > 0.94 ? 0.58 : 0
            let light = min(1, (arm * 1.65 + halo * 0.6) * (0.45 + grain) + dust)
            return SIMD3<Float>(1, 0.84, 0.52) * light
        }
    }

    private static var cache: [String: TextureResource] = [:]

    static func texture(_ key: String, _ n: Int, _ pixel: (Int, Int, Int) -> SIMD3<Float>,
                        semantic: TextureResource.Semantic = .color) -> TextureResource? {
        if let t = cache[key] { return t }
        var px = [UInt8](repeating: 255, count: n * n * 4)
        for y in 0..<n {
            for x in 0..<n {
                let c = simd_clamp(pixel(x, y, n), .zero, .one), i = (y * n + x) * 4
                px[i] = UInt8(c.x * 255); px[i + 1] = UInt8(c.y * 255); px[i + 2] = UInt8(c.z * 255)
            }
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

    /// A texture that tiles (the default sampler clamps at the edge).
    static func repeating(_ t: TextureResource) -> MaterialParameters.Texture {
        let d = MTLSamplerDescriptor()
        d.sAddressMode = .repeat
        d.tAddressMode = .repeat
        d.minFilter = .linear
        d.magFilter = .linear
        d.mipFilter = .linear
        return MaterialParameters.Texture(t, sampler: .init(d))
    }
}
