import RealityKit
import UIKit

/// Makes the imported bouquets' petals read as petals rather than glossy beads.
///
/// In the vase models most petals are a unit sphere squashed by its node's scale, painted in a
/// clear-coated colour, so they look like shiny plastic lozenges. Here each of those spheres becomes
/// a thin, cupped, double-sided petal blade in the same footprint, and every petal (the lilies'
/// sculpted ones too) gets a soft material: no clear coat, a velvety sheen, a faint glow as if
/// light came through it, and a texture with fine veins that deepens toward the base and pales
/// at the rim.
@MainActor
enum Petals {
    static func refine(_ root: Entity) {
        func walk(_ e: Entity, inPetal: Bool) {
            let isPetal = inPetal || e.name.lowercased().hasPrefix("petal")
            if isPetal, var model = e.components[ModelComponent.self] {
                let colour = Self.colour(of: model.materials.first)
                let ext = model.mesh.bounds.extents
                // a unit sphere (the squashed-bead petals): swap in a real blade
                if abs(ext.x - 2) < 0.05, abs(ext.y - 2) < 0.05, abs(ext.z - 2) < 0.05, let blade {
                    model.mesh = blade
                }
                model.materials = [material(colour)]
                e.components.set(model)
            }
            for c in e.children { walk(c, inPetal: isPetal) }
        }
        walk(root, inPetal: false)
    }

    private static func colour(of m: (any RealityKit.Material)?) -> UIColor {
        if let pbr = m as? PhysicallyBasedMaterial { return pbr.baseColor.tint }
        if let s = m as? SimpleMaterial { return s.color.tint }
        return UIColor(red: 0.8, green: 0.2, blue: 0.2, alpha: 1)
    }

    private static var materials: [String: PhysicallyBasedMaterial] = [:]

    private static func material(_ colour: UIColor) -> PhysicallyBasedMaterial {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        colour.getRed(&r, green: &g, blue: &b, alpha: &a)
        let key = String(format: "%.3f%.3f%.3f", r, g, b)
        if let m = materials[key] { return m }
        var m = PhysicallyBasedMaterial()
        // a touch brighter than the imported colour, which was tuned for a clear-coated bead
        let lift: CGFloat = 1.12
        let base = UIColor(red: min(r * lift, 1), green: min(g * lift, 1), blue: min(b * lift, 1), alpha: 1)
        m.baseColor = .init(tint: base, texture: BalloonSkin.texture(.petal, .color).map { .init($0) })
        m.roughness = 0.62
        m.metallic = 0.0
        m.specular = 0.25
        m.clearcoat = 0.0
        // velvet: a pale sheen at grazing angles
        m.sheen = .init(tint: UIColor(red: min(r + 0.35, 1), green: min(g + 0.3, 1), blue: min(b + 0.3, 1), alpha: 1))
        // light through the petal
        m.emissiveColor = .init(color: base)
        m.emissiveIntensity = 0.12
        m.faceCulling = .none
        materials[key] = m
        return m
    }

    /// A petal blade in the unit square the sphere filled: width along x, length along z, thin
    /// along y. Slightly teardrop-shaped, cupped across and curled along its length, with a soft
    /// ruffle at the rim. One surface, seen from both sides.
    private static let blade: MeshResource? = {
        let nu = 16, nv = 24
        var pos = [SIMD3<Float>](), uv = [SIMD2<Float>]()
        for j in 0...nv {
            let v = Float(j) / Float(nv)                 // 0 = base, 1 = tip
            let z = v * 2 - 1
            // outline: narrow at the base, widest past the middle, round at the tip
            let half = (1 - z * z).squareRoot() * (0.72 + 0.28 * v) + (j == 0 || j == nv ? 0.0 : 0.02)
            for i in 0...nu {
                let u = Float(i) / Float(nu)
                let x = (u * 2 - 1) * half
                let across = half > 0.001 ? x / half : 0
                var y = 0.55 * across * across            // cupped across
                y += 0.35 * (v - 0.5) * (v - 0.5) * 2     // curled along its length
                y += 0.12 * sin(u * 9 + v * 4) * abs(across) * v   // ruffled rim toward the tip
                pos.append([x, y - 0.5, z])
                uv.append([u, v])
            }
        }
        let w = nu + 1
        var nor = [SIMD3<Float>]()
        for j in 0...nv {
            for i in 0...nu {
                let ex = pos[j * w + min(i + 1, nu)] - pos[j * w + max(i - 1, 0)]
                let ez = pos[min(j + 1, nv) * w + i] - pos[max(j - 1, 0) * w + i]
                let n = simd_cross(ez, ex)
                nor.append(simd_length(n) > 1e-9 ? simd_normalize(n) : [0, 1, 0])
            }
        }
        var idx = [UInt32]()
        for j in 0..<nv {
            for i in 0..<nu {
                let a = UInt32(j * w + i), b = UInt32(j * w + i + 1)
                let c = UInt32((j + 1) * w + i), d = UInt32((j + 1) * w + i + 1)
                idx += [a, b, c, b, d, c]
            }
        }
        var desc = MeshDescriptor(name: "petal")
        desc.positions = MeshBuffers.Positions(pos)
        desc.normals = MeshBuffers.Normals(nor)
        desc.textureCoordinates = MeshBuffers.TextureCoordinates(uv)
        desc.primitives = .triangles(idx)
        return try? MeshResource.generate(from: [desc])
    }()
}
