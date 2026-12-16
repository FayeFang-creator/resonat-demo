import ARKit
import Foundation
import QuartzCore
import RealityKit

/// Matches the virtual objects to the real home.
///
/// Placing: you carry each object to a real table / shelf / counter and let go. It snaps
/// down onto the surface ARKit sees underneath, stands upright, and is pinned there with a
/// WorldAnchor. visionOS keeps world anchors between launches (per room), so the next time
/// you open the app every object comes back to the spot you chose.
///
/// Headset only: the simulator has no world tracking, so there it falls back to the
/// layout in home_scene.json.
@MainActor
@Observable
final class HomeAnchors {
    static var isSupported: Bool { WorldTrackingProvider.isSupported }

    /// Keys ("room/object") that have a saved spot in the real home.
    private(set) var placedKeys: Set<String> = []
    private(set) var running = false
    var status: String?

    /// Called when a saved spot is (re)found, so the immersive view can move the object there.
    @ObservationIgnored var onPlaced: ((String, simd_float4x4) -> Void)?

    @ObservationIgnored private let session = ARKitSession()
    @ObservationIgnored private let world = WorldTrackingProvider()
    @ObservationIgnored private let planes = PlaneDetectionProvider(alignments: [.horizontal])
    @ObservationIgnored private var anchorsByKey: [String: WorldAnchor] = [:]
    @ObservationIgnored private var surfaces: [UUID: PlaneAnchor] = [:]
    /// anchor id → object key, persisted so saved anchors can be matched on the next launch.
    @ObservationIgnored private var keyForAnchor: [String: String] =
        UserDefaults.standard.dictionary(forKey: "homeAnchors") as? [String: String] ?? [:]

    func start() async {
        guard Self.isSupported, !running else { return }
        var providers: [any DataProvider] = [world]
        if PlaneDetectionProvider.isSupported { providers.append(planes) }
        do {
            try await session.run(providers)
            running = true
        } catch {
            status = "World tracking unavailable: \(error.localizedDescription)"
            return
        }
        Task { for await update in world.anchorUpdates { handle(update) } }
        if PlaneDetectionProvider.isSupported {
            Task {
                for await update in planes.anchorUpdates {
                    switch update.event {
                    case .removed: surfaces[update.anchor.id] = nil
                    default: surfaces[update.anchor.id] = update.anchor
                    }
                }
            }
        }
    }

    func headTransform() -> simd_float4x4? {
        guard running else { return nil }
        return world.queryDeviceAnchor(atTimestamp: CACurrentMediaTime())?.originFromAnchorTransform
    }

    /// Pin an object where it was let go. Returns the final (snapped, upright) transform.
    func place(_ key: String, at transform: simd_float4x4) async -> simd_float4x4 {
        let pinned = upright(snapToSurface(transform))
        guard running else { return pinned }
        if let old = anchorsByKey[key] {
            keyForAnchor[old.id.uuidString] = nil
            try? await world.removeAnchor(old)
        }
        let anchor = WorldAnchor(originFromAnchorTransform: pinned)
        keyForAnchor[anchor.id.uuidString] = key
        anchorsByKey[key] = anchor
        placedKeys.insert(key)
        save()
        do {
            try await world.addAnchor(anchor)
            status = nil
        } catch {
            status = "Couldn't save that spot: \(error.localizedDescription)"
        }
        return pinned
    }

    func resetAll() async {
        for anchor in anchorsByKey.values { try? await world.removeAnchor(anchor) }
        anchorsByKey = [:]
        keyForAnchor = [:]
        placedKeys = []
        save()
    }

    // MARK: Private

    private func handle(_ update: AnchorUpdate<WorldAnchor>) {
        let anchor = update.anchor
        guard let key = keyForAnchor[anchor.id.uuidString] else {
            // A leftover from an older arrangement: clean it up.
            if update.event == .added { Task { try? await world.removeAnchor(anchor) } }
            return
        }
        switch update.event {
        case .added, .updated:
            anchorsByKey[key] = anchor
            placedKeys.insert(key)
            if anchor.isTracked { onPlaced?(key, anchor.originFromAnchorTransform) }
        case .removed:
            if anchorsByKey[key]?.id == anchor.id {
                anchorsByKey[key] = nil
                placedKeys.remove(key)
            }
        }
    }

    private func save() {
        UserDefaults.standard.set(keyForAnchor, forKey: "homeAnchors")
    }

    /// Drop onto the highest horizontal surface just below the point (table, shelf, floor).
    private func snapToSurface(_ m: simd_float4x4) -> simd_float4x4 {
        let p = SIMD3(m.columns.3.x, m.columns.3.y, m.columns.3.z)
        var bestY: Float?
        for plane in surfaces.values {
            let local = plane.originFromAnchorTransform.inverse * SIMD4(p, 1)
            let w = plane.geometry.extent.width / 2 + 0.05
            let h = plane.geometry.extent.height / 2 + 0.05
            guard abs(local.x) < w, abs(local.z) < h else { continue }
            let y = plane.originFromAnchorTransform.columns.3.y
            guard y <= p.y + 0.05, y >= p.y - 0.4 else { continue }
            if bestY == nil || y > bestY! { bestY = y }
        }
        var out = m
        if let y = bestY { out.columns.3.y = y }
        return out
    }

    /// Keep only the turn around the vertical axis, so objects always stand up straight.
    private func upright(_ m: simd_float4x4) -> simd_float4x4 {
        let f = SIMD2(m.columns.2.x, m.columns.2.z)
        let yaw = simd_length(f) > 0.001 ? atan2(f.x, f.y) : 0
        var out = simd_float4x4(simd_quatf(angle: yaw, axis: [0, 1, 0]))
        out.columns.3 = SIMD4(m.columns.3.x, m.columns.3.y, m.columns.3.z, 1)
        return out
    }
}
