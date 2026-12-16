import RealityKit
import UIKit

/// Small building blocks for the hand-built objects: rods between two points, rings facing a
/// direction, lathed and swept parts laid along any axis, and a few shared finishes.
@MainActor
enum Craft {
    /// A round-ended rod from `a` to `b`.
    static func rod(_ a: SIMD3<Float>, _ b: SIMD3<Float>, radius r: Float, _ m: any RealityKit.Material) -> ModelEntity {
        let d = b - a
        let len = max(simd_length(d), 0.0001)
        let e = ModelEntity(mesh: .generateBox(width: 2 * r, height: len + 2 * r, depth: 2 * r, cornerRadius: r * 0.999),
                            materials: [m])
        e.position = (a + b) / 2
        e.orientation = simd_quatf(from: [0, 1, 0], to: d / len)
        return e
    }

    /// A ring (torus) whose hole faces `axis`.
    static func ring(major: Float, minor: Float, _ m: any RealityKit.Material, at p: SIMD3<Float>,
                     axis: SIMD3<Float> = [0, 1, 0]) -> ModelEntity? {
        guard let mesh = BalloonSkin.torus(major: major, minor: minor, around: 40, tube: 12) else { return nil }
        let e = ModelEntity(mesh: mesh, materials: [m])
        e.position = p
        e.orientation = simd_quatf(from: [0, 1, 0], to: simd_normalize(axis))
        return e
    }

    /// A lathed part (profile of [radius, height]) whose axis points along `axis`.
    static func turned(_ profile: [SIMD2<Float>], _ m: any RealityKit.Material, at p: SIMD3<Float>,
                       axis: SIMD3<Float> = [0, 1, 0], ring: Int = 48, steps: Int = 6) -> ModelEntity? {
        guard let mesh = BalloonSkin.lathe(profile, ring: ring, steps: steps) else { return nil }
        let e = ModelEntity(mesh: mesh, materials: [m])
        e.position = p
        e.orientation = simd_quatf(from: [0, 1, 0], to: simd_normalize(axis))
        return e
    }

    /// A flat disc facing `axis`.
    static func disc(radius: Float, thickness: Float, _ m: any RealityKit.Material, at p: SIMD3<Float>,
                     axis: SIMD3<Float> = [0, 0, 1]) -> ModelEntity {
        let e = ModelEntity(mesh: .generateCylinder(height: thickness, radius: radius), materials: [m])
        e.position = p
        e.orientation = simd_quatf(from: [0, 1, 0], to: simd_normalize(axis))
        return e
    }

    static func box(_ w: Float, _ h: Float, _ d: Float, _ r: Float, _ m: any RealityKit.Material,
                    _ p: SIMD3<Float>) -> ModelEntity {
        let e = ModelEntity(mesh: .generateBox(width: w, height: h, depth: d, cornerRadius: min(r, min(w, h, d) / 2 * 0.999)),
                            materials: [m])
        e.position = p
        return e
    }

    static func light(_ model: Entity, exposure: Float) {
        guard let studio else { return }
        model.components.set(ImageBasedLightComponent(source: .single(studio), intensityExponent: exposure))
        model.components.set(ImageBasedLightReceiverComponent(imageBasedLight: model))
    }

    // One shared panorama. Broad key, narrow rim and a warm bounce below the horizon.
    private static let studio: EnvironmentResource? = {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 512, height: 256), format: format).image { context in
            func panel(_ hex: String, _ x: Int, _ y: Int, _ w: Int, _ h: Int) {
                UIColor(hex: hex).setFill()
                context.fill(CGRect(x: x, y: y, width: w, height: h))
            }
            panel("#292936", 0, 0, 512, 256)
            panel("#433631", 0, 154, 512, 102)
            panel("#FFF5E7", 145, 42, 84, 76)
            panel("#DFEFFF", 372, 52, 30, 96)
            panel("#807B74", 0, 0, 512, 29)
        }
        guard let map = image.cgImage else { return nil }
        return try? EnvironmentResource(equirectangular: map)
    }()

    // MARK: finishes

    static func plastic(_ hex: String, roughness: Float = 0.35, clearcoat: Float = 0.4) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: UIColor(hex: hex))
        m.roughness = .init(floatLiteral: roughness)
        m.clearcoat = .init(floatLiteral: clearcoat)
        m.clearcoatRoughness = 0.15
        return m
    }

    static func metal(_ hex: String, roughness: Float = 0.15) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: UIColor(hex: hex))
        m.metallic = 1.0
        m.roughness = .init(floatLiteral: roughness)
        return m
    }

    static func rubber(_ hex: String) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: UIColor(hex: hex))
        m.roughness = 0.85
        return m
    }

    static func glass(_ hex: String, opacity: Float, glow: Float = 0) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: UIColor(hex: hex))
        m.roughness = 0.04
        m.clearcoat = 1.0
        m.clearcoatRoughness = 0.02
        if glow > 0 {
            m.emissiveColor = .init(color: UIColor(hex: hex))
            m.emissiveIntensity = .init(floatLiteral: glow)
        }
        m.blending = .transparent(opacity: .init(floatLiteral: opacity))
        return m
    }
}
