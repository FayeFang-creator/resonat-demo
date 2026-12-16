import SwiftUI
import RealityKit

/// Marks an object root so a tap on any child mesh can find which room/object it belongs to.
struct AmbientObjectComponent: Component {
    let roomID: String
    let objectID: String
    /// Which copy of the object this is ("room/object", or "room/object~2" for a second one).
    var instance: String? = nil
    var key: String { instance ?? AppModel.key(roomID, objectID) }
}

/// "The object is alive while it plays" (state as explanation): dial spinning, pieces hopping,
/// snowman dancing, petals falling. `active` is flipped by the immersive view when its object
/// becomes / stops being the speaker.
struct PulseComponent: Component {
    static let beatTarget = "beatFollower"
    enum Style {
        case flares, character
        case wag
        case spin      // rotates about `axis` at `rate` while active
        case show      // visible only while active (bubbles, glow)
        case hop       // bounces `amplitude` above its rest position while active
        case bloom     // grows from bud to full size while active, closes when idle
        case dance     // sways side to side with a little bounce while active (snowman)
        case sway      // always: rocks gently about its pivot like a stem in a draught (tulips)
        case wilt      // while active, drops one `petal_*` descendant every `rate` seconds
    }
    var cloth: FlareMesh?
    var beat: DanceBeat?
    weak var player: SpatialPlayer?
    var style: Style = .spin
    var active = false
    var phase: Float = 0
    var rate: Float = 3.5
    var axis: SIMD3<Float> = [0, 1, 0]
    var amplitude: Float = 0.02
    var rest: SIMD3<Float>? = nil
    var restOrientation: simd_quatf? = nil
    var level: Float = 0.3
    /// .dance: how much of the dance is showing (eases 0 ↔ 1 as the music starts and stops)
    var mix: Float = 0
    // .hop: the current hop's progress, length (s), height (× amplitude) and the pause before it
    var hopT: Float = 0
    var hopDuration: Float = 0.35
    var hopHeight: Float = 1
    var wait: Float = 0

    init(style: Style = .spin, rate: Float = 3.5, axis: SIMD3<Float> = [0, 1, 0],
         amplitude: Float = 0.02, phase: Float = 0) {
        self.style = style
        self.rate = rate
        self.axis = axis
        self.amplitude = amplitude
        self.phase = phase
    }
}

/// Ambient motion that runs all the time (rain on the window, steam).
/// Positive speed falls and wraps low → high; negative speed rises and wraps high → low.
struct DriftComponent: Component {
    var speed: Float
    var low: Float
    var high: Float
    /// 0…1, set by a shake (snow globe); swirls the flake and lifts it, then decays.
    var stir: Float = 0
    /// Optional sphere (centre xyz, radius) the flake must stay inside, e.g. the globe's glass.
    var bound: SIMD4<Float>? = nil
    /// For glass with a solid core, follow a fixed fraction of the available radius.
    var shellFraction: Float? = nil
}

struct PulseSystem: System {
    static let query = EntityQuery(where: .has(PulseComponent.self))
    init(scene: RealityKit.Scene) {}

    func update(context: SceneUpdateContext) {
        let dt = Float(context.deltaTime)
        for entity in context.entities(matching: Self.query, updatingSystemWhen: .rendering) {
            guard var pulse = entity.components[PulseComponent.self] else { continue }
            pulse.phase += dt
            switch pulse.style {
            case .flares, .character:
                if pulse.active || pulse.mix > 0 {
                    pulse.mix += ((pulse.active ? 1 : 0) - pulse.mix) * min(1, dt * 6)
                    if !pulse.active && pulse.mix < 0.001 { pulse.mix = 0 }
                    if pulse.active, let player = pulse.player {
                        let time = player.elapsed, duration = player.duration
                        pulse.phase = Float(duration > 0 ? time.truncatingRemainder(dividingBy: duration) : time)
                    }
                    let beat = pulse.beat ?? DanceBeat(period: 0.52, offset: 0)
                    let t = (pulse.phase - Float(beat.offset)) * .pi / Float(beat.period)
                    if pulse.style == .character {
                        OddPair.pose(entity, phase: t, mix: pulse.mix)
                    } else {
                        pulse.cloth?.pose(phase: t, mix: pulse.mix)
                    }
                }
            case .wag:
                pulse.mix += ((pulse.active ? 1 : 0) - pulse.mix) * min(1, dt * 5)
                let t = pulse.phase * pulse.rate
                let wag = (sin(t) + 0.25 * sin(2 * t)) * pulse.mix * pulse.amplitude
                entity.orientation = simd_quatf(angle: wag, axis: [1, 0, 0])
                    * simd_quatf(angle: 0.09 * sin(t - 0.7) * pulse.mix, axis: [0, 0, 1])
            case .spin:
                if pulse.active {
                    entity.orientation = simd_quatf(angle: pulse.phase * pulse.rate, axis: pulse.axis)
                }
            case .show:
                entity.isEnabled = pulse.active
            case .hop:
                // Straight up and down in the room (whatever the model's own axes are), each piece
                // on its own uneven rhythm: hops of different heights and lengths, little pauses.
                let rest = pulse.rest ?? entity.position
                pulse.rest = rest
                var lift: Float = 0
                if pulse.active {
                    if pulse.wait > 0 {
                        pulse.wait -= dt
                    } else {
                        pulse.hopT += dt / pulse.hopDuration
                        lift = sin(.pi * min(pulse.hopT, 1)) * pulse.hopHeight * pulse.amplitude
                        if pulse.hopT >= 1 {
                            pulse.hopT = 0
                            pulse.wait = Float.random(in: 0...0.9) * Float.random(in: 0...1)
                            pulse.hopDuration = Float.random(in: 0.2...0.55)
                            pulse.hopHeight = Float.random(in: 0.35...1.5)
                        }
                    }
                } else {
                    pulse.hopT = 0
                    pulse.wait = Float.random(in: 0...0.6)
                }
                let up = entity.parent.map {
                    $0.convert(position: [0, 1, 0], from: nil) - $0.convert(position: .zero, from: nil)
                } ?? [0, 1, 0]
                entity.position = rest + up * lift
            case .bloom:
                let target: Float = pulse.active ? 1 : 0.3
                pulse.level += (target - pulse.level) * min(1, dt * 2)
                entity.scale = SIMD3(repeating: pulse.level)
            case .dance:
                let rest = pulse.rest ?? entity.position
                pulse.rest = rest
                // Eased in and out, so starting or stopping never snaps it upright, and a rounded
                // bounce (sin²) instead of |sin|, which kinked hard at the bottom of every hop.
                pulse.mix += ((pulse.active ? 1 : 0) - pulse.mix) * min(1, dt * 2.5)
                let t = pulse.phase * pulse.rate
                let bounce = sin(t) * sin(t)
                let sway = 0.28 * sin(t) * pulse.mix
                let lift = bounce * pulse.amplitude * pulse.mix
                entity.position = rest + [0, lift, 0]
                entity.orientation = simd_quatf(angle: sway, axis: [0, 0, 1])
                    * simd_quatf(angle: 0.35 * sin(t * 0.5) * pulse.mix, axis: [0, 1, 0])
            case .sway:
                // two out-of-step sines per axis read as gusts rather than a metronome
                let rest = pulse.restOrientation ?? entity.orientation
                pulse.restOrientation = rest
                let t = pulse.phase * pulse.rate, a = pulse.amplitude
                entity.orientation = rest
                    * simd_quatf(angle: a * (sin(t) + 0.45 * sin(t * 2.3 + 1)), axis: [1, 0, 0])
                    * simd_quatf(angle: a * 0.7 * (sin(t * 0.8 + 2) + 0.4 * sin(t * 1.9)), axis: [0, 0, 1])
            case .wilt:
                guard pulse.active else { break }
                pulse.level += dt
                if pulse.level >= pulse.rate {
                    pulse.level = 0
                    entity.dropPetal()
                }
            }
            entity.components.set(pulse)
        }
    }
}

/// A petal that has let go: flutters down in the object's frame and comes to rest on the surface.
struct FallComponent: Component {
    var velocity: SIMD3<Float> = .zero
    var spin: SIMD3<Float> = .zero
    var time: Float = 0
}

struct FallSystem: System {
    static let query = EntityQuery(where: .has(FallComponent.self))
    static let maxResting = 40
    init(scene: RealityKit.Scene) {}

    func update(context: SceneUpdateContext) {
        let dt = Float(context.deltaTime)
        for entity in context.entities(matching: Self.query, updatingSystemWhen: .rendering) {
            guard var fall = entity.components[FallComponent.self] else { continue }
            fall.time += dt
            // light and papery: slow terminal speed, side-to-side flutter
            fall.velocity.y = max(fall.velocity.y - 0.6 * dt, -0.18)
            var p = entity.position + fall.velocity * dt
            p.x += 0.03 * sin(fall.time * 5) * dt
            entity.orientation = simd_quatf(angle: simd_length(fall.spin) * dt,
                                            axis: simd_normalize(fall.spin)) * entity.orientation
            if p.y <= 0.002 {
                // land: lie flat on the surface. A petal is a unit sphere squashed by its own node
                // scale (e.g. 1.9 × 0.6 × 3.6 cm), so its thin side is found from bounds × its own
                // scale, not from the mesh alone (which is round). That axis turns to point straight
                // up so the petal's face rests on the table; then a random heading.
                let ext = entity.visualBounds(relativeTo: entity).extents * entity.scale
                let thin: SIMD3<Float> = ext.x <= ext.y && ext.x <= ext.z ? [1, 0, 0]
                    : (ext.y <= ext.z ? [0, 1, 0] : [0, 0, 1])
                let flat = simd_quatf(from: thin, to: [0, 1, 0])
                let yaw = atan2(fall.spin.x, fall.spin.z)
                entity.orientation = simd_quatf(angle: yaw, axis: [0, 1, 0]) * flat
                p.y = 0.002 + simd_length(thin * ext) / 2
                entity.components.remove(FallComponent.self)
                entity.name = "fallen"
                if let root = entity.parent {
                    let resting = root.children.filter { $0.name == "fallen" }
                    if resting.count > Self.maxResting { resting.first?.removeFromParent() }
                }
            } else {
                entity.components.set(fall)
            }
            entity.position = p
        }
    }
}

struct DriftSystem: System {
    static let query = EntityQuery(where: .has(DriftComponent.self))
    init(scene: RealityKit.Scene) {}

    func update(context: SceneUpdateContext) {
        let dt = Float(context.deltaTime)
        for entity in context.entities(matching: Self.query, updatingSystemWhen: .rendering) {
            guard var drift = entity.components[DriftComponent.self] else { continue }
            var p = entity.position
            if drift.stir > 0.01 {
                // swirl around the globe's axis and float upward, settling as the stir decays
                let a = drift.stir * 5 * dt
                p = SIMD3(p.x * cos(a) - p.z * sin(a), p.y, p.x * sin(a) + p.z * cos(a))
                p.y += drift.stir * 0.12 * dt
                drift.stir *= max(0, 1 - dt * 0.6)
                entity.components.set(drift)
            }
            p.y -= drift.speed * dt
            let wrapped = p.y < drift.low || p.y > drift.high
            if p.y < drift.low { p.y = drift.high }
            if p.y > drift.high { p.y = drift.low }
            if wrapped, let b = drift.bound {
                // start again anywhere in the top (or, rising, the bottom) of the sphere, not where
                // it was: keeping its x/z squeezed every flake into a column under the narrow top
                let c = SIMD3(b.x, b.y, b.z)
                let lo = max(drift.low, c.y - b.w), hi = min(drift.high, c.y + b.w)
                let y = p.y > c.y ? Float.random(in: c.y...hi) : Float.random(in: lo...c.y)
                let room = sqrt(max(0, b.w * b.w - (y - c.y) * (y - c.y)))
                let a = Float.random(in: 0..<(2 * .pi)), r = room * Float.random(in: 0...1).squareRoot()
                p = [c.x + cos(a) * r, y, c.z + sin(a) * r]
            }
            if let b = drift.bound {
                // keep it inside the sphere: pull it toward the axis where the glass narrows
                let c = SIMD3(b.x, b.y, b.z), dy = p.y - c.y
                let room = sqrt(max(0, b.w * b.w - dy * dy))
                let h = SIMD2(p.x - c.x, p.z - c.z), len = simd_length(h)
                if let fraction = drift.shellFraction {
                    let direction = len > 0 ? h / len : SIMD2<Float>(1, 0)
                    let offset = direction * (room * fraction)
                    p.x = c.x + offset.x; p.z = c.z + offset.y
                } else if len > room, len > 0 {
                    let k = room * 0.97 / len
                    p.x = c.x + h.x * k; p.z = c.z + h.y * k
                }
            }
            entity.position = p
        }
    }
}

extension Entity {
    /// Walks up the parent chain to the object root.
    var ambientObject: AmbientObjectComponent? {
        var e: Entity? = self
        while let cur = e {
            if let tag = cur.components[AmbientObjectComponent.self] { return tag }
            e = cur.parent
        }
        return nil
    }

    /// Shake the snow globe: every flake inside gets stirred.
    func stirSnow() {
        if var d = components[DriftComponent.self] {
            d.stir = 1
            components.set(d)
        }
        for child in children { child.stirSnow() }
    }

    /// Lets go of one petal still on the flower: it moves to the object root (the surface frame)
    /// and starts to fall.
    func dropPetal() {
        var petals: [Entity] = []
        func collect(_ e: Entity) {
            if e.name.hasPrefix("petal_") { petals.append(e) }
            for c in e.children { collect(c) }
        }
        collect(self)
        guard let petal = petals.randomElement() else { return }
        var root: Entity = self
        while let up = root.parent, root.components[AmbientObjectComponent.self] == nil { root = up }
        petal.setParent(root, preservingWorldTransform: true)
        petal.name = "falling"
        petal.components.set(FallComponent(
            velocity: [Float.random(in: -0.03...0.03), 0, Float.random(in: -0.03...0.03)],
            spin: [Float.random(in: -3...3), Float.random(in: -2...2), Float.random(in: -3...3)]))
    }

    func setPulseActive(_ active: Bool) {
        if var p = components[PulseComponent.self] {
            p.active = active
            components.set(p)
        }
        if var gummy = components[GummyComponent.self], gummy.active != active {
            gummy.active = active
            components.set(gummy)
        }
        for child in children { child.setPulseActive(active) }
    }
}


/// The album-art print that hangs off the card's top-left corner. It sits a few centimetres in
/// front of the card (so it shifts against it as you move your head) and turns to face you like
/// the card does, but late and loosely: it trails behind, overshoots a little and sways on its own,
/// so it reads as a separate thing pinned to the glass rather than part of it.
struct CoverFollowComponent: Component {
    var card: Entity
    /// Card attachment width in points, to turn the SwiftUI layout into metres.
    var cardWidthPoints: Float
    /// Centre of the cover in points from the card's top-left corner.
    var anchorPoints: SIMD2<Float>
    var depth: Float = 0.045
    var t: Float = .random(in: 0...10)
}

@MainActor
struct CoverFollowSystem: System {
    static let query = EntityQuery(where: .has(CoverFollowComponent.self))
    init(scene: RealityKit.Scene) {}

    func update(context: SceneUpdateContext) {
        let dt = Float(min(context.deltaTime, 1.0 / 30))
        for e in context.entities(matching: Self.query, updatingSystemWhen: .rendering) {
            guard var c = e.components[CoverFollowComponent.self] else { continue }
            // The cover is a child of the card. The card turns to face you with a
            // BillboardComponent, which rotates it at render time only (its transform never
            // changes), so anything placed from the card's transform from outside drifts off it as
            // you walk around. As a child it turns with the card and stays in its plane.
            if e.parent !== c.card { c.card.addChild(e, preservingWorldTransform: false) }
            e.isEnabled = true

            // where: the card's top-left corner, a little in front of it. The card view's own frame
            // (not visualBounds, which also counts the 3D style models spilling out of it).
            let b = (c.card as? ViewAttachmentEntity)?.attachment.bounds
                ?? c.card.visualBounds(relativeTo: c.card)
            guard b.extents.x > 0 else { continue }
            let mpp = b.extents.x / c.cardWidthPoints
            e.position = SIMD3<Float>(b.min.x + c.anchorPoints.x * mpp,
                                      b.max.y - c.anchorPoints.y * mpp,
                                      b.max.z + c.depth)

            // a slow sway of its own, so it still feels like a separate thing resting on the card
            c.t += dt
            e.orientation = simd_quatf(angle: 0.05 * sin(c.t * 0.9), axis: [0, 1, 0])
                * simd_quatf(angle: 0.03 * sin(c.t * 1.3 + 1), axis: [1, 0, 0])
            e.components.set(c)
        }
    }
}
