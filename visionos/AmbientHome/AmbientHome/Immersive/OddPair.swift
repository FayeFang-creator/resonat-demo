import RealityKit
import UIKit

@MainActor
enum OddPair {
    static func make(moss: Bool) -> Entity {
        let root = Entity()
        root.name = PulseComponent.beatTarget
        root.components.set(PulseComponent(style: .character, phase: moss ? 0 : 1.3))
        if moss { hair(on: root) } else { stone(on: root) }
        let ivory = Craft.plastic("#FFF8F3", roughness: 0.42)
        let ink = Craft.plastic("#171322", roughness: 0.2)
        for side: Float in [-1, 1] {
            let at: SIMD3<Float> = moss ? [side * 0.022, 0.239, 0.051] : [side * 0.017, 0.201, 0.067]
            let radius: Float = moss ? 0.007 : 0.006
            let eye = ObjectFactory.part(.generateSphere(radius: radius), ivory, at: at)
            eye.name = "eye"
            let pupil = ObjectFactory.part(.generateSphere(radius: 0.00165), ink, at: [0, 0, radius])
            pupil.name = "pupil"
            eye.addChild(pupil)
            root.addChild(eye)
            if !moss {
                let brow = Entity()
                brow.name = "brow"
                brow.position = at + [0, 0.012, 0.001]
                WinterScenes.addTube([[-0.009,0,0], [0,0.002,0], [0.009,0,0]], radius: 0.0032,
                                     Craft.rubber("#E6D8D2"), to: brow)
                root.addChild(brow)
            }
        }
        let pink = Craft.plastic("#DF9C9C", roughness: 0.68, clearcoat: 0.06)
        if moss {
            let profile: [SIMD4<Float>] = [[0,-108,0,0], [0,-105,13,11], [0,-96,22,20],
                                            [0,-85,24,21], [0,-53,18,16], [0,-21,10,9], [0,-8,6,6], [0,0,0,0]]
            if let mesh = BalloonSkin.sweep(profile.map { $0 * 0.001 }, ring: 48, centreZ: 0) {
                let nose = ObjectFactory.part(mesh, pink, at: [0, 0.24, 0.041])
                nose.orientation = simd_quatf(angle: -0.245, axis: [1,0,0])
                nose.name = "nose"
                root.addChild(nose)
            }
        } else {
            let lips = Entity()
            lips.name = "lips"
            lips.position = [0, 0.157, 0.072]
            lips.addChild(Craft.rod([-0.008,0,0], [0.008,0,0], radius: 0.0029, pink))
            lips.addChild(Craft.rod([-0.006,-0.0045,0], [0.006,-0.0045,0], radius: 0.0026, pink))
            root.addChild(lips)
        }
        Craft.light(root, exposure: 2.45)
        return root
    }

    /// The dark undercoat fills gaps between individually tapered locks.
    private static func hair(on root: Entity) {
        let profile: [SIMD2<Float>] = [[0,0],[73,0],[81,8],[73,54],[60,123],[50,193],
                                       [48,243],[43,266],[30,284],[15,293],[0,295]]
        var silk = PhysicallyBasedMaterial()
        // A narrow ridge along each fibre breaks the broad reflection into fine highlights.
        let fibres = (0..<512).map { x in Float((x * 7321 ^ x * 179) % 97) / 97 }
        silk.baseColor = .init(tint: .white, texture: WinterScenes.texture("mossYarn", 512, { x,y,_ in
            let fuzz = Float((x * 37 ^ y * 151) % 79) / 79
            let shade = 0.36 + fibres[x] * 0.83 + fuzz * 0.2
            let lock = 0.88 + 0.12 * sin(Float(x) * 0.27 + Float(y) * 0.006)
            return SIMD3<Float>(0.075, 0.53, 0.37) * shade * lock
        }).map { WinterScenes.repeating($0) })
        silk.normal = .init(texture: WinterScenes.texture("mossRidges", 512, { x,_,n in
            let slope = fibres[(x + n - 1) % n] - fibres[(x + 1) % n]
            return simd_normalize(SIMD3<Float>(slope * 0.85, 0, 1)) * 0.5 + 0.5
        }, semantic: .normal).map { WinterScenes.repeating($0) })
        silk.sheen = .init(tint: UIColor(hex: "#499F78"))
        silk.roughness = 0.57
        silk.faceCulling = .none
        if let core = Craft.turned(profile.map { $0 * 0.001 }, silk, at: .zero, ring: 80) {
            var shadow = silk
            shadow.baseColor.tint = UIColor(hex: "#94AE9F")
            core.model?.materials = [shadow]
            root.addChild(core)
        }
        var rng = BalloonSkin.Rng(s: 83)
        // Each layer has a pivot at the crown. The ends move much further than the roots.
        for layer in 0..<7 {
            var positions = [SIMD3<Float>](), normals = [SIMD3<Float>]()
            var uv = [SIMD2<Float>](), indices = [UInt32]()
            for strand in 0..<96 {
                let a = (Float(strand) + rng.next()) * 2 * .pi / 96
                let u = rng.next(), width = 0.004 + 0.015 * rng.next()
                let drop = pow(rng.next(), 2) * 0.018
                let wave = rng.next() * 6.28
                let depth = 0.001 + rng.next() * 0.005
                let rows = 24
                for j in 0...rows {
                    let t = Float(j) / Float(rows)
                    let angle = min(1, t * 3) * .pi * 0.5
                    let fall = max(0, (t * 3 - 1) / 2)
                    let y = 0.243 + 0.055 * cos(angle) - fall * (0.243 - drop)
                    let flyaway = 0.0025 * sin(wave + fall * 9) * fall
                    let radius = (0.048 + depth) * sin(angle) + 0.019 * fall + 0.033 * pow(fall, 3) + flyaway
                    let bend = 0.039 * sin(7 * t + wave) * t + 0.025 * sin(17 * t + wave) * fall
                    let taper = 1 - 0.93 * pow(t, 24)
                    let index = UInt32(positions.count)
                    for edge: Float in [-1,1] {
                        let theta = a + bend + width * taper * edge
                        positions.append([radius * sin(theta), y - 0.27, radius * cos(theta)])
                        let roll = theta + 0.29 * edge + 0.14 * sin(wave + t * 9)
                        normals.append(simd_normalize([sin(roll) * sin(angle), cos(angle) + 0.18 * fall, cos(roll) * sin(angle)]))
                        uv.append([u + edge * 0.006, t])
                    }
                    if j < rows { indices += [index,index+2,index+1,index+1,index+2,index+3] }
                }
            }
            var desc = MeshDescriptor(name: "Fine strands")
            desc.positions = .init(positions)
            desc.normals = .init(normals)
            desc.textureCoordinates = .init(uv)
            desc.primitives = .triangles(indices)
            if let mesh = try? MeshResource.generate(from: [desc]) {
                let lock = ObjectFactory.part(mesh, silk, at: [0, 0.27, 0])
                lock.name = "hair"
                lock.position.z = Float(layer - 3) * 0.00015
                root.addChild(lock)
            }
        }
    }

    private static func stone(on root: Entity) {
        var clay = PhysicallyBasedMaterial()
        clay.roughness = 0.73
        // Sparse pits and fine mineral grains use the same height field for colour and relief.
        let size = 512
        var random = BalloonSkin.Rng(s: 751)
        let heights: [Float] = (0..<(size * size)).map { _ in
            let r = random.next()
            return r < 0.01 ? -0.51 : (r - 0.5) * 0.16
        }
        clay.baseColor = .init(tint: .white, texture: WinterScenes.texture("mineral", size, { x,y,n in
            let h = heights[y * n + x]
            let u = Float(x) * 0.034, v = Float(y) * 0.029
            let vein = sin(u + 1.8 * cos(v + sin(u * 2))) * cos(v + 0.4 * sin(u * 5))
            let patch = max(0, vein + 0.3 + 2.5 * h)
            let stone = SIMD3<Float>(0.56, 0.572, 0.51) + SIMD3<Float>(0.073, 0.031, 0.013) * patch
            return stone * (1 + h)
        }).map { .init($0) })
        clay.normal = .init(texture: WinterScenes.texture("mineralPores", size, { x,y,n in
            let i = y * n + x
            let dx = heights[y * n + (x + n - 1) % n] - heights[y * n + (x + 1) % n]
            let dy = heights[(i + n) % heights.count] - heights[(i + heights.count - n) % heights.count]
            return simd_normalize(SIMD3<Float>(dx, dy, 1.15)) * 0.5 + 0.5
        }, semantic: .normal).map { .init($0) })
        // Irregular rings keep the silhouette asymmetric. Split normals at each facet.
        func rock(_ rings: [SIMD4<Float>], seed: UInt32) {
            let middle = (rings[0].y + rings[rings.count - 1].y) / 2
            var rng = BalloonSkin.Rng(s: seed)
            var p = [SIMD3<Float>](), n = [SIMD3<Float>](), uv = [SIMD2<Float>]()
            var previous = [SIMD3<Float>]()
            for (j, ring) in rings.enumerated() {
                var current = [SIMD3<Float>]()
                for k in 0..<9 {
                    let a = Float(k) * 2 * .pi / 9 + 0.13 * sin(Float(j)) + 0.08 * rng.next()
                    let r = 0.94 + 0.12 * rng.next()
                    let dy = j == 0 || j == rings.count - 1 ? 0 : 17 * (rng.next() - 0.5)
                    current.append([ring.x + ring.z * r * sin(a), ring.y + dy, ring.w * r * cos(a)])
                }
                if j > 0 {
                    for k in 0..<9 {
                        let next = (k + 1) % 9
                        let a = previous[k], b = previous[next], c = current[k], d = current[next]
                        for tri in [[a,b,c],[b,d,c]] {
                            let normal = simd_cross(tri[1] - tri[0], tri[2] - tri[0])
                            guard simd_length_squared(normal) > 0.001 else { continue }
                            let face = simd_abs(normal)
                            let center = (tri[0] + tri[1] + tri[2]) / 3
                            let flat = simd_normalize(normal)
                            // Blend only the rim of a facet toward its neighbouring faces.
                            let inner = tri.map { $0 + (center - $0) * 0.16 }
                            func vertex(_ point: SIMD3<Float>, edge: Bool) {
                                p.append(point * 0.001)
                                let radial = SIMD3<Float>(point.x, (point.y - middle) * 0.68, point.z)
                                let smooth = simd_normalize(radial)
                                n.append(edge ? simd_normalize(flat * 0.74 + smooth * 0.26) : flat)
                                let u = face.x > face.z ? point.z : point.x
                                let v = face.y > max(face.x, face.z) ? (face.x > face.z ? point.x : point.z) + 115 : point.y
                                uv.append([(u + 115) / 230, v / 305])
                            }
                            for i in 0..<3 {
                                let j = (i + 1) % 3
                                vertex(tri[i], edge: true)
                                vertex(tri[j], edge: true)
                                vertex(inner[i], edge: false)
                                vertex(inner[i], edge: false)
                                vertex(tri[j], edge: true)
                                vertex(inner[j], edge: false)
                            }
                            for point in inner { vertex(point, edge: false) }
                        }
                    }
                }
                previous = current
            }
            var desc = MeshDescriptor(name: "Weathered stone")
            desc.positions = .init(p)
            desc.normals = .init(n)
            desc.textureCoordinates = .init(uv)
            desc.primitives = .triangles(p.indices.map(UInt32.init))
            if let mesh = try? MeshResource.generate(from: [desc]) {
                root.addChild(ModelEntity(mesh: mesh, materials: [clay]))
            }
        }
        rock([[0,0,0,0],[0,0,97,74],[0,22,89,69],[0,44,69,55],[0,64,35,38],[0,65,0,0]], seed: 33)
        rock([[0,37,0,0],[0,40,47,51],[6,80,85,66],[-2,148,82,72],[-6,217,72,65],
              [0,257,58,50],[6,286,32,28],[7,300,0,0]], seed: 75)
    }

    static func pose(_ root: Entity, phase t: Float, mix: Float) {
        func glance(_ phase: Float) -> Float {
            tanh(4 * sin(phase * 0.25 + 0.35 * sin(phase * 0.5))) * mix
        }
        let look = glance(t)
        var layer: Float = 0
        for part in root.children {
            switch part.name {
            case "hair":
                let wind = 0.029 * sin(0.5 * t - layer * 0.33) + 0.013 * sin(t + layer)
                part.orientation = simd_quatf(angle: wind * mix, axis: [0,0,1])
                layer += 1
            case "eye":
                part.orientation = simd_quatf(angle: 0.52 * look, axis: [0,1,0])
                    * simd_quatf(angle: 0.13 * sin(t * 0.55) * mix, axis: [1,0,0])
            case "nose":
                part.orientation = simd_quatf(angle: 0.078 * glance(t - 0.85), axis: [0,0,1])
                    * simd_quatf(angle: -0.245, axis: [1,0,0])
            case "brow":
                let side: Float = part.position.x < 0 ? -1 : 1
                part.position.y = 0.213 + 0.004 * max(0, side * look)
                part.orientation = simd_quatf(angle: side * 0.16 * look, axis: [0,0,1])
            case "lips":
                part.position.x = 0.003 * glance(t - 1.2)
                part.scale.x = 1 - 0.18 * mix * pow(sin(t), 4)
            default: break
            }
        }
    }
}
