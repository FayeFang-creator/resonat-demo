import Foundation
import RealityKit
import UIKit

/// Builds the home's objects and furniture.
///
/// Rule: an object's MATERIAL names its music family (enamel metal = jazz, wood = folk …), so the
/// placeholders below are coloured and finished by material first. Each also has one "state"
/// part that comes alive while it plays (bubbles, bloom, hop, spin, glow).
///
/// Asset pipeline hook: drop `<shape>.usdz` (Blender / Object Capture / image-to-3D) into the
/// Models3D folder and it replaces the procedural placeholder, scaled to the placeholder's height
/// and set on the surface. Name a child "spinner" to have it rotate while the object is playing.
@MainActor
enum ObjectFactory {
    /// Placeholder height per shape, also the target height for imported USDZ.
    static let heights: [String: Float] = [
        "moka_pot": 0.24, "vase": 0.55, "chess": 0.065, "snow_globe": 0.2, "snowman": 0.082,
        "plush": 0.30, "balloon_dog": 0.30, "groove": 0.2, "gummy_jar": 0.16,
    ]

    /// Every shape the app can build. Anything else from the server is left out.
    static let shapes: Set<String> = ["moka_pot", "vase", "chess", "snow_globe", "plush", "gummy_jar",
                                      "street", "groove", "balloon_dog"]

    /// Objects you can pick up with your hand (and shake).
    static let holdable: Set<String> = ["snow_globe"]

    static func makeObject(_ obj: HomeObject, room: Room, variant: ObjectVariant? = nil) async -> Entity {
        let root = Entity()
        root.name = obj.id
        root.position = obj.positionVector
        root.addChild(await makeBody(obj, variant: variant))
        // Tap + gaze highlight on the whole object
        root.components.set(InputTargetComponent())
        root.components.set(HoverEffectComponent())
        root.components.set(AmbientObjectComponent(roomID: room.id, objectID: obj.id))
        root.generateCollisionShapes(recursive: true)
        return root
    }

    /// Swaps the object's look in place (same spot, same anchor, same music).
    static func restyle(_ root: Entity, _ obj: HomeObject, variant: ObjectVariant?) async {
        let body = await makeBody(obj, variant: variant)
        // the old body and any petals it shed make way for the new bouquet
        root.children.filter { ["body", "falling", "fallen"].contains($0.name) }.forEach { $0.removeFromParent() }
        root.addChild(body)
        root.components.remove(CollisionComponent.self)
        root.generateCollisionShapes(recursive: true)
    }

    private static func makeBody(_ obj: HomeObject, variant: ObjectVariant?) async -> Entity {
        let holder = Entity()
        holder.name = "body"
        let body: Entity
        if let imported = await styleModel(obj.shape, variant: variant, height: heights[obj.shape]) {
            body = imported
            animateNamedParts(body)
            if obj.shape == "vase" {
                Petals.refine(body)
                body.components.set(PulseComponent(style: .wilt, rate: 4))
            }
        } else {
            body = procedural(shape: obj.shape, style: variant?.id)
        }
        // The snow globe is built in code; only the snowman inside comes from a model.
        if let snowman = body.findEntity(named: "snowman"), let model = await importedModel("snowman", height: heights["snowman"]) {
            snowman.children.removeAll()
            snowman.addChild(model)
        }
        if let variant, let tint = variant.tint { body.tint(parts: variant.parts, with: tint) }
        holder.addChild(body)
        // Coffee steam rises from the spout (marked "spout" in moka_pot.usdz)
        if obj.shape == "moka_pot", let spout = body.findEntity(named: "spout") {
            holder.addChild(mokaBubbles(at: spout.position(relativeTo: holder)))
        }
        castShadows(body)
        return holder
    }

    static func makeFurniture(for room: Room) -> Entity {
        let e = Entity()
        let wood = solid(UIColor(hex: "#B98A5E")), paper = solid(UIColor(hex: "#E5E1D6")), ink = solid(UIColor(hex: "#2A2623"))
        switch room.id {
        case "kitchen":
            e.addChild(part(.generateBox(width: 1.2, height: 0.88, depth: 0.6, cornerRadius: 0.02), paper, at: [0, 0.44, 0]))
            e.addChild(part(.generateBox(width: 1.24, height: 0.02, depth: 0.64), ink, at: [0, 0.89, 0]))
        case "living_room":
            // coffee table for the chess set, sideboard for the snow globe
            e.addChild(part(.generateBox(width: 0.8, height: 0.04, depth: 0.5, cornerRadius: 0.01), wood, at: [0.05, 0.43, 0.1]))
            for x: Float in [-0.3, 0.4] {
                for z: Float in [-0.1, 0.3] {
                    e.addChild(part(.generateCylinder(height: 0.41, radius: 0.015), ink, at: [x, 0.205, z]))
                }
            }
            e.addChild(part(.generateBox(width: 0.9, height: 0.6, depth: 0.4, cornerRadius: 0.02), wood, at: [-0.7, 0.3, -0.05]))
        default:
            break
        }
        castShadows(e)
        return e
    }

    // MARK: Import

    /// Models made in Blender (blender/build_models.py) name their moving parts; give each its state.
    private static func animateNamedParts(_ root: Entity) {
        func walk(_ e: Entity) {
            let n = e.name.lowercased()
            if n == "dial" || n == "spinner" {
                e.components.set(PulseComponent(style: .spin, rate: 1.2))
            } else if n == "wave" {
                // the monster waves hello; the pup wags
                e.components.set(PulseComponent(style: .sway, rate: 3.2, amplitude: 0.22))
            } else if n == "tail" {
                e.components.set(PulseComponent(style: .sway, rate: 7, amplitude: 0.25))
            } else if n.hasPrefix("tulip_") || n.hasPrefix("flower_") {
                let seed = n.unicodeScalars.reduce(0) { $0 &* 31 &+ Int($1.value) }
                e.components.set(PulseComponent(style: .sway, rate: 1.1 + Float(abs(seed) % 50) / 100,
                                                amplitude: 0.045, phase: Float(abs(seed) % 628) / 100))
            } else if n == "plush" {
                e.components.set(PulseComponent(style: .dance, rate: 2, amplitude: 0.004))
            } else if n == "snowman" {
                e.components.set(PulseComponent(style: .dance, rate: 4, amplitude: 0.006))
            } else if n.hasPrefix("piece_") {
                // Chess pieces hop ~1.8 cm straight up in the room (the hop works in world space).
                let seed = n.unicodeScalars.reduce(0) { $0 &* 31 &+ Int($1.value) }
                e.components.set(PulseComponent(style: .hop, rate: 5, amplitude: 0.018,
                                                phase: Float(abs(seed) % 628) / 100))
            }
            for c in e.children { walk(c) }
        }
        walk(root)
    }

    /// Room and thumbnail must select the same geometry before falling back to a placeholder.
    static func styleModel(_ shape: String, variant: ObjectVariant?, height: Float?) async -> Entity? {
        if shape == "plush", let id = variant?.id, id == "plush_moss" || id == "plush_pebble" {
            return shared(id) { OddPair.make(moss: id == "plush_moss") }
        }
        if shape == "moka_pot", let id = variant?.id, id == "red" || id == "teal" {
            return shared("moka/\(id)") { MokaPot.make(red: id == "red") }
        }
        return await importedModel(variant?.model ?? shape, height: height)
    }

    // MARK: Shared models
    //
    // Every model is loaded or built once and then cloned. A clone shares its meshes and textures
    // with the original, so the room, the window's stamps, the object page and the style rows all
    // draw from one copy. (Before, each view loaded its own: the 2K textures and meshes piled up
    // in the system render server until it hit its memory limit and took the app down with it.)

    private static var loads: [String: Task<Entity?, Never>] = [:]
    private static var built: [String: Entity] = [:]

    /// A fresh copy of the model in `file`.usdz, loaded from disk only the first time.
    private static func loaded(_ file: String) async -> Entity? {
        let task = loads[file] ?? Task { @MainActor in
            guard let url = Bundle.main.url(forResource: file, withExtension: "usdz") else { return nil }
            return try? await Entity(contentsOf: url)
        }
        loads[file] = task
        return await task.value?.clone(recursive: true)
    }

    /// A fresh copy of a code-built model, built only the first time.
    static func shared(_ key: String, _ build: () -> Entity) -> Entity {
        if let template = built[key] { return template.clone(recursive: true) }
        let template = build()
        built[key] = template
        return template.clone(recursive: true)
    }

    static func importedModel(_ file: String, height: Float?) async -> Entity? {
        guard let model = await loaded(file) else { return nil }
        let bounds = model.visualBounds(relativeTo: nil)
        let target = height ?? 0.25
        if bounds.extents.y > 0 {
            model.scale *= target / bounds.extents.y
        }
        let scaled = model.visualBounds(relativeTo: nil)
        model.position -= [scaled.center.x, scaled.min.y, scaled.center.z]
        return model
    }

    /// Steam curling up from the spout while the pot plays (placeholder or imported model):
    /// soft wisps that widen, drift in the air and fade, like a real moka coming to the boil.
    private static func mokaBubbles(at spout: SIMD3<Float>) -> Entity {
        let steam = Entity()
        steam.position = spout
        steam.components.set(PulseComponent(style: .show))   // only while it plays
        var p = ParticleEmitterComponent()
        p.emitterShape = .point
        p.emissionDirection = [0, 1, 0]
        p.speed = 0.045
        p.speedVariation = 0.015
        p.mainEmitter.birthRate = 45
        p.mainEmitter.lifeSpan = 2.4
        p.mainEmitter.lifeSpanVariation = 0.6
        p.mainEmitter.spreadingAngle = 0.18
        p.mainEmitter.size = 0.010
        p.mainEmitter.sizeVariation = 0.004
        p.mainEmitter.sizeMultiplierAtEndOfLifespan = 6
        p.mainEmitter.acceleration = [0, 0.025, 0]
        p.mainEmitter.noiseStrength = 0.03
        p.mainEmitter.noiseScale = 2
        p.mainEmitter.noiseAnimationSpeed = 0.6
        p.mainEmitter.angleVariation = .pi
        p.mainEmitter.angularSpeedVariation = 0.8
        p.mainEmitter.blendMode = .alpha
        p.mainEmitter.isLightingEnabled = false
        p.mainEmitter.color = .evolving(start: .single(UIColor(white: 1, alpha: 0.30)),
                                        end: .single(UIColor(white: 1, alpha: 0)))
        steam.components.set(p)
        return steam
    }

    // MARK: Procedural placeholders, finished by material

    static func procedural(shape: String, style: String? = nil) -> Entity {
        shared("\(shape)/\(style ?? "-")") { build(shape: shape, style: style) }
    }

    private static func build(shape: String, style: String?) -> Entity {
        let e = Entity()
        switch shape {
        case "moka_pot": // aluminium → jazz; bubbles = energy
            let brass = SimpleMaterial(color: UIColor(hex: "#B8BBBE"), roughness: 0.32, isMetallic: true), ink = solid(UIColor(hex: "#2A2623"))
            e.addChild(part(.generateCylinder(height: 0.09, radius: 0.045), brass, at: [0, 0.045, 0]))
            e.addChild(part(.generateCylinder(height: 0.015, radius: 0.03), brass, at: [0, 0.097, 0]))
            e.addChild(part(.generateCylinder(height: 0.09, radius: 0.042), brass, at: [0, 0.15, 0]))
            e.addChild(part(.generateCone(height: 0.035, radius: 0.042), brass, at: [0, 0.212, 0]))
            e.addChild(part(.generateSphere(radius: 0.011), ink, at: [0, 0.232, 0]))
            e.addChild(part(.generateBox(width: 0.015, height: 0.09, depth: 0.022, cornerRadius: 0.005), ink, at: [-0.062, 0.15, 0]))
            e.addChild(part(.generateBox(width: 0.03, height: 0.012, depth: 0.012), brass, at: [0.05, 0.19, 0]))
            e.addChild(mokaBubbles(at: [0.05, 0.2, 0]))

        case "vase": // porcelain → classical; the flower opens while it plays
            let porcelain = glossy(UIColor(hex: "#F7F5F0")), blue = glossy(UIColor(hex: "#2C5BC7"))
            let belly = part(.generateSphere(radius: 0.07), porcelain, at: [0, 0.09, 0])
            belly.scale = [1, 1.3, 1]
            e.addChild(belly)
            e.addChild(part(.generateCylinder(height: 0.012, radius: 0.0712), blue, at: [0, 0.09, 0]))
            e.addChild(part(.generateCylinder(height: 0.07, radius: 0.03), porcelain, at: [0, 0.2, 0]))
            e.addChild(part(.generateCylinder(height: 0.01, radius: 0.037), blue, at: [0, 0.236, 0]))
            // a face
            let ink = solid(UIColor(hex: "#1B1B1B"))
            for x: Float in [-0.022, 0.022] {
                e.addChild(part(.generateSphere(radius: 0.0065), ink, at: [x, 0.125, 0.063]))
            }
            for (i, x) in [-0.016, -0.008, 0, 0.008, 0.016].enumerated() {
                let dy: Float = [0.006, 0.002, 0, 0.002, 0.006][i]
                e.addChild(part(.generateSphere(radius: 0.0035), ink, at: [Float(x), 0.108 + dy, 0.068]))
            }
            // flower
            e.addChild(part(.generateCylinder(height: 0.14, radius: 0.003), solid(UIColor(hex: "#189A4C")), at: [0, 0.31, 0]))
            let flower = Entity()
            flower.position = [0, 0.385, 0]
            flower.components.set(PulseComponent(style: .bloom))
            flower.scale = SIMD3(repeating: 0.3)
            for k in 0..<6 {
                let a = Float(k) / 6 * 2 * .pi
                let petal = part(.generateSphere(radius: 0.02), solid(UIColor(hex: "#F45CA0")),
                                 at: [cos(a) * 0.022, 0, sin(a) * 0.022])
                petal.scale = [1, 0.35, 1]
                flower.addChild(petal)
            }
            flower.addChild(part(.generateSphere(radius: 0.011), solid(UIColor(hex: "#F6B400")), at: [0, 0.004, 0]))
            e.addChild(flower)

        case "chess": // light wood → folk; blocky Bauhaus-style pieces hop to the beat
            let maple = solid(UIColor(hex: "#E8D3AE")), birch = solid(UIColor(hex: "#F3E6CC"))
            let dark = solid(UIColor(hex: "#1E1B18")), edge = solid(UIColor(hex: "#D9BE8E"))
            let n = 8, sq: Float = 0.036, half = Float(n) * sq / 2
            e.addChild(part(.generateBox(width: half * 2 + 0.02, height: 0.018, depth: half * 2 + 0.02, cornerRadius: 0.003), edge, at: [0, 0.009, 0]))
            for i in 0..<n { for j in 0..<n where (i + j) % 2 == 1 {
                e.addChild(part(.generateBox(width: sq, height: 0.001, depth: sq),
                                dark, at: [-half + sq * (Float(i) + 0.5), 0.0185, -half + sq * (Float(j) + 0.5)]))
            } }
            // back rank: rook knight bishop queen king bishop knight rook; pawns in front
            func piece(_ kind: Int, _ m: SimpleMaterial) -> Entity {
                let p = Entity()
                switch kind {
                case 0: p.addChild(part(.generateBox(width: 0.022, height: 0.03, depth: 0.022, cornerRadius: 0.002), m, at: [0, 0.015, 0]))   // rook
                case 1: p.addChild(part(.generateBox(width: 0.012, height: 0.034, depth: 0.026, cornerRadius: 0.004), m, at: [0, 0.017, 0]))  // knight
                case 2: p.addChild(part(.generateCone(height: 0.038, radius: 0.012), m, at: [0, 0.019, 0]))                                     // bishop
                case 3: p.addChild(part(.generateCylinder(height: 0.034, radius: 0.012), m, at: [0, 0.017, 0]))                                 // queen
                        p.addChild(part(.generateSphere(radius: 0.01), m, at: [0, 0.038, 0]))
                case 4: p.addChild(part(.generateCylinder(height: 0.04, radius: 0.012), m, at: [0, 0.02, 0]))                                   // king
                        p.addChild(part(.generateBox(width: 0.016, height: 0.012, depth: 0.016), m, at: [0, 0.046, 0]))
                default: p.addChild(part(.generateSphere(radius: 0.0105), m, at: [0, 0.0105, 0]))                                               // pawn
                }
                return p
            }
            var seed: UInt32 = 5
            let rank = [0, 1, 2, 3, 4, 2, 1, 0]
            for (row, kinds, light) in [(0, rank, true), (1, Array(repeating: 5, count: 8), true),
                                    (6, Array(repeating: 5, count: 8), false), (7, rank, false)] as [(Int, [Int], Bool)] {
                for (i, k) in kinds.enumerated() {
                    let pc = piece(k, light ? maple : dark)
                    pc.position = [-half + sq * (Float(i) + 0.5), 0.019, half - sq * (Float(row) + 0.5)]
                    seed = seed &* 1_103_515_245 &+ 12_345
                    pc.components.set(PulseComponent(style: .hop, rate: 5, amplitude: 0.018, phase: Float(seed % 628) / 100))
                    e.addChild(pc)
                }
            }

        case "snow_globe": // glass → ambient & seasonal. Pick it up and shake it to change the song.
            e.addChild(SnowGlobe.make(style: style))

        case "plush": // wool → lofi; a cream fur egg that sways (plush.usdz replaces this)
            let fur = solid(UIColor(hex: "#EAD5B0"))
            let body = part(.generateSphere(radius: 0.06), fur, at: [0, 0.075, 0])
            body.scale = [0.95, 1.25, 0.85]
            e.addChild(body)

        case "gummy_jar": // candy → pop; the bears bounce in the jar and wobble on the counter
            e.addChild(GummyJar.make(style: style))


        case "street": // street → hip-hop & rap; spray can, gold chain or boombox
            e.addChild(StreetThings.make(style: style))

        case "groove": // glossy vinyl → R&B, funk & soul; skates, glasses or flares
            e.addChild(GrooveThings.make(style: style))

        case "balloon_dog": // latex → indie & dream pop; bobs along while it plays
            e.addChild(balloonDog(style: style))

        default:
            e.addChild(part(.generateBox(size: 0.12, cornerRadius: 0.02), solid(.gray), at: [0, 0.06, 0]))
        }
        return e
    }

    // MARK: Balloon dog

    /// Twisted latex lobes with pinched ends, facing +x.
    ///   balloon_flower  frosted milky latex with pressed flowers inside (default)
    ///   balloon_orange  glossy orange latex, wet highlights
    ///   balloon_fuzzy   fuzzy cream terry that glows, with a glittering orange head
    ///   balloon_holo    holographic: green → pink → cyan sheen
    private static func balloonDog(style: String?) -> Entity {
        let dog = Entity()
        dog.name = "balloon"
        dog.components.set(PulseComponent(style: .dance, rate: 2.6, amplitude: 0.008))
        let finish = style ?? "balloon_flower"

        let body: any RealityKit.Material, head: any RealityKit.Material
        switch finish {
        case "balloon_orange":
            var orange = BalloonSkin.glossy(UIColor(hex: "#FF6414"))
            orange.clearcoatRoughness = 0.095
            orange.emissiveIntensity = 0.035
            body = orange; head = body
        case "balloon_fuzzy":
            body = BalloonSkin.fuzzy(glitter: false); head = BalloonSkin.fuzzy(glitter: true)
        case "balloon_holo":
            body = BalloonSkin.holo(); head = body
        default:
            body = BalloonSkin.frosted(); head = body
        }
        let flowers = finish == "balloon_flower"

        var seed: UInt32 = 7
        func rand() -> Float { seed = seed &* 1_103_515_245 &+ 12_345; return Float((seed >> 8) % 10_000) / 10_000 }

        /// One balloon: a capsule whose spine runs from a to b, radius r.
        func segment(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ r: Float, _ skin: any RealityKit.Material, kind: Int = 0) {
            let axis = b - a, length = simd_length(axis)
            let turn = simd_quatf(from: [0, 1, 0], to: axis / length)
            seed = seed &* 1_103_515_245 &+ 12_345
            let mesh = finish == "balloon_fuzzy"
                ? BalloonSkin.bumpyCapsule(radius: r, length: length, bump: 0.00085, seed: seed)
                : BalloonSkin.lobe(radius: r, length: length)
            guard let mesh else { return }
            let shell = part(mesh, skin, at: (a + b) / 2)
            shell.orientation = turn
            if flowers {
                let inside = Entity()
                inside.position = (a + b) / 2
                inside.orientation = turn
                fillWithFlowers(inside, halfLength: length / 2 + r * 0.4, radius: r, kind: kind, rand: rand)
                dog.addChild(inside)   // contents first, frosted shell over them
            }
            dog.addChild(shell)
        }

        let r: Float = 0.026
        // legs: long, slightly splayed, front pair at +x
        for z: Float in [-1, 1] {
            segment([0.062, 0.026, z * 0.034], [0.05, 0.118, z * 0.02], r, body, kind: z > 0 ? 1 : 0)
            segment([-0.072, 0.026, z * 0.034], [-0.06, 0.118, z * 0.02], r, body, kind: z > 0 ? 0 : 1)
        }
        // body
        segment([-0.052, 0.142, 0], [0.042, 0.142, 0], r * 1.02, body, kind: 2)
        // neck, leaning forward
        segment([0.058, 0.162, 0], [0.078, 0.232, 0], r, body, kind: 1)
        // snout and the tied nozzle at its tip
        segment([0.1, 0.258, 0], [0.165, 0.258, 0], r * 0.95, head)
        let nozzle: [SIMD2<Float>] = [[3, 0], [3, 4], [6, 6], [5, 9], [3, 10], [7, 14], [6, 15], [2, 13]]
        if let knot = Craft.turned(nozzle.map { $0 * 0.001 }, head, at: [0.188, 0.258, 0], axis: [1, 0, 0], ring: 28) {
            dog.addChild(knot)
        }
        // ears: two big round lobes standing up behind the snout
        segment([0.075, 0.27, 0.02], [0.062, 0.318, 0.032], r * 1.05, head)
        segment([0.082, 0.27, -0.02], [0.074, 0.316, -0.034], r * 1.05, head)
        // A single curved bladder, narrowing into the folded, uninflated tip.
        let tail = Entity()
        tail.position = [-0.064, 0.142, 0]
        tail.components.set(PulseComponent(style: .wag, rate: 6, amplitude: 0.22))
        let curve: [SIMD4<Float>] = [
            [0, 0, 0, 0], [-4, 8, 13, 12], [-11, 24, 21, 20], [-23, 54, 24, 23],
            [-37, 83, 21, 20], [-42, 97, 14, 14], [-44, 104, 6, 6], [-45, 108, 3, 3],
            [-46, 114, 3, 2.5], [-45, 122, 3.5, 1.8], [-41, 128, 3, 1.4], [-40, 130, 0, 0]
        ]
        if let mesh = BalloonSkin.sweep(curve.map { $0 * 0.001 }, ring: 40, steps: 4) {
            tail.addChild(part(mesh, body, at: .zero))
        }
        if flowers {
            let stem = Entity()
            stem.position = [-0.024, 0.055, 0]
            stem.orientation = simd_quatf(angle: 0.39, axis: [0, 0, 1])
            fillWithFlowers(stem, halfLength: 0.034, radius: 0.018, kind: 0, rand: rand)
            tail.addChild(stem)
        }
        dog.addChild(tail)
        Craft.light(dog, exposure: finish == "balloon_fuzzy" ? 2 : 2.6)
        return dog
    }

    /// Pressed flowers floating in a balloon (local frame: y along the balloon).
    /// kind 0 = blossom sprigs, 1 = sprigs + a blue iris, 2 = a wisp of peach fluff.
    private static func fillWithFlowers(_ inside: Entity, halfLength: Float, radius r: Float, kind: Int,
                                        rand: () -> Float) {
        let stem = solid(UIColor(hex: "#6E9A55")), leaf = solid(UIColor(hex: "#8DB872"))
        let blush = solid(UIColor(hex: "#F3C9C2")), rose = solid(UIColor(hex: "#E9A9A6"))
        let iris = solid(UIColor(hex: "#5560C8")), irisDeep = solid(UIColor(hex: "#3B3FA0"))
        let pollen = solid(UIColor(hex: "#F08A2A")), fluff = solid(UIColor(hex: "#F1B79A"))
        let h = halfLength * 0.75
        let off: SIMD3<Float> = [(rand() - 0.5) * r * 0.5, 0, (rand() - 0.5) * r * 0.5]
        let s = part(.generateCylinder(height: h * 2, radius: 0.0011), stem, at: off)
        s.orientation = simd_quatf(angle: (rand() - 0.5) * 0.25, axis: [0, 0, 1])
        inside.addChild(s)
        for i in 0..<2 {
            let l = part(.generateSphere(radius: 1), leaf, at: off + [0.004 * (i == 0 ? 1 : -1), (rand() - 0.3) * h, 0])
            l.scale = [0.0035, 0.011, 0.0012]
            l.orientation = simd_quatf(angle: i == 0 ? -0.7 : 0.7, axis: [0, 0, 1])
            inside.addChild(l)
        }
        let count = kind == 2 ? 2 : 4
        for i in 0..<count {
            let y = -h * 0.6 + Float(i) / Float(max(count - 1, 1)) * h * 1.4
            let side: Float = i % 2 == 0 ? 1 : -1
            let c = off + [side * (0.004 + rand() * r * 0.35), y, (rand() - 0.5) * r * 0.5]
            let twig = part(.generateCylinder(height: 0.008, radius: 0.0007), stem, at: (off + c) / 2)
            twig.orientation = simd_quatf(angle: side * -1.1, axis: [0, 0, 1])
            inside.addChild(twig)
            let bloom = Entity()
            bloom.position = c
            bloom.orientation = simd_quatf(angle: rand() * 6.28, axis: normalize([rand() - 0.5, rand() - 0.5, 1]))
            let petal = rand() < 0.5 ? blush : rose
            let size: Float = 0.0032 + rand() * 0.0012
            for k in 0..<5 {
                let a = Float(k) / 5 * 2 * .pi
                let pe = part(.generateSphere(radius: 1), petal, at: [cos(a) * size, sin(a) * size, 0])
                pe.scale = [size, size * 0.8, size * 0.3]
                pe.orientation = simd_quatf(angle: a, axis: [0, 0, 1])
                bloom.addChild(pe)
            }
            bloom.addChild(part(.generateSphere(radius: size * 0.45), pollen, at: .zero))
            inside.addChild(bloom)
        }
        if kind == 1 {
            let top = off + [0, h * 0.55, 0]
            for k in 0..<3 {
                let a = Float(k) / 3 * 2 * .pi
                let fall = part(.generateSphere(radius: 1), iris, at: top + [cos(a) * 0.007, -0.002, sin(a) * 0.007])
                fall.scale = [0.0075, 0.0028, 0.0045]
                fall.orientation = simd_quatf(angle: a, axis: [0, -1, 0]) * simd_quatf(angle: -0.4, axis: [0, 0, 1])
                inside.addChild(fall)
                let std = part(.generateSphere(radius: 1), irisDeep, at: top + [cos(a + 1) * 0.003, 0.006, sin(a + 1) * 0.003])
                std.scale = [0.003, 0.007, 0.002]
                inside.addChild(std)
            }
            inside.addChild(part(.generateSphere(radius: 0.0016), pollen, at: top + [0, 0.002, 0]))
        }
        if kind == 2 {
            for _ in 0..<26 {
                let a = rand() * 2 * .pi, rr = sqrt(rand()) * r * 0.55
                inside.addChild(part(.generateSphere(radius: 0.0012 + rand() * 0.0012), fluff,
                                     at: [cos(a) * rr, (rand() - 0.5) * h * 0.9, sin(a) * rr]))
            }
        }
    }

    /// Contact shadows on the real floor/table are most of what makes an object feel present.
    /// Only the few biggest parts cast one: on the headset every shadow caster costs the system
    /// renderer, and with every petal, flake and balloon segment casting (over a thousand in the
    /// house) it ran out of memory within seconds of opening the room and took the app down.
    private static func castShadows(_ entity: Entity) {
        var parts: [(ModelEntity, Float)] = []
        func walk(_ e: Entity) {
            if let m = e as? ModelEntity {
                let size = m.visualBounds(relativeTo: nil).extents.max()
                if size >= 0.03 { parts.append((m, size)) }
            }
            e.children.forEach(walk)
        }
        walk(entity)
        for (m, _) in parts.sorted(by: { $0.1 > $1.1 }).prefix(8) {
            m.components.set(GroundingShadowComponent(castsShadow: true))
        }
    }

    // MARK: Material helpers

    static func part(_ mesh: MeshResource, _ material: any RealityKit.Material, at position: SIMD3<Float>) -> ModelEntity {
        let m = ModelEntity(mesh: mesh, materials: [material])
        m.position = position
        return m
    }

    static func solid(_ color: UIColor) -> SimpleMaterial {
        SimpleMaterial(color: color, roughness: 0.75, isMetallic: false)
    }

    static func glossy(_ color: UIColor) -> SimpleMaterial {
        SimpleMaterial(color: color, roughness: 0.15, isMetallic: false)
    }

    static func metal(_ color: UIColor, roughness: Float) -> SimpleMaterial {
        SimpleMaterial(color: color, roughness: .init(floatLiteral: roughness), isMetallic: true)
    }

    static func unlit(_ color: UIColor, opacity: Float) -> UnlitMaterial {
        var m = UnlitMaterial(color: color)
        if opacity < 1 { m.blending = .transparent(opacity: .init(floatLiteral: opacity)) }
        return m
    }

    static func clear(_ color: UIColor, opacity: Float) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: color)
        m.roughness = 0.05
        m.blending = .transparent(opacity: .init(floatLiteral: opacity))
        return m
    }
}
