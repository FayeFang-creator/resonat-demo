import RealityKit
import Metal

/// Two open trouser legs become the left and right halves of the seat above the crotch.
@MainActor
final class FlareMesh {
    struct Vertex {
        var position: SIMD3<Float>
        var normal: SIMD3<Float> = [0, 0, 1]
        var uv: SIMD2<Float>
    }

    let mesh: LowLevelMesh
    private let ring = 48
    private var rest = [Vertex]()
    private var rows = 0
    weak var belt: Entity?

    init() throws {
        // Height, distance to midline, half width and depth in mm.
        let profile: [SIMD4<Float>] = [
            [0, 64, 42, 40], [4, 64, 42, 40], [38, 63, 38, 36],
            [102, 57, 28, 27], [140, 51, 22, 23], [153, 49, 23, 24],
            [165, 48, 22, 22], [210, 41, 27, 28], [264, 31, 31, 33],
            [290, 30, 30, 37], [326, 29, 29, 39], [371, 25, 25, 33]
        ]
        rows = (profile.count - 1) * 4 + 1
        var indices = [UInt32]()
        for side: Float in [-1, 1] {
            for j in 0..<rows {
                let i = min(j / 4, profile.count - 2)
                let t = Float(j - i * 4) / 4
                let p = (profile[i] * (1 - t) + profile[i + 1] * t) * 0.001
                let y = p.x
                let blend = min(1, max(0, (y - 0.264) / 0.055))
                let join = blend * blend * (3 - 2 * blend)
                let flare = max(0, 1 - y / 0.14)
                let knee = exp(-pow((y - 0.154) / 0.022, 2))
                for k in 0...ring {
                    let u = Float(k) / Float(ring)
                    let a = (2 * u - 1) * .pi
                    let fold = 1 + 0.065 * flare * cos(7 * a + y * 18) + 0.028 * knee * sin(3 * a + y * 330)
                    let x = (p.y + p.z * cos(a) * fold) * (1 - join) + join * 2 * p.z * cos(a / 2)
                    let z = p.w * (sin(a) * fold * (1 - join) + sin(a / 2) * join)
                    let hem = 0.0015 * flare * (1 + sin(5 * a))
                    let idx = UInt32(rest.count)
                    // Project the cloth across each half so the stripes continue through the hips.
                    let across = x / (p.y + p.z)
                    let stripe = 0.5 + (a > 0 ? 1 : -1) * 0.5 * (1 - across)
                    rest.append(Vertex(position: [side * x, y + hem, z], uv: [stripe, y / 0.371]))
                    if j + 1 < rows && k < ring {
                        let b = idx + 1, c = idx + UInt32(ring + 1), d = c + 1
                        indices += side > 0 ? [idx,c,b,b,c,d] : [idx,b,c,b,d,c]
                    }
                }
            }
        }
        let layout = MemoryLayout<Vertex>.self
        let desc = LowLevelMesh.Descriptor(vertexCapacity: rest.count, vertexAttributes: [
            .init(semantic: .position, format: .float3, offset: layout.offset(of: \Vertex.position)!),
            .init(semantic: .normal, format: .float3, offset: layout.offset(of: \Vertex.normal)!),
            .init(semantic: .uv0, format: .float2, offset: layout.offset(of: \Vertex.uv)!)
        ], vertexLayouts: [.init(bufferIndex: 0, bufferStride: layout.stride)], indexCapacity: indices.count)
        mesh = try LowLevelMesh(descriptor: desc)
        mesh.withUnsafeMutableIndices { bytes in indices.withUnsafeBytes { bytes.copyMemory(from: $0) } }
        mesh.parts.replaceAll([.init(indexCount: indices.count, bounds: .init(min: [-0.17,-0.01,-0.14], max: [0.17,0.42,0.14]))])
        pose(phase: 0, mix: 0)
    }

    func pose(phase: Float, mix: Float) {
        let hip = SIMD3<Float>(0.023 * sin(phase), -0.009 * pow(cos(phase), 2), 0) * mix
        let twist = 0.17 * sin(phase - 0.45) * mix
        let roll = -0.13 * sin(phase + 0.3) * mix
        let pivot = SIMD3<Float>(0, 0.37, 0)
        let rotation = simd_quatf(angle: roll, axis: [0, 0, 1]) * simd_quatf(angle: twist, axis: [0, 1, 0])
        belt?.position = hip + pivot - rotation.act(pivot)
        belt?.orientation = rotation
        let w = ring + 1
        mesh.withUnsafeMutableBytes(bufferIndex: 0) { raw in
            let v = raw.bindMemory(to: Vertex.self)
            for leg in 0...1 {
                let side: Float = leg == 0 ? -1 : 1
                let start = leg * rows * w
                for j in 0..<rows {
                    let row = start + j * w
                    let y = rest[row].uv.y * 0.371
                    let lower = max(0, 1 - y / 0.265)
                    let sway = min(1, y / 0.264)
                    let knee = sin(.pi * lower)
                    // Each foot lands on alternate beats. Loose hems trail the knee.
                    let t = phase - 0.38 * lower * lower
                    let step = max(0, side * sin(t))
                    let lift = step * step * mix
                    let kick = (0.068 * lower + 0.035 * knee) * lift
                    let swing = 0.02 * sin(t - 0.4) * lower * mix
                    let shift = hip * sway + SIMD3(swing + side * 0.015 * lift * lower, 0.045 * lift * lower, kick)
                    let turn = simd_quatf(angle: roll * sway * sway, axis: [0, 0, 1])
                        * simd_quatf(angle: twist * sway, axis: [0, 1, 0])
                    let ripple = 0.1 * lower * lower * mix * sin(2 * t - 0.8)
                    for k in 0...ring {
                        var vertex = rest[row + k]
                        vertex.position.z *= 1 + ripple
                        vertex.position.y += vertex.position.z * 0.32 * lower * lift
                        vertex.position = turn.act(vertex.position - pivot) + pivot + shift
                        v[row + k] = vertex
                    }
                }
                for j in 0..<rows {
                    let row = start + j * w
                    for k in 0...ring {
                        let i = row + k
                        let across = v[row + min(k + 1, ring)].position - v[row + max(k - 1, 0)].position
                        let up = v[j == rows - 1 ? i : i+w].position - v[j == 0 ? i : i-w].position
                        v[i].normal = side * simd_normalize(simd_cross(up, across))
                    }
                }
            }
        }
    }
}
