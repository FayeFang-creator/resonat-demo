import RealityKit
import SwiftUI

/// A small live 3D model of one style of an object: the real model in that style's colours. No
/// tile or border; when `spinning` it turns slowly (a RealityKit animation, so SwiftUI isn't
/// redrawn every frame). It's drawn a little larger than its frame so it spills over the edges.
struct VariantThumbnail: View {
    let shape: String
    let variant: ObjectVariant
    var size: CGFloat = 110
    /// Model size relative to the frame (>1 spills over the edges).
    var spill: CGFloat = 1.25
    var spinning = true
    /// Depth of the view. The model's centre sits at the middle of this depth, so give every
    /// thumbnail in one group the same depth to keep them all on one plane.
    var depth: CGFloat? = nil
    /// Position in its row: neighbours get different kinds of motion.
    var index = 0
    /// Motion speed (1 = normal); the home window's stamps turn slower.
    var speed: Float = 1
    /// Depth squash (1 = round). Below 1 the model becomes a relief that stays close to the
    /// surface behind it, so overlapping thumbnails at slightly different depths don't poke
    /// through each other. Seen from the front it looks the same.
    var flatten: Float = 1
    /// Called once the model is built and in place (the home waits for all of its stamps).
    var onReady: (() -> Void)? = nil
    @PhysicalMetric(from: .meters) private var pointsPerMeter = 1

    var body: some View {
        let side = Float(size * spill / pointsPerMeter)
        RealityView { content in
            // origin = centre of this view: tilt (pivot) → turn (spinner) → model
            // imported model, or the code-built one (the snow globe)
            let model = await ObjectFactory.styleModel(shape, variant: variant, height: 1)
                ?? ObjectFactory.procedural(shape: shape, style: variant.id)
            // a lamp's light belongs in the room, not on its neighbours in the window
            func unlight(_ e: Entity) {
                e.components.remove(PointLightComponent.self)
                // particles keep their world size, so in a scaled-up thumbnail steam becomes fog
                e.components.remove(ParticleEmitterComponent.self)
                e.children.forEach(unlight)
            }
            unlight(model)
            if let tint = variant.tint { model.tint(parts: variant.parts, with: tint) }
            if let slot = model.findEntity(named: "snowman"),     // the globe's little snowman
               let snowman = await ObjectFactory.importedModel("snowman", height: ObjectFactory.heights["snowman"]) {
                slot.children.removeAll()
                slot.addChild(snowman)
            }
            let pivot = Entity()
            let spinner = Entity()
            spinner.name = "spinner"
            pivot.addChild(spinner)
            spinner.addChild(model)
            let b = model.visualBounds(relativeTo: spinner)
            model.position -= b.center
            pivot.scale = .init(repeating: side / max(b.extents.x, b.extents.y, 0.001))
            let m = motion
            pivot.orientation = simd_quatf(angle: m.tilt, axis: [1, 0, 0])
            spinner.orientation = simd_quatf(angle: m.startYaw, axis: [0, 1, 0])
            // the rocker leans side to side on its own slow rhythm, under the spin
            let rocker = Entity()
            rocker.name = "rocker"
            rocker.addChild(pivot)
            // Sit on the surface behind it (the window glass / the card), not floating in the middle
            // of a deep box: the view is nearly flat and the model is pushed forward only by its own
            // radius, so even while it turns it never cuts into the glass.
            let base = Entity()
            let ext = b.extents
            base.position.z = 0.5 * max(ext.x, ext.y, ext.z) * pivot.scale.x * flatten
            base.scale.z = flatten
            base.addChild(rocker)
            // a window only gets the room's dim estimated light, which leaves the models flat and
            // dark: light them with the studio panorama instead (keys and a rim for highlights)
            Craft.light(base, exposure: 1.6)
            content.add(base)
            Self.setSpin(spinner, rocker, spinning, m, speed)
            onReady?()
        } update: { content in
            guard let rocker = content.entities.first?.findEntity(named: "rocker"),
                  let spinner = rocker.findEntity(named: "spinner") else { return }
            Self.setSpin(spinner, rocker, spinning, motion, speed)
        }
        .id(variant.id)   // a new style builds a new model (make runs only once per view)
        .frame(width: size, height: size)
        .frame(depth: depth ?? 2)
    }

    /// How this thumbnail moves. Five kinds, so a row never moves in lockstep:
    ///   turn    full turns, steady (either direction)
    ///   sway    no full turn: swings left and right like it's looking around
    ///   bob     floats up and down, turning slowly
    ///   tumble  leans well over and turns faster, so you see it from above and below
    ///   rock    rocks side to side like it's dancing, barely turning
    /// The kind comes from the row position; tempo and angles from the style's id.
    struct Motion {
        enum Kind: Int, CaseIterable { case turn, sway, bob, tumble, rock }
        var kind: Kind
        var period: Double       // seconds for one full cycle of the main movement
        var direction: Float
        var tilt: Float
        var startYaw: Float
        var amount: Float        // swing / rock angle, or bob height (× model size)
        var beat: Double         // seconds for the secondary movement (bob / rock)
    }

    private var motion: Motion {
        var h: UInt64 = 1_469_598_103_934_665_603
        for b in (shape + "/" + variant.id).utf8 { h = (h ^ UInt64(b)) &* 1_099_511_628_211 }
        func unit(_ k: UInt64) -> Float { Float((h >> (k * 8)) & 0xFF) / 255 }
        let kinds = Motion.Kind.allCases
        let kind = kinds[(index + Int(h % 2) * 2) % kinds.count]
        let dir: Float = unit(1) < 0.4 ? -1 : 1
        switch kind {
        case .turn:
            return Motion(kind: kind, period: 7 + Double(unit(0)) * 6, direction: dir, tilt: 0.15 + unit(2) * 0.15,
                          startYaw: unit(3) * 6.28, amount: 0, beat: 0)
        case .sway:
            return Motion(kind: kind, period: 2.6 + Double(unit(0)) * 2, direction: dir, tilt: 0.2,
                          startYaw: -0.4 + unit(3) * 0.8, amount: 0.7 + unit(4) * 0.4, beat: 0)
        case .bob:
            return Motion(kind: kind, period: 14 + Double(unit(0)) * 6, direction: dir, tilt: 0.12,
                          startYaw: unit(3) * 6.28, amount: 0.07 + unit(4) * 0.04, beat: 1.3 + Double(unit(5)) * 0.8)
        case .tumble:
            return Motion(kind: kind, period: 4.5 + Double(unit(0)) * 2, direction: dir, tilt: 0.5 + unit(2) * 0.15,
                          startYaw: unit(3) * 6.28, amount: 0, beat: 0)
        case .rock:
            return Motion(kind: kind, period: 20, direction: dir, tilt: 0.18,
                          startYaw: -0.5 + unit(3), amount: 0.22 + unit(4) * 0.12, beat: 1.6 + Double(unit(5)) * 1.0)
        }
    }

    /// Starts or stops the motion. It's driven frame by frame (ThumbMotionSystem) rather than by
    /// RealityKit animations: a "turn by half a circle, cumulative" animation sits right on the
    /// quaternion's 180° seam and now and then takes the short way round or restarts, so the model
    /// jumped back. Here the angle only ever grows, and starting/stopping eases in and out.
    private static func setSpin(_ spinner: Entity, _ rocker: Entity, _ on: Bool, _ m: Motion, _ speed: Float) {
        if var c = spinner.components[ThumbMotionComponent.self] {
            if c.on != on { c.on = on; spinner.components.set(c) }
            return
        }
        let height = rocker.visualBounds(relativeTo: rocker).extents.y
        spinner.components.set(ThumbMotionComponent(motion: m, on: on, yaw: m.startYaw,
                                                    rockerBase: rocker.position, height: height, speed: speed))
    }
}

/// The thumbnail's motion state: one continuous clock and angle, and how far it is "on" (0…1).
struct ThumbMotionComponent: Component {
    var motion: VariantThumbnail.Motion
    var on: Bool
    var yaw: Float
    var rockerBase: SIMD3<Float>
    var height: Float
    var speed: Float = 1
    /// Depth squash (1 = round). Below 1 the model becomes a relief that stays close to the
    /// surface behind it, so overlapping thumbnails at slightly different depths don't poke
    /// through each other. Seen from the front it looks the same.
    var flatten: Float = 1
    var phase: Double = 0
    var weight: Float = 0
}

@MainActor
struct ThumbMotionSystem: System {
    static let query = EntityQuery(where: .has(ThumbMotionComponent.self))
    init(scene: RealityKit.Scene) {}

    func update(context: SceneUpdateContext) {
        let dt = Float(min(context.deltaTime, 1.0 / 20))
        for spinner in context.entities(matching: Self.query, updatingSystemWhen: .rendering) {
            guard var c = spinner.components[ThumbMotionComponent.self] else { continue }
            let m = c.motion
            c.weight += ((c.on ? 1 : 0) - c.weight) * min(dt * 2.5, 1)   // ease in and out
            let dt = dt * c.speed   // (easing above stays at normal speed)
            c.phase += Double(dt * c.weight)
            let rocker = spinner.parent?.parent   // spinner → pivot → rocker
            switch m.kind {
            case .sway:
                let swing = sin(Float(c.phase / m.period) * 2 * .pi)
                spinner.orientation = simd_quatf(angle: m.startYaw + m.amount * swing, axis: [0, 1, 0])
            default:
                c.yaw += m.direction * 2 * .pi / Float(m.period) * dt * c.weight
                if c.yaw > 2 * .pi { c.yaw -= 2 * .pi } else if c.yaw < -2 * .pi { c.yaw += 2 * .pi }   // same angle, no jump
                spinner.orientation = simd_quatf(angle: c.yaw, axis: [0, 1, 0])
            }
            if let rocker {
                let wave = sin(Float(c.phase / max(m.beat, 0.01)) * 2 * .pi)
                switch m.kind {
                case .bob:
                    rocker.position = c.rockerBase + [0, m.amount * c.height * wave * c.weight, 0]
                case .rock:
                    rocker.orientation = simd_quatf(angle: m.amount * wave * c.weight, axis: [0, 0, 1])
                default:
                    break
                }
            }
            spinner.components.set(c)
        }
    }
}
