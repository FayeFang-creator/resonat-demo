import RealityKit
import UIKit

/// One object, three looks from the block party (material "street" → hip-hop & rap):
///   spray    a paint-splashed spray can: red & white label, blue cap, blue drips → urban, drums
///   chain    a chunky gold link chain lying in a loose curve → trap, bass
///   boombox  a yellow cassette boombox with a carry handle → 90s sampler beats
/// No brand names or logos. Front faces +z.
@MainActor
enum StreetThings {
    static func make(style: String?) -> Entity {
        let e = Entity()
        e.name = "street"
        switch style {
        case "chain": e.addChild(chain())
        case "boombox": e.addChild(boombox())
        default: e.addChild(sprayCan())
        }
        e.components.set(PulseComponent(style: .dance, rate: 3.6, amplitude: 0.008))
        return e
    }

    private static func box(_ w: Float, _ h: Float, _ d: Float, _ r: Float, _ m: any RealityKit.Material,
                            _ p: SIMD3<Float>) -> ModelEntity {
        ObjectFactory.part(.generateBox(width: w, height: h, depth: d, cornerRadius: r), m, at: p)
    }

    // MARK: Spray can

    /// A spray can with rolled tin seams, a curved tin shoulder, valve cup, a blue actuator with a
    /// red nozzle, and wet blue paint pouring over the top and running down the label in drips
    /// that thicken as they go, the longest feeding a puddle on the table.
    private static func sprayCan() -> Entity {
        let can = Entity()
        let r: Float = 0.034
        var label = PhysicallyBasedMaterial()
        label.baseColor = .init(tint: .white, texture: BalloonSkin.texture(.sprayLabel, .color).map { .init($0) })
        label.roughness = 0.28
        label.metallic = 0.15
        label.clearcoat = 0.7
        label.clearcoatRoughness = 0.1
        let tin = Craft.metal("#D6D6D8", roughness: 0.16)
        let blue = Craft.plastic("#2F9BD6", roughness: 0.25, clearcoat: 0.8)
        let red = Craft.plastic("#E0402A", roughness: 0.3)
        let hole = Craft.rubber("#151515")

        if let body = Craft.turned([[r, 0.009], [r, 0.167]], label, at: .zero, ring: 64, steps: 1) { can.addChild(body) }
        // base: a tin band, a rolled seam, the bottom
        if let band = Craft.turned([[r * 0.985, 0.0005], [r * 0.995, 0.004], [r, 0.009]], tin, at: .zero) { can.addChild(band) }
        if let seam = Craft.ring(major: r * 0.975, minor: 0.0022, tin, at: [0, 0.0022, 0]) { can.addChild(seam) }
        can.addChild(Craft.disc(radius: r * 0.97, thickness: 0.001, tin, at: [0, 0.0006, 0], axis: [0, 1, 0]))
        // top: seam, a domed tin shoulder, the valve cup
        if let seam = Craft.ring(major: r * 0.99, minor: 0.0026, tin, at: [0, 0.168, 0]) { can.addChild(seam) }
        if let shoulder = Craft.turned([[r * 0.99, 0.167], [r * 0.93, 0.18], [r * 0.72, 0.192], [0.017, 0.198], [0.0155, 0.2]],
                                       tin, at: .zero) { can.addChild(shoulder) }
        if let cup = Craft.ring(major: 0.0145, minor: 0.0024, tin, at: [0, 0.2005, 0]) { can.addChild(cup) }
        can.addChild(Craft.disc(radius: 0.0145, thickness: 0.002, tin, at: [0, 0.2, 0], axis: [0, 1, 0]))
        // actuator with its nozzle facing front
        if let act = Craft.turned([[0.0105, 0.2], [0.0118, 0.205], [0.0118, 0.214], [0.0098, 0.219], [0.0005, 0.2205]],
                                  blue, at: .zero) { can.addChild(act) }
        can.addChild(Craft.disc(radius: 0.0036, thickness: 0.003, red, at: [0, 0.2115, 0.0112]))
        can.addChild(Craft.disc(radius: 0.0012, thickness: 0.0034, hole, at: [0, 0.2115, 0.0113]))
        // Paint pours from the nozzle, coats the shoulder and the top of the label, and runs
        // down in drips that get fatter the further they go; the longest reaches the table and
        // feeds a puddle. All of it keeps moving (DripSystem).
        let paint = Paint.wet("#2F9BD6")
        can.addChild(Craft.disc(radius: 0.005, thickness: 0.004, paint, at: [0, 0.2116, 0.0125]))
        let spill = ModelEntity(mesh: .generateSphere(radius: 0.004), materials: [paint])
        spill.position = [0, 0.207, 0.0135]
        spill.scale = [1.2, 1.6, 0.8]
        can.addChild(spill)
        can.addChild(Craft.rod([0, 0.206, 0.0135], [0, 0.199, 0.018], radius: 0.0028, paint))
        if let coat = Craft.turned([[r + 0.0009, 0.155], [r + 0.0013, 0.162], [r + 0.0014, 0.1675],
                                    [r * 0.995 + 0.001, 0.171], [r * 0.93 + 0.001, 0.1805], [r * 0.72 + 0.001, 0.1925],
                                    [0.0172, 0.1984]], paint, at: .zero) {
            can.addChild(coat)
        }
        let puddle = Entity()
        puddle.name = "puddle"
        let front = SIMD3<Float>(sin(0.3), 0, cos(0.3))
        puddle.position = front * (r + 0.014)
        for (dx, dz, size) in [(0.0, 0.0, 0.017), (0.012, 0.01, 0.01), (-0.011, 0.012, 0.008), (0.004, 0.02, 0.007)]
            as [(Float, Float, Float)] {
            let pool = ModelEntity(mesh: .generateSphere(radius: size), materials: [paint])
            pool.position = [dx, 0.0004, dz]
            pool.scale = [1.3, 0.07, 1]
            puddle.addChild(pool)
        }
        puddle.scale = [0.55, 1, 0.55]
        can.addChild(puddle)
        // (angle around the can, full length, half-width at the rim, depth, how much it widens)
        let drips: [(Float, Float, Float, Float, Float)] = [
            (0.30, 0.166, 0.0034, 0.0014, 2.6), (-0.25, 0.11, 0.003, 0.0012, 2.4), (0.85, 0.07, 0.0026, 0.0011, 2.2),
            (-0.80, 0.045, 0.0022, 0.001, 2.0), (1.50, 0.125, 0.003, 0.0013, 2.5), (2.40, 0.06, 0.0025, 0.001, 2.2),
            (3.20, 0.14, 0.003, 0.0012, 2.4), (-1.70, 0.09, 0.0028, 0.0012, 2.3), (-2.50, 0.05, 0.0022, 0.001, 2.0)]
        for (i, d) in drips.enumerated() {
            let c = DripComponent(angle: d.0, canRadius: r, thickness: d.3, top: 0.163,
                                  startLength: d.1 * 0.35, length: d.1 - 0.001,
                                  growTime: 18 + Float(i % 4) * 4, period: 2.6 + Float(i % 3) * 1.1,
                                  feedsPuddle: i == 0)
            can.addChild(Paint.drip(c, halfWidth: d.2, spread: d.4, material: paint))
        }
        return can
    }

    // MARK: Gold chain

    /// A heavy curb chain dropped in a loose loop on the table: flattened, twisted links that
    /// interlock, a lobster clasp at one end and a ring at the other.
    private static func chain() -> Entity {
        let c = Entity()
        let gold = Craft.metal("#F1C25A", roughness: 0.1)
        guard let link = BalloonSkin.torus(major: 0.0074, minor: 0.0029, around: 28, tube: 10) else { return c }
        // the curve, sampled finely, then links placed at even spacing along it
        var dense = [SIMD3<Float>]()
        // a necklace dropped on the table: a loose, slightly lopsided loop, its two ends
        // crossing near the front where the clasp lies
        for i in 0...400 {
            let t = Float(i) / 400
            let a = 0.35 + t * (2 * .pi + 0.5)
            let wobble = 1 + 0.08 * sin(a * 3 + 0.7)
            dense.append([0.095 * sin(a) * wobble, 0, 0.078 * cos(a) * wobble + 0.012 * sin(a * 2)])
        }
        var pts = [dense[0]]
        var acc: Float = 0
        let step: Float = 0.0098
        for i in 1..<dense.count {
            acc += simd_distance(dense[i], dense[i - 1])
            if acc >= step { pts.append(dense[i]); acc = 0 }
        }
        for i in 0..<pts.count {
            let next = pts[min(i + 1, pts.count - 1)], prev = pts[max(i - 1, 0)]
            let tangent = simd_normalize(next - prev)
            let along = simd_quatf(from: [1, 0, 0], to: tangent)
            let roll = simd_quatf(angle: i % 2 == 0 ? 0.55 : -0.55, axis: [1, 0, 0])
            let l = ModelEntity(mesh: link, materials: [gold])
            l.position = pts[i] + [0, 0.0036, 0]
            l.orientation = along * roll
            l.scale = [1.5, 1, 0.85]
            c.addChild(l)
        }
        // lobster clasp: a teardrop body with its lever, on a jump ring
        if let last = pts.last, let before = pts.dropLast().last {
            let dir = simd_normalize(last - before)
            if let jump = Craft.ring(major: 0.0045, minor: 0.0013, gold, at: last + dir * 0.008 + [0, 0.004, 0], axis: [0, 0, 1]) {
                jump.orientation = simd_quatf(from: [0, 1, 0], to: simd_normalize(simd_cross(dir, [0, 1, 0])))
                c.addChild(jump)
            }
            let body = ModelEntity(mesh: .generateSphere(radius: 0.0055), materials: [gold])
            body.position = last + dir * 0.018 + [0, 0.0045, 0]
            body.orientation = simd_quatf(from: [1, 0, 0], to: dir)
            body.scale = [1.9, 0.9, 0.75]
            c.addChild(body)
            c.addChild(Craft.rod(last + dir * 0.012 + [0, 0.0085, 0], last + dir * 0.022 + [0, 0.008, 0], radius: 0.0011, gold))
        }
        if let first = pts.first, let ring = Craft.ring(major: 0.0062, minor: 0.0018, gold, at: first + [-0.008, 0.002, 0]) {
            c.addChild(ring)
        }
        return c
    }

    // MARK: Boombox

    /// A yellow two-speaker cassette boombox: chrome-ringed woofers with cones, dust caps and
    /// guard bars; a cassette door with two reels behind its window; a lit tuner dial; piano keys,
    /// knurled knobs, a folded telescopic aerial, a rubber-gripped handle and little feet.
    private static func boombox() -> Entity {
        let b = Entity()
        let yellow = Craft.plastic("#F5B21A", roughness: 0.32, clearcoat: 0.6)
        let yellowDark = Craft.plastic("#E39E0C", roughness: 0.4, clearcoat: 0.3)
        let yellowLight = Craft.plastic("#FFCB45", roughness: 0.35, clearcoat: 0.5)
        let grey = Craft.plastic("#3A3D42", roughness: 0.45)
        var cone = Craft.rubber("#1A1B1E")
        cone.faceCulling = .none
        let rubber = Craft.rubber("#232427")
        let black = Craft.plastic("#121212", roughness: 0.3, clearcoat: 0.6)
        let chrome = Craft.metal("#D0D0D4", roughness: 0.1)
        let teal = Craft.plastic("#58D3C8", roughness: 0.5)
        let white = Craft.plastic("#F4F1E8", roughness: 0.5)
        let tape = Craft.plastic("#5A3A22", roughness: 0.6)
        var dial = Craft.plastic("#FFE7A0", roughness: 0.4)
        dial.emissiveColor = .init(color: UIColor(hex: "#FFC85A"))
        dial.emissiveIntensity = 0.5
        let needle = Craft.plastic("#E8401F", roughness: 0.4)
        let window = Craft.glass("#FFF1C8", opacity: 0.35)

        let w: Float = 0.32, h: Float = 0.125, d: Float = 0.08
        let front = d / 2
        b.addChild(Craft.box(w, h, d, 0.02, yellow, [0, h / 2 + 0.004, 0]))
        // darker end caps and an inset front panel line
        for x: Float in [-1, 1] {
            b.addChild(Craft.box(0.014, h + 0.002, d + 0.002, 0.012, yellowDark, [x * (w / 2 - 0.006), h / 2 + 0.004, 0]))
        }
        b.addChild(Craft.box(w - 0.04, h - 0.016, 0.003, 0.012, yellowDark, [0, h / 2 + 0.004, front]))
        b.addChild(Craft.box(w - 0.046, h - 0.022, 0.003, 0.01, yellow, [0, h / 2 + 0.004, front + 0.0012]))
        // feet
        for x: Float in [-0.12, 0.12] { for z: Float in [-0.025, 0.025] {
            b.addChild(Craft.disc(radius: 0.008, thickness: 0.006, rubber, at: [x, 0.003, z], axis: [0, 1, 0]))
        } }
        // speakers
        let sy: Float = 0.064, zf = front + 0.003
        for x: Float in [-0.098, 0.098] {
            b.addChild(Craft.disc(radius: 0.041, thickness: 0.004, rubber, at: [x, sy, zf]))
            if let trim = Craft.ring(major: 0.041, minor: 0.0032, chrome, at: [x, sy, zf + 0.002], axis: [0, 0, 1]) { b.addChild(trim) }
            if let surround = Craft.ring(major: 0.0335, minor: 0.0032, grey, at: [x, sy, zf + 0.001], axis: [0, 0, 1]) { b.addChild(surround) }
            if let c = Craft.turned([[0.031, 0], [0.024, 0.005], [0.014, 0.009], [0.0095, 0.0105]],
                                    cone, at: [x, sy, zf + 0.002], axis: [0, 0, -1]) { b.addChild(c) }
            let cap = ModelEntity(mesh: .generateSphere(radius: 0.011), materials: [chrome])
            cap.position = [x, sy, zf - 0.007]
            cap.scale = [1, 1, 0.5]
            b.addChild(cap)
            for dy: Float in [-0.016, 0.016] {
                b.addChild(Craft.box(0.088, 0.0045, 0.004, 0.002, grey, [x, sy + dy, zf + 0.007]))
            }
            b.addChild(Craft.box(0.0045, 0.08, 0.004, 0.002, grey, [x, sy, zf + 0.006]))
        }
        // cassette door: window onto two reels and the tape, label and eject below
        let cy: Float = 0.058
        b.addChild(Craft.box(0.086, 0.074, 0.006, 0.006, yellowLight, [0, cy, front + 0.002]))
        b.addChild(Craft.box(0.064, 0.03, 0.002, 0.004, black, [0, cy + 0.012, front + 0.004]))
        b.addChild(Craft.box(0.03, 0.012, 0.001, 0.001, tape, [0, cy + 0.012, front + 0.0052]))
        for x: Float in [-0.017, 0.017] {
            if let reel = Craft.ring(major: 0.0075, minor: 0.0018, white, at: [x, cy + 0.012, front + 0.0055], axis: [0, 0, 1]) {
                b.addChild(reel)
            }
            for k in 0..<3 {
                let a = Float(k) * 2 * .pi / 3
                b.addChild(Craft.rod([x, cy + 0.012, front + 0.0055],
                                     [x + cos(a) * 0.006, cy + 0.012 + sin(a) * 0.006, front + 0.0055], radius: 0.0008, white))
            }
        }
        b.addChild(Craft.box(0.066, 0.032, 0.002, 0.005, window, [0, cy + 0.012, front + 0.0065]))
        b.addChild(Craft.box(0.058, 0.011, 0.002, 0.002, teal, [0, cy - 0.016, front + 0.0055]))
        // tuner dial across the top of the front, lit, with ticks and a red needle
        let ty: Float = h - 0.006
        b.addChild(Craft.box(0.15, 0.014, 0.003, 0.004, black, [0, ty, front + 0.002]))
        b.addChild(Craft.box(0.142, 0.009, 0.002, 0.003, dial, [0, ty, front + 0.0035]))
        for k in 0..<15 {
            b.addChild(Craft.box(0.0007, k % 2 == 0 ? 0.005 : 0.003, 0.001, 0.0002, black,
                                 [-0.063 + Float(k) * 0.009, ty + 0.001, front + 0.0045]))
        }
        b.addChild(Craft.box(0.0012, 0.011, 0.001, 0.0003, needle, [0.018, ty, front + 0.005]))
        // top: piano keys, two knurled knobs, a big tuning knob
        let top = h + 0.004
        b.addChild(Craft.box(0.112, 0.006, 0.032, 0.003, black, [-0.005, top + 0.001, 0.008]))
        let keyColours = ["#2A2A2A", "#2A2A2A", "#2A2A2A", "#C23B3B", "#3B8F4F", "#3B5BC2"]
        for (i, hex) in keyColours.enumerated() {
            let key = Craft.box(0.013, 0.008, 0.024, 0.0025, Craft.plastic(hex, roughness: 0.3, clearcoat: 0.6),
                                [-0.045 + Float(i) * 0.016, top + 0.006, 0.012])
            key.orientation = simd_quatf(angle: 0.12, axis: [1, 0, 0])
            b.addChild(key)
        }
        for x: Float in [-0.13, -0.106] {
            b.addChild(Craft.disc(radius: 0.0085, thickness: 0.011, chrome, at: [x, top + 0.005, 0.016], axis: [0, 1, 0]))
            b.addChild(Craft.disc(radius: 0.0065, thickness: 0.0115, black, at: [x, top + 0.0052, 0.016], axis: [0, 1, 0]))
            b.addChild(Craft.box(0.0015, 0.002, 0.005, 0.0005, chrome, [x, top + 0.011, 0.019]))
        }
        b.addChild(Craft.disc(radius: 0.017, thickness: 0.01, yellowDark, at: [0.112, top + 0.004, 0.012], axis: [0, 1, 0]))
        if let grip = Craft.ring(major: 0.0168, minor: 0.0016, chrome, at: [0.112, top + 0.009, 0.012]) { b.addChild(grip) }
        // folded telescopic aerial along the back edge
        let base = SIMD3<Float>(0.135, top + 0.006, -0.03)
        b.addChild(Craft.disc(radius: 0.006, thickness: 0.006, black, at: base - [0, 0.003, 0], axis: [0, 1, 0]))
        let dir = simd_normalize(SIMD3<Float>(-1, 0.04, 0.02))
        var p0 = base
        for (len, rad) in [(0.09, 0.0028), (0.08, 0.0021), (0.07, 0.0015)] as [(Float, Float)] {
            let p1 = p0 + dir * len
            b.addChild(Craft.rod(p0, p1, radius: rad, chrome))
            p0 = p1
        }
        let tip = ModelEntity(mesh: .generateSphere(radius: 0.0035), materials: [chrome])
        tip.position = p0
        b.addChild(tip)
        // handle: two posts and a bar with a rubber grip
        let hy = top + 0.06
        for x: Float in [-0.13, 0.13] {
            b.addChild(Craft.box(0.012, 0.064, 0.014, 0.005, yellow, [x, top + 0.03, -0.008]))
        }
        b.addChild(Craft.rod([-0.13, hy, -0.008], [0.13, hy, -0.008], radius: 0.0065, yellow))
        b.addChild(Craft.rod([-0.06, hy, -0.008], [0.06, hy, -0.008], radius: 0.0085, rubber))
        return b
    }
}
