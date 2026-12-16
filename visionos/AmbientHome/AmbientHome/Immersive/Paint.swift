import RealityKit
import UIKit

/// Wet paint running down the spray can: each drip is a ribbon that hugs the can, thin where it
/// leaves the rim and fatter the further it runs (more paint gathers as it goes), ending in a bead.
/// Drips creep longer over the first half-minute and then keep moving: blobs of paint slide down
/// each one, speeding up, and merge into its bead; the long ones reach the table and feed a puddle.
struct DripComponent: Component {
    var angle: Float          // where around the can
    var canRadius: Float
    var thickness: Float      // paint depth where the drip starts
    var top: Float            // y where it leaves the rim
    var startLength: Float
    var length: Float         // full length it creeps to
    var growTime: Float       // seconds to creep from start to full length
    var period: Float         // seconds for one blob to run down
    var t: Float = 0
    var phase: Float = .random(in: 0...1)
    var feedsPuddle = false
}

@MainActor
enum Paint {
    /// A ribbon one unit long hanging down from y = 0, wrapped around a can of radius `r` at
    /// `angle`. Its width grows `spread` times from top to bottom and its depth swells too, so
    /// scaling the entity in y lengthens it while keeping the shape.
    static func ribbon(r: Float, angle: Float, halfWidth: Float, spread: Float, thickness: Float) -> MeshResource? {
        let rows = 20, cols = 8
        var pos = [SIMD3<Float>]()
        for j in 0...rows {
            let t = Float(j) / Float(rows)
            let half = halfWidth * (1 + (spread - 1) * pow(t, 1.3))
            for i in 0...cols {
                let s = Float(i) / Float(cols) * 2 - 1
                let depth = depthAt(t, thickness) * (1 - s * s).squareRoot()
                let a = angle + s * half / r
                let rr = r + 0.0003 + depth
                pos.append([rr * sin(a), -t, rr * cos(a)])
            }
        }
        let w = cols + 1
        var nor = [SIMD3<Float>]()
        for j in 0...rows {
            for i in 0...cols {
                let ea = pos[j * w + min(i + 1, cols)] - pos[j * w + max(i - 1, 0)]
                let eb = pos[min(j + 1, rows) * w + i] - pos[max(j - 1, 0) * w + i]
                var n = simd_cross(ea, eb)
                n = simd_length(n) > 1e-9 ? simd_normalize(n) : [sin(angle), 0, cos(angle)]
                if simd_dot(n, [sin(angle), 0, cos(angle)]) < 0 { n = -n }
                nor.append(n)
            }
        }
        var idx = [UInt32]()
        for j in 0..<rows {
            for i in 0..<cols {
                let a = UInt32(j * w + i), b = UInt32(j * w + i + 1)
                let c = UInt32((j + 1) * w + i), d = UInt32((j + 1) * w + i + 1)
                idx += [a, c, b, b, c, d]
            }
        }
        var desc = MeshDescriptor(name: "drip")
        desc.positions = MeshBuffers.Positions(pos)
        desc.normals = MeshBuffers.Normals(nor)
        desc.primitives = .triangles(idx)
        return try? MeshResource.generate(from: [desc])
    }

    /// Paint depth along a drip (t = 0 at the rim, 1 at the end): it swells as it runs.
    static func depthAt(_ t: Float, _ thickness: Float) -> Float { thickness * (1 + 1.1 * t) }

    static func wet(_ hex: String) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: UIColor(hex: hex))
        m.roughness = 0.08
        m.metallic = 0.0
        m.clearcoat = 1.0
        m.clearcoatRoughness = 0.0
        m.specular = 0.8
        return m
    }

    /// One drip as an entity: its ribbon, the bead at its end and the blob sliding down it.
    static func drip(_ c: DripComponent, halfWidth: Float, spread: Float, material: PhysicallyBasedMaterial) -> Entity {
        let e = Entity()
        e.name = "drip"
        if let mesh = ribbon(r: c.canRadius, angle: c.angle, halfWidth: halfWidth, spread: spread, thickness: c.thickness) {
            let ribbon = ModelEntity(mesh: mesh, materials: [material])
            ribbon.name = "ribbon"
            ribbon.position = [0, c.top, 0]
            e.addChild(ribbon)
        }
        let bead = ModelEntity(mesh: .generateSphere(radius: 1), materials: [material])
        bead.name = "bead"
        e.addChild(bead)
        let blob = ModelEntity(mesh: .generateSphere(radius: 1), materials: [material])
        blob.name = "blob"
        e.addChild(blob)
        e.components.set(c)
        update(e, c)
        return e
    }

    static func update(_ e: Entity, _ c: DripComponent) {
        let grow = min(c.t / c.growTime, 1)
        let eased = 1 - (1 - grow) * (1 - grow)
        let len = c.startLength + (c.length - c.startLength) * eased
        let out = SIMD3<Float>(sin(c.angle), 0, cos(c.angle))
        if let ribbon = e.findEntity(named: "ribbon") { ribbon.scale = [1, len, 1] }
        let endDepth = depthAt(1, c.thickness)
        if let bead = e.findEntity(named: "bead") {
            let reachedTable = c.top - len < 0.004
            bead.isEnabled = !reachedTable
            let size = endDepth * 1.25
            bead.position = out * (c.canRadius + endDepth * 0.7) + [0, c.top - len, 0]
            bead.scale = [size * 1.15, size * 1.35, size]
            bead.orientation = simd_quatf(angle: c.angle, axis: [0, 1, 0])
        }
        if let blob = e.findEntity(named: "blob") {
            // a blob slides down, picking up speed, and sinks into the bead
            let p = (c.t / c.period + c.phase).truncatingRemainder(dividingBy: 1)
            let along = pow(p, 1.7)
            let depth = depthAt(along, c.thickness)
            blob.isEnabled = along < 0.96
            blob.position = out * (c.canRadius + depth * 0.9) + [0, c.top - len * along, 0]
            let s = depth * (1.05 + 0.25 * along)
            blob.scale = [s, s * (1.3 + 0.6 * along), s * 0.8]
            blob.orientation = simd_quatf(angle: c.angle, axis: [0, 1, 0])
        }
    }
}

@MainActor
struct DripSystem: System {
    static let query = EntityQuery(where: .has(DripComponent.self))
    init(scene: RealityKit.Scene) {}

    func update(context: SceneUpdateContext) {
        let dt = Float(min(context.deltaTime, 1.0 / 30))
        for e in context.entities(matching: Self.query, updatingSystemWhen: .rendering) {
            guard var c = e.components[DripComponent.self] else { continue }
            c.t += dt
            Paint.update(e, c)
            // drips that reach the table feed the puddle, which spreads as they lengthen
            if c.feedsPuddle, let puddle = e.parent?.findEntity(named: "puddle") {
                let grow = min(c.t / c.growTime, 1)
                let s = 0.55 + 0.45 * grow
                puddle.scale = [s, 1, s]
            }
            e.components.set(c)
        }
    }
}
