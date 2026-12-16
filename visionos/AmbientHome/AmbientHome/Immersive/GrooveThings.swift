import RealityKit
import UIKit

/// One object, three looks from a Saturday night out (all "glossy vinyl" → R&B, funk & soul):
///   skates   holographic roller skates with clear orange wheels → disco, dance, bass
///   glasses  sunglasses with four overlapping coloured lenses → soul, R&B, slower
///   flares   rainbow-striped bell-bottoms → 70s funk, brass
/// Each stands on the coffee table and faces +z (toward the room).
@MainActor
enum GrooveThings {
    static func make(style: String?) -> Entity {
        let e = Entity()
        e.name = "groove"
        switch style {
        case "glasses": e.addChild(glasses())
        case "flares": return flares()
        default: e.addChild(skates())
        }
        e.components.set(PulseComponent(style: .dance, rate: 3.2, amplitude: 0.01))
        return e
    }

    // MARK: Roller skates

    /// Horizontal sections in mm [back, height, front, half width]. The same last
    /// locates the welts and eyelets so they follow the arch as the toe rounds off.
    private static func bootSurface(_ row: SIMD4<Float>, _ a: Float) -> SIMD3<Float> {
        let c = cos(a), s = sin(a)
        let z = (row.x + row.z) * 0.5 + (row.z - row.x) * 0.5 * c
        let toe = max(0, min(1, (row.z - 25) / 65))
        let x = -row.w * s * (1 + 0.56 * toe * c * c)
        let arch = max(0, min(1, (39 - z) / 75))
        let rise = 22 * arch * arch * (3 - 2 * arch)
        let collar = max(0, min(1, (row.y - 164) / 32))
        let y = row.y + rise * max(0, min(1, (155 - row.y) / 90)) + collar * c * 8
        return SIMD3(x,y,z) * 0.001
    }

    private static func skates() -> Entity {
        let pair = Entity(), s = Entity()
        let foil = WinterScenes.texture("skateFoil", 512, { x,y,n in
            let a = Float(x) * 2 * .pi / Float(n)
            let v = Float(y) / Float(n)
            let sheen = sin(4 * a + 3 * sin(5 * v + a))
            let pink = max(0, -sheen), cyan = max(0, sheen)
            let grain = 0.035 * sin(Float(x * 13 + y * 17) * 87.37)
            let colour = SIMD3<Float>(0.53 + 0.4 * pink - 0.26 * cyan, 0.46 + 0.39 * cyan, 0.99)
            return colour + SIMD3(repeating: grain)
        })
        var leather = Craft.plastic("#FFFFFF", roughness: 0.27, clearcoat: 0.82)
        leather.baseColor = .init(tint: .white, texture: foil.map { .init($0) })
        leather.metallic = 0.38
        leather.clearcoatRoughness = 0.13
        let binding = Craft.metal("#BBAAFF", roughness: 0.26)
        let lining = Craft.rubber("#281B4C")
        let sole = Craft.plastic("#492451", roughness: 0.42)
        let chrome = Craft.metal("#D9D7EE", roughness: 0.15)
        let cushion = Craft.plastic("#FF7FB0", roughness: 0.4)
        let stop = Craft.plastic("#7843DD", roughness: 0.34)
        let lace = Craft.plastic("#C7AEFF", roughness: 0.65, clearcoat: 0.08)
        let wheel = Craft.glass("#FF9063", opacity: 0.66, glow: 0.32)

        func shell(_ rows: [SIMD4<Float>], _ material: PhysicallyBasedMaterial) {
            if let mesh = BalloonSkin.sweep(rows, steps: 4, surface: bootSurface) {
                s.addChild(ModelEntity(mesh: mesh, materials: [material]))
            }
        }
        let upper: [SIMD4<Float>] = [
            [-70,54,104,34],[-71,65,105,35],[-71,76,101,35],[-70,84,92,34],
            [-70,90,79,34],[-69,96,65,34],[-68,103,51,33],[-68,111,39,33],
            [-67,121,29,32],[-67,133,21,32],[-67,147,16,32],[-67,162,13,32],
            [-68,177,12,33],[-69,192,12,34],[-69,196,12,34]]
        shell(upper, leather)
        shell([[-69,195,12,34],[-70,198,13,35],[-68,200,11,33],[-65,198,8,30]], binding)
        shell([[-65,198,8,30],[-64,185,7,29],[-62,166,5,27],[-29,163,-28,0.5]], lining)
        shell([[17,47,18,0.5],[-28,47,67,22],[-60,47,95,31],[-68,47,103,34],[-71,49,106,36],[-71,55,106,36],[-70,56,104,34]], sole)
        shell([[-71,51,106,36],[-71.6,52,106.6,36.6],[-71,53,106,36]], binding)
        s.addChild(Craft.box(0.059,0.024,0.046,0.008,sole,[0,0.058,-0.043]))
        for i in 0..<5 {
            s.addChild(Craft.box(0.0595,0.0012,0.038,0.00055,lining,[0,0.051 + Float(i)*0.0035,-0.043]))
        }
        s.addChild(Craft.box(0.048, 0.005, 0.15, 0.002, chrome, [0, 0.045, 0.02]))

        // Raised tongue, rolled edges, and crossed laces arcing over the instep.
        let tongue = Craft.plastic("#8251BD", roughness: 0.39, clearcoat: 0.45)
        // The narrow tongue curves back at the sides, under the metal eyelets.
        let tongueRows: [SIMD4<Float>] = [[0,131,12,2],[0,149,14,3],[0,180,14,3],
                                          [0,205,15,3],[0,211,13,3],[0,213,0.3,0.2]]
        if let mesh = BalloonSkin.sweep(tongueRows, ring: 32, steps: 4, surface: { r, angle in
            let x = cos(angle) * r.z
            let z = 14 + sin(angle) * r.w - x*x*0.032 + max(0, r.y - 190) * 0.15
            return SIMD3(x,r.y,z) * 0.001
        }) {
            s.addChild(ModelEntity(mesh: mesh, materials: [tongue]))
        }
        for side: Float in [-1,1] {
            let seam = upper.dropFirst(3).map { bootSurface($0, -side * 0.76) }
            WinterScenes.addTube(seam, radius: 0.00085, binding, to: s)
            for i in 4...13 {
                let row = upper[i]
                let angle = -side * 0.49
                let p = bootSurface(row, angle)
                let tangent = bootSurface(row, angle - 0.01) - bootSurface(row, angle + 0.01)
                let up = bootSurface(upper[i+1],angle) - bootSurface(upper[i-1],angle)
                let normal = simd_normalize(simd_cross(tangent, up))
                let hole = p + normal * 0.001
                s.addChild(Craft.disc(radius: 0.003, thickness: 0.001, lining, at: hole, axis: normal))
                if let ring = Craft.ring(major: 0.0033, minor: 0.0008, chrome, at: hole, axis: normal) {
                    s.addChild(ring)
                }
                let end = i == 13 ? SIMD3<Float>(0,0.195,0.029) : bootSurface(upper[i+1], -angle)
                let mid = bootSurface((row + upper[i+1]) * 0.5, 0)
                let lift: Float = (i >= 10 ? 0.009 : 0.004) + side * 0.0016
                let peak = mid + SIMD3<Float>(0, max(0,normal.y) * lift, lift)
                WinterScenes.addTube([hole, peak, end], radius: 0.0022, lace, to: s)
            }
            let knot = SIMD3<Float>(0,0.195,0.029)
            let loop: [SIMD3<Float>] = [knot,[side*0.026,0.201,0.035],[side*0.042,0.184,0.039],
                                         [side*0.034,0.179,0.042],knot,[side*0.018,0.18,0.046],
                                         [side*0.023,0.145 + side*0.008,0.043]]
            WinterScenes.addTube(loop, radius: 0.0019, lace, to: s)
        }
        // two trucks: hanger, pink cushions, angled kingpin, axle; rounded wheels on hubs
        for z: Float in [-0.032, 0.075] {
            s.addChild(Craft.box(0.048, 0.016, 0.018, 0.006, chrome, [0, 0.028, z]))
            s.addChild(Craft.disc(radius: 0.007, thickness: 0.009, cushion, at: [0, 0.039, z], axis: [0, 1, 0]))
            s.addChild(Craft.rod([0, 0.043, z - 0.006], [0, 0.026, z + 0.006], radius: 0.0018, chrome))
            s.addChild(Craft.rod([-0.054, 0.022, z], [0.054, 0.022, z], radius: 0.0035, chrome))
            for x: Float in [-0.042, 0.042] {
                if let w = Craft.turned([[0.009, -0.0092], [0.016, -0.0095], [0.0198, -0.0066], [0.022, 0],
                                         [0.0198, 0.0066], [0.016, 0.0095], [0.009, 0.0092]],
                                        wheel, at: [x, 0.022, z], axis: [1, 0, 0]) {
                    w.name = "spinner"
                    s.addChild(w)
                }
                s.addChild(Craft.disc(radius: 0.0095, thickness: 0.0186, chrome, at: [x, 0.022, z], axis: [1, 0, 0]))
                let face: Float = x < 0 ? -0.0097 : 0.0097
                for radius: Float in [0.010,0.013,0.016] {
                    if let ridge = Craft.ring(major: radius, minor: 0.0006, binding,
                                              at: [x + face, 0.022, z], axis: [1,0,0]) {
                        s.addChild(ridge)
                    }
                }
                s.addChild(Craft.disc(radius: 0.004, thickness: 0.0194, sole, at: [x, 0.022, z], axis: [1, 0, 0]))
            }
        }
        // toe stop on a short chrome stem
        s.addChild(Craft.rod([0, 0.045, 0.088], [0, 0.024, 0.107], radius: 0.0035, chrome))
        if let t = Craft.turned([[0.0005, 0], [0.017, 0.001], [0.0175, 0.003], [0.0145, 0.016], [0.006, 0.017]],
                                stop, at: [0, 0.009, 0.112], axis: [0, 1, -0.35]) {
            s.addChild(t)
        }
        let other = s.clone(recursive: true)
        s.position = [-0.059,0,-0.009]
        other.position = [0.059,0,0.009]
        s.orientation = simd_quatf(angle: 0.045, axis: [0,1,0])
        other.orientation = simd_quatf(angle: -0.04, axis: [0,1,0])
        pair.addChild(s)
        pair.addChild(other)
        Craft.light(pair, exposure: 2.45)
        return pair
    }

    // MARK: Sunglasses

    /// Four overlapping round lenses on a gentle wrap, each in a thin gold rim, a brow bar across
    /// the top, nose pads, hinges, and temples that splay back and bend down at the ears.
    private static func glasses() -> Entity {
        let g = Entity()
        let colours = ["#E8261F", "#1E7FE0", "#1FA33A", "#F5A50F"]
        let r: Float = 0.027, y: Float = 0.036
        let gold = Craft.metal("#E2B24F", roughness: 0.14)
        let tipping = Craft.plastic("#2A2522", roughness: 0.3, clearcoat: 0.8)
        let pad = Craft.glass("#FFFFFF", opacity: 0.5)
        var centres = [SIMD3<Float>]()
        for (i, hex) in colours.enumerated() {
            let x = -0.066 + Float(i) * 0.044
            let z = -2.2 * x * x + 0.0012 * Float(i)          // a slight wrap; later lenses sit in front
            let c = SIMD3<Float>(x, y, z)
            centres.append(c)
            let facing = simd_normalize(SIMD3<Float>(x * 1.6, 0, 1))
            g.addChild(Craft.disc(radius: r, thickness: 0.0018, Craft.glass(hex, opacity: 0.7, glow: 0.18), at: c, axis: facing))
            if let rim = Craft.ring(major: r, minor: 0.0017, gold, at: c, axis: facing) { g.addChild(rim) }
        }
        // brow bar along the tops
        for i in 0..<(centres.count - 1) {
            g.addChild(Craft.rod(centres[i] + [0, r * 0.93, 0.001], centres[i + 1] + [0, r * 0.93, 0.001], radius: 0.0015, gold))
        }
        // nose pads behind the middle pair
        for x: Float in [-0.012, 0.012] {
            let p = ModelEntity(mesh: .generateSphere(radius: 0.005), materials: [pad])
            p.position = [x, y - 0.012, -0.01]
            p.scale = [0.6, 1, 0.4]
            g.addChild(p)
            g.addChild(Craft.rod([x * 0.6, y - 0.004, -0.002], [x, y - 0.01, -0.009], radius: 0.0009, gold))
        }
        // hinges and temples
        for side: Float in [-1, 1] {
            let outer = (side < 0 ? centres.first! : centres.last!) + [side * r, 0.006, 0]
            g.addChild(Craft.box(0.006, 0.007, 0.008, 0.002, gold, outer + [side * 0.002, 0, -0.003]))
            let hinge = outer + [side * 0.004, 0, -0.007]
            let ear = SIMD3<Float>(side * 0.102, y + 0.008, -0.1)
            g.addChild(Craft.rod(hinge, ear, radius: 0.0016, gold))
            g.addChild(Craft.rod(ear, SIMD3<Float>(side * 0.104, y - 0.004, -0.114), radius: 0.0026, tipping))
            g.addChild(Craft.rod(SIMD3<Float>(side * 0.104, y - 0.004, -0.114), SIMD3<Float>(side * 0.104, 0.006, -0.126),
                                 radius: 0.0026, tipping))
        }
        return g
    }

    // MARK: Flares

    /// One pair of trousers standing up: a seat that joins both legs, legs that slim to the knee
    /// and flare wide at the hem, a denim waistband with belt loops and a gold button.
    private static func flares() -> Entity {
        let f = Entity()
        var cloth = PhysicallyBasedMaterial()
        cloth.baseColor = .init(tint: .white, texture: BalloonSkin.texture(.stripes, .color).map { .init($0) })
        cloth.roughness = 0.85
        cloth.sheen = .init(tint: UIColor(white: 0.45, alpha: 1))
        cloth.faceCulling = .none   // open hems show the inside, not a hole
        let denim = SimpleMaterial(color: UIColor(hex: "#3C5BA8"), roughness: 0.8, isMetallic: false)
        let inside = SimpleMaterial(color: UIColor(hex: "#1D2A52"), roughness: 0.9, isMetallic: false)
        let white = SimpleMaterial(color: UIColor(hex: "#F2EFE6"), roughness: 0.8, isMetallic: false)
        let gold = ObjectFactory.metal(UIColor(hex: "#D9A93A"), roughness: 0.25)

        let trousers = Entity()
        trousers.name = PulseComponent.beatTarget
        trousers.addChild(f)
        if let fabric = try? FlareMesh(), let mesh = try? MeshResource(from: fabric.mesh) {
            fabric.belt = f
            trousers.addChild(ModelEntity(mesh: mesh, materials: [cloth]))
            var pulse = PulseComponent(style: .flares)
            pulse.cloth = fabric
            trousers.components.set(pulse)
        }
        Craft.light(trousers, exposure: 2.7)
        // waistband, its dark opening, belt loops, button
        let bandKeys: [SIMD4<Float>] = [[0, 0.368, 0.052, 0.034], [0, 0.39, 0.052, 0.034]]
        if let band = BalloonSkin.sweep(bandKeys, steps: 2) { f.addChild(ObjectFactory.part(band, denim, at: .zero)) }
        let top = ObjectFactory.part(.generateCylinder(height: 0.002, radius: 1), inside, at: [0, 0.388, 0])
        top.scale = [0.051, 1, 0.033]
        f.addChild(top)
        for x: Float in [-0.039, 0.039] {
            f.addChild(ObjectFactory.part(.generateBox(width: 0.006, height: 0.02, depth: 0.003, cornerRadius: 0.001),
                                          white, at: [x, 0.38, 0.034 * (1 - (x * x) / (0.052 * 0.052)).squareRoot() + 0.002]))
        }
        f.addChild(ObjectFactory.part(.generateSphere(radius: 0.0045), gold, at: [0, 0.379, 0.035]))
        for height: Float in [0.37, 0.388] {
            if let seam = Craft.ring(major: 0.052, minor: 0.0007, denim, at: [0, height, 0]) {
                seam.scale.z = 0.66
                f.addChild(seam)
            }
        }
        for x: Float in [-0.038, 0.038] {
            f.addChild(Craft.disc(radius: 0.002, thickness: 0.0015, gold, at: [x, 0.37, 0.025]))
        }
        return trousers
    }
}
