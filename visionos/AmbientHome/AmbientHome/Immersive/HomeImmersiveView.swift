import ARKit
import QuartzCore
import RealityKit
import SwiftUI

/// The home, in passthrough (mixed immersion). Rooms are "islands" placed around you; in the
/// simulator they use the layout in home_scene.json. On a headset the next step is to anchor each
/// room to the real one (see WORKFLOW.md, step 3).
///
/// Interaction:
///   enter / walk up / look at → that object plays, comes alive, and its card appears above it:
///                               song, artist and one "Because …" line (head direction first,
///                               else the nearest within reach; headset only)
///   pinch the card or object  → the details unfold: why this, about the song, keep / not here /
///                               next, style
///   snow globe                → pick it up and shake it for a new song
struct HomeImmersiveView: View {
    @Environment(AppModel.self) private var model
    @State private var subscriptions: [EventSubscription] = []
    @State private var shake = ShakeDetector()
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        RealityView { content, attachments in
            model.immersiveOpen = true   // before the objects are built, so they know what to show
            let home = Entity()
            home.name = "home"
            // Simulator aid: the camera can't turn, so turn the house instead
            // (`simctl launch … -homeYawDegrees 50` brings the kitchen into view).
            let yaw = Float(UserDefaults.standard.double(forKey: "homeYawDegrees")) * .pi / 180
            home.orientation = simd_quatf(angle: yaw, axis: [0, 1, 0])
            content.add(home)
            guard let scene = model.scene else { return }
            model.dropTwins()

            for room in scene.rooms {
                let roomEntity = Entity()
                roomEntity.name = "room-\(room.id)"
                roomEntity.position = room.originVector
                // Face the viewer: the room's +Z points back at the space origin.
                let toViewer = normalize(SIMD2(-room.originVector.x, -room.originVector.z))
                roomEntity.orientation = simd_quatf(angle: atan2(toViewer.x, toViewer.y), axis: [0, 1, 0])

                // Scaffold: virtual floor + furniture, hidden when the real home stands in for it.
                let scaffold = Entity()
                scaffold.name = "scaffold"
                scaffold.addChild(ObjectFactory.part(
                    .generateCylinder(height: 0.004, radius: 1.15),
                    ObjectFactory.unlit(room.accentUIColor, opacity: 0.12), at: [0, 0.002, 0]))
                scaffold.addChild(ObjectFactory.makeFurniture(for: room))
                roomEntity.addChild(scaffold)

                for obj in room.objects {
                    let base = AppModel.key(room.id, obj.id)
                    // the object itself, and every extra copy of it you've set down
                    let copies = [base] + model.placed.filter { $0 != base && AppModel.base($0) == base }.sorted()
                    for key in copies {
                        let e = await ObjectFactory.makeObject(obj, room: room, variant: model.copyVariant(key))
                        if key != base { e.components[AmbientObjectComponent.self]?.instance = key }
                        roomEntity.addChild(e)
                        Self.configureHandling(e)
                        model.objectEntities[key] = e
                        e.isEnabled = model.inRoom(key)   // home mode: only what was dragged out
                        // its saved spot, then its size on top (a transform alone would reset the size)
                        if let spot = model.placements[key] { e.setTransformMatrix(spot, relativeTo: nil) }
                        e.scale = SIMD3(repeating: model.objectScale(key))
                    }
                }
                model.roomEntities[room.id] = roomEntity
                home.addChild(roomEntity)
            }
            if let card = attachments.entity(for: "nowPlaying") {
                card.components.set(BillboardComponent())
                card.isEnabled = false
                home.addChild(card)
                if let cover = attachments.entity(for: "cover") {
                    let s = NowPlayingCard.coverSize
                    cover.components.set(CoverFollowComponent(
                        card: card,
                        cardWidthPoints: Float(NowPlayingCard.cardWidthPoints),
                        anchorPoints: [Float(s.width / 2 + NowPlayingCard.glowPad), Float(s.height / 2 + NowPlayingCard.glowPad)]))
                    // a child of the card: it turns with the card's billboard and hides with it
                    card.addChild(cover)
                }
            }
            // the song playing at home now comes from its object, if that object is in the room
            if let key = model.active?.key, model.soundingCopy(key) != nil { model.moveAudio() }
            // Picking an object up selects it; shaking it changes the song and stirs the snow.
            subscriptions.append(content.subscribe(to: ManipulationEvents.WillBegin.self) { event in
                guard let tag = event.entity.ambientObject else { return }
                shake.reset()
                Task { await model.pickedUp(tag.key) }
            })
            // Letting go pins the object (where it is, at its new size) to the surface underneath.
            subscriptions.append(content.subscribe(to: ManipulationEvents.WillEnd.self) { event in
                guard let tag = event.entity.ambientObject,
                      let root = model.objectEntities[tag.key] else { return }
                Task { await model.pin(tag.key, entity: root) }
            })
            subscriptions.append(content.subscribe(to: ManipulationEvents.DidUpdateTransform.self) { event in
                guard let tag = event.entity.ambientObject,
                      shake.feed(event.entity.position(relativeTo: nil), at: CACurrentMediaTime()) else { return }
                event.entity.stirSnow()
                Task { await model.shaken(roomID: tag.roomID, objectID: tag.objectID) }
            })
        } update: { content, attachments in
            guard let home = content.entities.first(where: { $0.name == "home" }) else { return }
            let activeKey = model.active?.key
            for (key, entity) in model.objectEntities {
                let shown = model.inRoom(key)
                if entity.isEnabled != shown { entity.isEnabled = shown }
                entity.setPulseActive(AppModel.base(key) == activeKey)
                Self.configureHandling(entity)
            }
            for room in home.children where room.name.hasPrefix("room-") {
                if let scaffold = room.children.first(where: { $0.name == "scaffold" }),
                   scaffold.isEnabled != (model.showScaffold && model.spaceMode) {
                    scaffold.isEnabled = model.showScaffold && model.spaceMode
                }
            }
            if let card = attachments.entity(for: "nowPlaying") {
                if model.spaceMode, let key = activeKey, let copy = model.soundingCopy(key),
                   let target = model.objectEntities[copy] {
                    // stays put in the room just above the object (no head-following, so no blur);
                    // its bottom edge sits above the object and opening it grows upwards
                    let top = target.visualBounds(relativeTo: home).max.y
                    let frame = (card as? ViewAttachmentEntity)?.attachment.bounds
                        ?? card.visualBounds(relativeTo: card)
                    let half = frame.extents.y * card.scale(relativeTo: home).y / 2
                    var p = target.position(relativeTo: home)
                    p.y = top + 0.14 + (half > 0 ? half : 0.1)   // clear of the styles that hang below
                    card.position = p
                    card.isEnabled = true
                } else {
                    card.isEnabled = false
                }
            }
        } attachments: {
            Attachment(id: "nowPlaying") {
                NowPlayingCard(inlineCover: false)
                    .environment(model)
            }
            Attachment(id: "cover") {
                if let card = model.active?.current {
                    CoverView(trackID: card.trackId)
                        .padding(40)   // room for the tilt and the shadow
                        .contentShape(Rectangle())
                        .onTapGesture { Task { await model.toggleCard() } }
                        .id(card.trackId)
                        .transition(.opacity)
                }
            }
        }
        .gesture(
            SpatialTapGesture()
                .targetedToAnyEntity()
                .onEnded { value in
                    guard let tag = value.entity.ambientObject else { return }
                    Task {
                        // tapping another copy of the playing object moves the music there
                        if model.active?.key == AppModel.base(tag.key), model.voice[AppModel.base(tag.key)] != tag.key {
                            await model.hear(tag.key)
                        } else {
                            model.voice[AppModel.base(tag.key)] = tag.key
                            await model.tap(roomID: tag.roomID, objectID: tag.objectID)
                        }
                    }
                }
        )
        .task { await runPresence() }
        .onAppear { model.immersiveOpen = true }
        .onDisappear {
            // however the space was left (Home on the card, or the Digital Crown), home comes back
            let wasSpace = model.spaceMode
            model.immersiveOpen = false
            model.spaceMode = false
            model.putOut.removeAll()
            model.objectEntities.removeAll()
            model.roomEntities.removeAll()
            model.moveAudio()
            if wasSpace { openWindow(id: AppModel.homeWindowID) }   // in home mode it's still up
        }
    }

    /// Every object can be picked up, carried, turned and resized (pinch with both hands) at any
    /// time, and stays where it's put: letting go pins it to the real surface underneath, size
    /// included.
    static func configureHandling(_ entity: Entity) {
        guard entity.components[ManipulationComponent.self] == nil else { return }
        ManipulationComponent.configureEntity(entity)
        var m = entity.components[ManipulationComponent.self] ?? ManipulationComponent()
        m.releaseBehavior = .stay
        m.dynamics.scalingBehavior = .unconstrained
        m.dynamics.inertia = .zero
        entity.components.set(m)
    }

    /// Entering starts the music; on a headset, saved spots are restored and head position
    /// drives walk-up hand-over.
    private func runPresence() async {
        model.anchors.onPlaced = { key, transform in model.applyPlacement(key, transform) }
        await model.anchors.start()
        guard model.anchors.running else {
            await model.startAmbientIfIdle()
            return
        }
        var started = false
        var focus: (key: String?, ticks: Int) = (nil, 0)
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(400))
            guard let headTransform = model.anchors.headTransform() else { continue }
            let head = headTransform.columns.3
            let headPos = SIMD3<Float>(head.x, head.y, head.z)
            if !started {
                started = true
                await model.startAmbientIfIdle(near: headPos)
                continue
            }
            // Apps can't read where your eyes point (visionOS keeps gaze private), so "looking at"
            // is the head direction. Only what you look at moves the music: being near an object
            // no longer does (that picked the closest thing while you were looking at another).
            // The pick is the object nearest the centre of view, measured to its edge rather than
            // its middle so a big object a little off-centre still counts, within ~12°. It must
            // hold ~1.2 s, so a passing glance doesn't flip songs; looking at nothing changes nothing.
            let forward = simd_normalize(-SIMD3<Float>(headTransform.columns.2.x, headTransform.columns.2.y, headTransform.columns.2.z))
            var looked: (String, Float)?
            for (key, entity) in model.objectEntities where entity.isEnabled {
                let bounds = entity.visualBounds(relativeTo: nil)
                let toObject = bounds.center - headPos
                let distance = simd_length(toObject)
                guard distance > 0.05, distance < 3.5 else { continue }
                let angle = acos(min(1, simd_dot(toObject / distance, forward)))
                let radius = min(simd_length(bounds.extents) / 2, 0.25)
                let off = angle - atan(radius / distance) * 0.6   // to (near) its edge
                if off < 0.21, looked == nil || off < looked!.1 { looked = (key, off) }
            }
            guard let candidate = looked?.0 else { continue }   // keep the music where it is
            if candidate != focus.key { focus = (candidate, 0) } else { focus.ticks += 1 }
            if focus.ticks == 3 { await model.walkedNear(candidate) }
        }
    }
}

/// Counts quick back-and-forth reversals of a held object: three within ~1.2 s is a shake.
@MainActor
final class ShakeDetector {
    private var lastPos: SIMD3<Float>?
    private var lastTime: Double = 0
    private var lastVel: SIMD3<Float>?
    private var reversals: [Double] = []
    private var cooldownUntil: Double = 0

    func reset() { lastPos = nil; lastVel = nil; reversals = [] }

    /// Returns true once per shake.
    func feed(_ pos: SIMD3<Float>, at t: Double) -> Bool {
        defer { lastPos = pos; lastTime = t }
        guard let p0 = lastPos, t - lastTime > 0.005 else { return false }
        let v = (pos - p0) / Float(t - lastTime)
        defer { if simd_length(v) > 0.35 { lastVel = v } }
        guard let v0 = lastVel, simd_length(v) > 0.35, simd_dot(v, v0) < 0 else { return false }
        reversals = reversals.filter { t - $0 < 1.2 } + [t]
        guard reversals.count >= 3, t > cooldownUntil else { return false }
        reversals = []
        cooldownUntil = t + 1.5
        return true
    }
}

