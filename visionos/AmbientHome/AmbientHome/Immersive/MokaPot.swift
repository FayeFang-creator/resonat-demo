import RealityKit
import UIKit

@MainActor
enum MokaPot {
    /// Profiles in millimetres. Keep the 24 cm height and steam marker of the original pot.
    static func make(red: Bool) -> Entity {
        let pot = Entity()
        let steel = Craft.metal("#F4F2EF", roughness: 0.2)
        let paint = Craft.plastic(red ? "#B50820" : "#FFCE14", roughness: red ? 0.23 : 0.32, clearcoat: 0.65)
        let grip = Craft.plastic(red ? "#950B1F" : "#E8323D", roughness: 0.33)
        let dark = Craft.rubber("#331C1D")
        func turn(_ profile: [SIMD2<Float>], _ material: PhysicallyBasedMaterial) {
            if let part = Craft.turned(profile.map { $0 * 0.001 }, material, at: .zero, ring: 72, steps: 3) {
                pot.addChild(part)
            }
        }
        if red {
            let sections: [[SIMD2<Float>]] = [
                [[0, 0], [59, 0], [60, 1], [49, 79], [48, 81], [41, 84], [0, 84]],
                [[0, 112], [47, 112], [49, 114], [57, 199], [56, 200], [0, 200]],
                [[0, 201], [58, 201], [57, 203], [7, 215], [0, 215]],
                [[0, 215], [6, 215], [11, 237], [0, 240]]
            ]
            for section in sections {
                if let mesh = octagon(section) { pot.addChild(ModelEntity(mesh: mesh, materials: [paint])) }
            }
            turn([[40, 81], [39, 88], [40, 91], [43, 92], [43, 110], [42, 113]], paint)
            turn([[52, 199], [52, 202]], dark)
            let path: [SIMD3<Float>] = [[48, 178, 0], [64, 184, 0], [81, 198, 0], [92, 196, 0],
                                         [106, 179, 0], [98, 156, 0], [87, 126, 0], [80, 107, 0], [64, 105, 0]]
            WinterScenes.addTube(path.map { $0 * 0.001 }, radius: 0.009, grip, to: pot)
            pot.addChild(Craft.disc(radius: 0.004, thickness: 0.009, steel, at: [0.047, 0.074, 0], axis: [1, 0, 0]))
        } else {
            turn([[0, 0], [45, 0], [50, 1], [51, 4], [46, 46], [41, 73], [39, 76], [36, 77], [36, 81]], steel)
            turn([[0, 80], [36, 80], [39, 82], [40, 99], [46, 184], [46, 188], [44, 189], [0, 189]], paint)
            turn([[0, 189], [41, 189], [46, 190], [46, 194], [42, 200], [28, 210], [9, 218], [0, 219]], steel)
            let blue = Craft.plastic("#007EBA", roughness: 0.27)
            turn([[8, 216], [7, 219], [4, 222]], blue)
            pot.addChild(ObjectFactory.part(.generateSphere(radius: 0.010), blue, at: [0, 0.230, 0]))
            let handle = Craft.box(0.019, 0.106, 0.023, 0.004, grip, [-0.084, 0.153, 0])
            handle.orientation = simd_quatf(angle: -0.055, axis: [0, 0, 1])
            pot.addChild(handle)
            pot.addChild(Craft.box(0.043, 0.023, 0.021, 0.004, grip, [-0.062, 0.182, 0]))
        }

        let side: Float = red ? -1 : 1
        let hinge: SIMD3<Float> = red ? [0.064, 0.199, 0] : [-0.056, 0.19, 0]
        pot.addChild(Craft.box(0.029, 0.012, 0.018, 0.003, red ? grip : steel, hinge))
        pot.addChild(Craft.disc(radius: 0.003, thickness: 0.020, steel, at: hinge, axis: [0, 0, 1]))
        let lip: SIMD4<Float> = red ? [68, 199, 17, 13] : [54, 188, 14, 13]
        let channel: [SIMD4<Float>] = red
            ? [[44, 144, 4, 9], [51, 173, 13, 17], [59, 193, 15, 16], lip]
            : [[38, 139, 4, 10], [44, 160, 11, 16], lip]
        if let mesh = BalloonSkin.sweep(channel.map { $0 * 0.001 }, ring: 32) {
            let spout = ModelEntity(mesh: mesh, materials: [paint])
            spout.orientation = simd_quatf(angle: red ? .pi : 0, axis: [0, 1, 0])
            pot.addChild(spout)
        }
        let mouth = Craft.disc(radius: lip.w * 0.001, thickness: 0.001, steel,
                               at: [side * lip.x * 0.001, lip.y * 0.001, 0], axis: [0, 1, 0])
        mouth.scale.x = lip.z / lip.w
        mouth.name = "spout"
        mouth.addChild(Craft.disc(radius: lip.w * 0.00087, thickness: 0.0005, dark,
                                  at: [0, 0.0006, 0], axis: [0, 1, 0]))
        pot.addChild(mouth)
        Craft.light(pot, exposure: 2.55)
        return pot
    }

    /// Separate panels keep the reflections flat across each face.
    private static func octagon(_ profile: [SIMD2<Float>]) -> MeshResource? {
        var positions = [SIMD3<Float>]()
        var indices = [UInt32]()
        for i in 0..<8 {
            let angle = Float(i) * .pi / 4 - .pi / 8
            for (p, q) in zip(profile, profile.dropFirst()) {
                let start = UInt32(positions.count)
                for point in [p, q] {
                    for a in [angle, angle + .pi / 4] {
                        positions.append(SIMD3(cos(a) * point.x, point.y, sin(a) * point.x) * 0.001)
                    }
                }
                if p.x > 0 { indices += [start, start + 2, start + 1] }
                if q.x > 0 { indices += [start + 1, start + 2, start + 3] }
            }
        }
        var mesh = MeshDescriptor(name: "Enamel panels")
        mesh.positions = .init(positions)
        mesh.primitives = .triangles(indices)
        return try? MeshResource.generate(from: [mesh])
    }
}
