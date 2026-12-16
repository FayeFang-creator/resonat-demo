import Foundation
import Observation
import RealityKit
import SwiftUI

/// One object currently "speaking": its backend session, its cards and which one is playing.
struct ActiveSpot: Equatable {
    let roomID: String
    let objectID: String
    let sessionID: String
    let interpretation: String
    let timeOfDay: String
    var cards: [AmbientCard]
    var playingIndex = 0

    var key: String { AppModel.key(roomID, objectID) }
    var current: AmbientCard? { cards.indices.contains(playingIndex) ? cards[playingIndex] : nil }
}

@MainActor
@Observable
final class AppModel {
    nonisolated static let immersiveSpaceID = "home"
    #if targetEnvironment(simulator)
    nonisolated static let defaultServer = "http://localhost:8000"
    #else
    // A headset reaches the Mac running uvicorn over the LAN. Put that Mac's address, ideally its
    // Bonjour name (e.g. http://my-mac.local:8000), in AmbientHome/LocalServer.txt: the file is
    // git-ignored and bundled when present. Editable in Settings either way.
    nonisolated static let defaultServer: String = {
        let local = Bundle.main.url(forResource: "LocalServer", withExtension: "txt")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return local.isEmpty ? "http://localhost:8000" : local
    }()
    #endif
    nonisolated static func key(_ room: String, _ object: String) -> String { "\(room)/\(object)" }
    /// The same object can stand in the room more than once (same style, same music): the first
    /// copy is "room/object", the others "room/object~2", "~3" … Each has its own spot and size.
    nonisolated static func base(_ instance: String) -> String {
        instance.split(separator: "~", maxSplits: 1).first.map(String.init) ?? instance
    }

    // Connection
    var backendURLString: String = {
        UserDefaults.standard.string(forKey: "backendURL") ?? AppModel.defaultServer
    }() {
        didSet { UserDefaults.standard.set(backendURLString, forKey: "backendURL") }
    }
    var scene: HomeScene?
    var errorMessage: String?

    // Context
    /// "auto" follows the server clock; otherwise one of morning/afternoon/evening/night (demo override).
    var timeOfDay = "auto"
    /// Walk-up mode: on a headset, coming within reach of an object hands the music over to it.
    var walkUpEnabled = true

    // Playback / explanation
    var active: ActiveSpot?
    var busy = false
    var audioLoading = false
    var liked: Set<String> = []
    var deepWhy: String?
    /// The card above the playing object: pinch it for why + a few words about the song.
    var cardExpanded = false
    var narration: Narration?
    var narrationLoading = false
    @ObservationIgnored private var narrationTrack: String?
    var deepWhyLoading = false
    var immersiveOpen = false
    /// Ambient space mode: the room holds every object you've placed. Otherwise (home mode, the
    /// window up) it holds only the ones dragged out of the window just now.
    var spaceMode = false
    var putOut: Set<String> = []
    /// Copies you've set down in the room (kept across launches; "Forget all spots" clears it).
    /// Nothing else appears in the ambient space.
    private(set) var placed: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "placedObjects") ?? []) {
        didSet { UserDefaults.standard.set(Array(placed), forKey: "placedObjects") }
    }
    /// Whether this object is in the room right now.
    func inRoom(_ key: String) -> Bool {
        immersiveOpen && (spaceMode ? placed.contains(key) : putOut.contains(key))
    }

    /// The copies of an object that are in the room now.
    func copiesInRoom(_ base: String) -> [String] {
        objectEntities.keys.filter { Self.base($0) == base && inRoom($0) }.sorted()
    }

    /// The copy the object's music comes from: the one last touched or looked at, else the first.
    @ObservationIgnored var voice: [String: String] = [:]
    func soundingCopy(_ base: String) -> String? {
        if let v = voice[base], inRoom(v), objectEntities[v] != nil { return v }
        return copiesInRoom(base).first
    }

    /// Room entities, so a new copy can be added while the space is open.
    @ObservationIgnored var roomEntities: [String: Entity] = [:]

    // MARK: Copies, one per style

    /// Each copy's own style (copy key → variant id), so the same object can stand in the room
    /// in several styles. Never two copies in the same style: an identical twin isn't allowed.
    private var copyStyles: [String: String] =
        UserDefaults.standard.dictionary(forKey: "copyStyles") as? [String: String] ?? [:] {
        didSet { UserDefaults.standard.set(copyStyles, forKey: "copyStyles") }
    }

    private func objectFor(_ base: String) -> (Room, HomeObject)? {
        let parts = base.split(separator: "/").map(String.init)
        guard parts.count == 2, let r = room(parts[0]), let o = object(parts[0], parts[1]) else { return nil }
        return (r, o)
    }

    /// The style a copy wears (resolved: the plain style when none was picked).
    func copyVariant(_ copy: String) -> ObjectVariant? {
        guard let (_, obj) = objectFor(Self.base(copy)) else { return nil }
        return ObjectVariants.find(obj.shape, copyStyles[copy] ?? variants[Self.base(copy)])
    }

    /// The copy of this object that wears this style, if there is one (set down, or out now).
    func copy(of base: String, style: String?) -> String? {
        Set(objectEntities.keys).union(placed).union(putOut)
            .filter { Self.base($0) == base && (placed.contains($0) || putOut.contains($0)) && copyVariant($0)?.id == style }
            .sorted().first
    }

    /// Copies keep the look they were set down in, whatever the object's style is set to later.
    private func freezeStyles(_ base: String) {
        for k in Set(objectEntities.keys).union(placed) where Self.base(k) == base && copyStyles[k] == nil {
            copyStyles[k] = copyVariant(k)?.id
        }
    }

    /// A room built with two copies in the same style (from before twins were ruled out): keep
    /// the first of each style. Called before the room's objects are made.
    func dropTwins() {
        var seen = Set<String>()
        for k in placed.sorted() {
            let look = "\(Self.base(k))|\(copyVariant(k)?.id ?? "")"
            if seen.contains(look) { placed.remove(k); copyStyles[k] = nil } else { seen.insert(look) }
        }
    }

    /// What a pull out of the object's page brings into the room, in the style chosen there:
    /// the copy already wearing that style if there is one (it's picked up and moved, never
    /// doubled), else the object itself if it isn't out yet, else a new copy.
    func copyToCarry(_ base: String) async -> String? {
        guard let (room, obj) = objectFor(base) else { return nil }
        // the room may have only just been asked to open: wait for it to be built
        for _ in 0..<50 where roomEntities[room.id] == nil { try? await Task.sleep(for: .milliseconds(100)) }
        guard roomEntities[room.id] != nil else { return nil }
        let want = ObjectVariants.find(obj.shape, variants[base])?.id
        freezeStyles(base)
        if let have = copy(of: base, style: want), objectEntities[have] != nil { return have }
        if !placed.contains(base), !putOut.contains(base), let root = objectEntities[base] {
            if copyVariant(base)?.id != want {
                await ObjectFactory.restyle(root, obj, variant: ObjectVariants.find(obj.shape, want))
            }
            copyStyles[base] = want
            root.scale = SIMD3(repeating: objectScale(base))
            return base
        }
        return await addCopy(of: base, style: want)
    }

    /// A new copy of an object in this style, in the open room (hidden until it's put out).
    private func addCopy(of base: String, style: String?) async -> String? {
        guard let (room, obj) = objectFor(base), let roomEntity = roomEntities[room.id] else { return nil }
        var n = 2
        while objectEntities["\(base)~\(n)"] != nil || placed.contains("\(base)~\(n)") { n += 1 }
        let key = "\(base)~\(n)"
        copyStyles[key] = style
        let e = await ObjectFactory.makeObject(obj, room: room, variant: ObjectVariants.find(obj.shape, style))
        e.components[AmbientObjectComponent.self]?.instance = key
        e.isEnabled = false
        roomEntity.addChild(e)
        HomeImmersiveView.configureHandling(e)
        e.scale = SIMD3(repeating: objectScale(key))
        e.setPulseActive(active?.key == base)
        objectEntities[key] = e
        return key
    }

    /// Takes away a copy that was never set down.
    func dropCopy(_ key: String) {
        guard key != Self.base(key), !placed.contains(key) else { return }
        putOut.remove(key)
        copyStyles[key] = nil
        objectEntities.removeValue(forKey: key)?.removeFromParent()
    }

    func forgetAllSpots() async {
        placed = []
        placements = [:]
        copyStyles = [:]
        for key in objectEntities.keys where key != Self.base(key) {
            objectEntities.removeValue(forKey: key)?.removeFromParent()
        }
        await anchors.resetAll()
    }
    static let homeWindowID = "home-window"   // must differ from the immersive space's id

    // Styles: colour and look per object ("room/object" → variant id), kept across launches.
    var variants: [String: String] = UserDefaults.standard.dictionary(forKey: "variants") as? [String: String] ?? [:] {
        didSet { UserDefaults.standard.set(variants, forKey: "variants") }
    }

    /// Songs heard lately (newest last, at most 80), remembered between launches, so the next visit
    /// opens on something new.
    @ObservationIgnored private var recentHeard: [String] =
        UserDefaults.standard.stringArray(forKey: "recentHeard") ?? [] {
        didSet { UserDefaults.standard.set(recentHeard, forKey: "recentHeard") }
    }
    private func markHeard(_ id: String) {
        recentHeard.removeAll { $0 == id }
        recentHeard.append(id)
        if recentHeard.count > 80 { recentHeard.removeFirst(recentHeard.count - 80) }
    }

    /// Recommendations fetched at launch (and already downloading), used the first time you go
    /// to each object, so what was prepared is what plays. Keyed by object, style and time.
    @ObservationIgnored private var prepared: [String: TriggerResponse] = [:]
    private func preparedKey(_ roomID: String, _ objectID: String) -> String {
        "\(Self.key(roomID, objectID))|\(styleParam(roomID, objectID) ?? "")|\(timeOfDay)"
    }

    func variant(for key: String, shape: String) -> ObjectVariant? {
        ObjectVariants.find(shape, variants[key])
    }

    /// Restyles the object where it stands, and the music follows: same genre (the material is
    /// the same), but the new colour leans it — red livelier, graphite late-night, mint cooler …
    /// `restyleInRoom`: the card in the room restyles the copy in front of you; the object's page
    /// only picks the style the next pull brings out (the copies already out keep theirs).
    func setVariant(_ id: String, roomID: String, objectID: String, restyleInRoom: Bool = true) async {
        let key = Self.key(roomID, objectID)
        guard let obj = object(roomID, objectID) else { return }
        let changed = variants[key] != id
        freezeStyles(key)   // the other copies keep their own looks
        variants[key] = id
        if let have = copy(of: key, style: id) {
            // that look already stands in the room: no identical twin, the music moves to it
            if inRoom(have), voice[key] != have {
                voice[key] = have
                if active?.key == key, !changed { moveAudio() }
            }
        } else if restyleInRoom, let c = soundingCopy(key), let root = objectEntities[c] {
            // the copy in front of you takes the new look
            copyStyles[c] = id
            await ObjectFactory.restyle(root, obj, variant: ObjectVariants.find(obj.shape, id))
            root.scale = SIMD3(repeating: objectScale(c))   // this style's own size
            root.setPulseActive(active?.key == key)
        }
        if changed, active?.key == key {
            await trigger(roomID: roomID, objectID: objectID, keepCardOpen: true)
        }
    }

    /// The style id sent with a trigger; nil for the plain (first) style.
    private func styleParam(_ roomID: String, _ objectID: String) -> String? {
        guard let obj = object(roomID, objectID),
              let v = variant(for: Self.key(roomID, objectID), shape: obj.shape),
              v.id != ObjectVariants.of(obj.shape).first?.id else { return nil }
        return v.id
    }

    // Matching the real home
    /// Saved spots in the real home (headset): world anchors per object.
    let anchors = HomeAnchors()
    /// The virtual floors, furniture and room labels. Useful in the simulator; at home the real
    /// furniture takes their place, so they're hidden on a headset by default.
    var showScaffold = !HomeAnchors.isSupported

    /// Object root entities registered by the immersive view, keyed "room/object".
    @ObservationIgnored var objectEntities: [String: Entity] = [:]
    /// Last known real-home spot per object (world space), applied as soon as the entity exists.
    @ObservationIgnored var placements: [String: simd_float4x4] = [:]
    @ObservationIgnored private let player = SpatialPlayer()
    /// Where the playing track is: seconds in (wrapped, it loops) and its length. Not observed:
    /// read it on a timer.
    var playback: (elapsed: TimeInterval, duration: TimeInterval) {
        let d = player.duration, e = player.elapsed
        return (d > 0 ? e.truncatingRemainder(dividingBy: d) : e, d)
    }
    @ObservationIgnored private var lastWalkUpKey: String?

    private var api: AmbientAPI? {
        URL(string: backendURLString).map { AmbientAPI(base: $0) }
    }

    // MARK: Lookup

    func room(_ id: String) -> Room? { scene?.rooms.first { $0.id == id } }
    func object(_ roomID: String, _ objectID: String) -> HomeObject? {
        room(roomID)?.objects.first { $0.id == objectID }
    }

    // MARK: Scene

    func loadScene() async {
        guard let api else { errorMessage = "Invalid server URL"; return }
        do {
            var loaded = try await api.scene()
            // an object the app has no model for (an older server still listing something that was
            // removed) would show up as an empty black block, so leave it out
            for i in loaded.rooms.indices {
                loaded.rooms[i].objects.removeAll { !ObjectFactory.shapes.contains($0.shape) }
            }
            scene = loaded
            errorMessage = nil
            Task { await prefetchScene() }
        } catch {
            errorMessage = "Can't reach the server at \(backendURLString). \(error.localizedDescription)"
        }
    }

    /// Jamendo takes ~3 s to start sending a track, and spatial audio needs the whole file. So as
    /// soon as the house is known, fetch each object's first two songs in the background: walking
    /// up to an object then plays at once. The search itself is local and takes ~10 ms.
    @ObservationIgnored private var prefetched = false
    private func prefetchScene() async {
        guard !prefetched, let scene, let api else { return }
        prefetched = true
        var queue: [AmbientCard] = []
        for room in scene.rooms {
            for obj in room.objects {
                if let r = try? await api.trigger(roomID: room.id, objectID: obj.id,
                                                  timeOfDay: timeOfDay == "auto" ? nil : timeOfDay,
                                                  style: styleParam(room.id, obj.id),
                                                  recent: recentHeard) {
                    prepared[preparedKey(room.id, obj.id)] = r
                    queue.append(contentsOf: r.cards.prefix(2))
                }
            }
        }
        // first song of every object before anyone's second
        let firsts = stride(from: 0, to: queue.count, by: 2).map { queue[$0] }
        let seconds = stride(from: 1, to: queue.count, by: 2).map { queue[$0] }
        for card in firsts + seconds {
            if let url = URL(string: card.audioUrl) { await SpatialPlayer.prefetch(trackID: card.trackId, remote: url) }
        }
    }

    /// Entering the home: music starts by itself on the object you're closest to (or facing).
    func startAmbientIfIdle(near position: SIMD3<Float>? = nil) async {
        guard active == nil, !busy, let scene else { return }
        let probe = position ?? SIMD3<Float>(0, 1.4, -1) // simulator: "in front of you"
        var best: (Room, HomeObject, Float)?
        for room in scene.rooms {
            for obj in room.objects {
                guard let copy = soundingCopy(Self.key(room.id, obj.id)) else { continue }   // only what's out
                let p = objectEntities[copy]?.position(relativeTo: nil)
                    ?? room.originVector + obj.positionVector
                let d = simd_distance(SIMD2(p.x, p.z), SIMD2(probe.x, probe.z))
                if best == nil || d < best!.2 { best = (room, obj, d) }
            }
        }
        if let (room, obj, _) = best { await trigger(roomID: room.id, objectID: obj.id) }
    }

    // MARK: Interaction

    /// Pinch on an object = "tell me more": its card appears (pinch again to hide it).
    /// Pinching a silent object also hands the music to it. Skipping is on the card.
    func tap(roomID: String, objectID: String) async {
        if active?.key == Self.key(roomID, objectID) {
            await toggleCard()
        } else {
            await trigger(roomID: roomID, objectID: objectID)
        }
    }

    // MARK: Matching the real home

    /// Each object's size as you last left it (1 = as built), kept across launches. World anchors
    /// carry only position and turn, so the size is kept here and put back on top.
    @ObservationIgnored private var objectScales: [String: Float] =
        (UserDefaults.standard.dictionary(forKey: "objectScales") as? [String: Double])?.mapValues { Float($0) } ?? [:]

    /// Each style of each object keeps its own size: resizing the red moka pot leaves the steel
    /// one (and every other object) as it was. Each copy has its own size too.
    func objectScale(_ key: String) -> Float { objectScales[scaleKey(key)] ?? 1 }

    private func scaleKey(_ key: String) -> String {
        let parts = Self.base(key).split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2, let obj = object(parts[0], parts[1]) else { return key }
        return "\(key)#\(copyVariant(key)?.id ?? obj.shape)"
    }

    func applyPlacement(_ key: String, _ transform: simd_float4x4) {
        placements[key] = transform
        guard let e = objectEntities[key] else { return }
        e.setTransformMatrix(transform, relativeTo: nil)
        e.scale = SIMD3(repeating: objectScale(key))
    }

    /// Dragged out of the home window: once the room is open, set this object down in front of
    /// you, moved the way the hand carried it (metres: x right, y up, z toward you), and pin it
    /// there as letting go of any object does.
    func dropIn(_ key: String, nudge: SIMD3<Float>) async {
        // the space has just been asked to open: wait for the object, and for head tracking
        for _ in 0..<50 where objectEntities[key] == nil { try? await Task.sleep(for: .milliseconds(100)) }
        guard let entity = objectEntities[key] else { return }
        for _ in 0..<10 where anchors.headTransform() == nil { try? await Task.sleep(for: .milliseconds(100)) }
        let head = anchors.headTransform()
        let eye = head.map { SIMD3($0.columns.3.x, $0.columns.3.y, $0.columns.3.z) } ?? [0, 1.5, 0]
        var fwd = head.map { -SIMD3($0.columns.2.x, 0, $0.columns.2.z) } ?? [0, 0, -1]
        fwd = simd_length(fwd) > 0.01 ? simd_normalize(fwd) : [0, 0, -1]
        let right = SIMD3<Float>(-fwd.z, 0, fwd.x)
        let p = eye + fwd * max(0.8 - nudge.z, 0.4) + right * nudge.x + [0, nudge.y - 0.35, 0]
        var m = simd_float4x4(simd_quatf(angle: atan2(-fwd.x, -fwd.z), axis: [0, 1, 0]))
        m.columns.3 = SIMD4(p, 1)
        entity.setTransformMatrix(m, relativeTo: nil)
        entity.scale = SIMD3(repeating: objectScale(key))
        await pin(key, entity: entity)
    }

    func pin(_ key: String, entity: Entity) async {
        placed.insert(key)
        // keep the size the hands gave it, within sensible limits
        let s = min(max(entity.scale(relativeTo: entity.parent).x, 0.35), 4)
        objectScales[scaleKey(key)] = s
        UserDefaults.standard.set(objectScales.mapValues { Double($0) }, forKey: "objectScales")
        let pinned = await anchors.place(key, at: entity.transformMatrix(relativeTo: nil))
        applyPlacement(key, pinned)
    }

    /// Lifting an object out of its spot selects it (does not skip if it is already playing);
    /// the music comes from the copy in your hand.
    func pickedUp(_ copy: String) async {
        await hear(copy)
    }

    /// This copy becomes where its object's music comes from (and its object plays).
    func hear(_ copy: String) async {
        let base = Self.base(copy)
        let moved = voice[base] != copy
        voice[base] = copy
        if active?.key == base {
            if moved { moveAudio() }
        } else {
            let parts = base.split(separator: "/").map(String.init)
            await trigger(roomID: parts[0], objectID: parts[1])
        }
    }

    /// Shaking a held object (snow globe) = a new song from the same object.
    func shaken(roomID: String, objectID: String) async {
        if active?.key == Self.key(roomID, objectID) {
            await next()
        } else {
            await trigger(roomID: roomID, objectID: objectID)
        }
    }

    /// Head position update from world tracking (device only).
    /// Presence (headset): the object you look at, or else the one you're closest to, plays and
    /// comes alive. No card: that waits for a gesture.
    func walkedNear(_ key: String?) async {
        // (each new gaze target arrives once, so no repeat guard is needed: looking back at an
        // object after pinching another hands the music back to it)
        guard walkUpEnabled, spaceMode, let key else { return }
        // already playing from this very copy: nothing to do
        guard !(Self.base(key) == active?.key && soundingCopy(Self.base(key)) == key) else { return }
        await hear(key)
    }

    /// Objects you've left: their song list, which song, and how far in, so coming back to an
    /// object picks up where it was instead of recommending again. Forgotten after 20 minutes,
    /// or when the object's style changes.
    @ObservationIgnored private var parked: [String: (spot: ActiveSpot, elapsed: TimeInterval, at: Date)] = [:]

    func trigger(roomID: String, objectID: String, keepCardOpen: Bool = false) async {
        guard let api, !busy else { return }
        busy = true
        defer { busy = false }
        let key = Self.key(roomID, objectID)
        // the object we're leaving keeps its place
        if let leaving = active, leaving.key != key {
            parked[leaving.key] = (leaving, player.elapsed, .now)
        }
        if keepCardOpen {
            parked[key] = nil   // a new style = a new recommendation
        } else if let back = parked.removeValue(forKey: key), Date.now.timeIntervalSince(back.at) < 20 * 60 {
            cardExpanded = false
            active = back.spot
            errorMessage = nil
            playCurrent(from: back.elapsed)
            return
        }
        await closeRound()
        do {
            let r: TriggerResponse
            if let ready = prepared.removeValue(forKey: preparedKey(roomID, objectID)) {
                r = ready   // fetched at launch; its songs are already downloading
            } else {
                r = try await api.trigger(roomID: roomID, objectID: objectID,
                                          timeOfDay: timeOfDay == "auto" ? nil : timeOfDay,
                                          style: styleParam(roomID, objectID),
                                          recent: recentHeard)
            }
            if !keepCardOpen { cardExpanded = false }   // a new object starts with the short card
            active = ActiveSpot(roomID: r.roomId, objectID: r.objectId, sessionID: r.sessionId,
                                interpretation: r.interpretation, timeOfDay: r.timeOfDay, cards: r.cards)
            errorMessage = nil
            playCurrent()
            // the rest of this object's songs, so "next" and a shake are instant too
            let rest = r.cards.dropFirst()
            Task {
                for card in rest {
                    if let url = URL(string: card.audioUrl) { await SpatialPlayer.prefetch(trackID: card.trackId, remote: url) }
                }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func next() async {
        guard var spot = active, !spot.cards.isEmpty else { return }
        spot.playingIndex = (spot.playingIndex + 1) % spot.cards.count
        active = spot
        playCurrent()
    }

    /// Like = keep it: recorded as taste evidence for this room/object, music doesn't change.
    func like() async {
        guard let spot = active, let card = spot.current, let api else { return }
        liked.insert(card.cyaniteId)
        _ = try? await api.feedback(sessionID: spot.sessionID, trackID: card.cyaniteId,
                                    verdict: "like", mode: "anti_addiction")
    }

    /// Dislike = not here, not now: the server drops it and backfills; play the replacement.
    func dislike() async {
        guard var spot = active, let card = spot.current, let api else { return }
        do {
            let cards = try await api.feedback(sessionID: spot.sessionID, trackID: card.cyaniteId,
                                               verdict: "dislike", mode: "normal")
            spot.cards = cards
            spot.playingIndex = min(spot.playingIndex, max(cards.count - 1, 0))
            active = spot
            playCurrent()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func explainDeeper() async {
        guard let spot = active, let card = spot.current, let api else { return }
        deepWhyLoading = true
        defer { deepWhyLoading = false }
        deepWhy = try? await api.explain(sessionID: spot.sessionID, cyaniteID: card.cyaniteId)
    }

    func toggleCard() async {
        cardExpanded.toggle()
        if cardExpanded { await loadNarration() }
    }

    /// Fetched only when someone opens the bar (the story may cost an LLM call), once per track.
    func loadNarration() async {
        guard cardExpanded, let spot = active, let card = spot.current, let api,
              narrationTrack != card.trackId else { return }
        narrationTrack = card.trackId
        narration = nil
        narrationLoading = true
        defer { narrationLoading = false }
        let n = try? await api.narrate(sessionID: spot.sessionID, cyaniteID: card.cyaniteId)
        guard active?.current?.trackId == card.trackId else { return }
        narration = n
        if n == nil { narrationTrack = nil }   // try again next time it's opened
    }

    func stop() async {
        await closeRound()
        player.stop()
        active = nil
    }

    // MARK: Private

    /// Switching between home and ambient space: the song carries on where it was, now from the
    /// object in the room (space) or plainly from the app (home).
    func moveAudio() {
        guard active?.current != nil else { return }
        playCurrent(from: playback.elapsed)
    }

    /// Leaving the space: hand the song to the window while its object still exists, so it
    /// carries on without a gap.
    func moveAudioToWindow() async {
        guard let spot = active, let card = spot.current, let url = URL(string: card.audioUrl) else { return }
        try? await player.play(trackID: card.trackId, remote: url, on: nil, from: playback.elapsed)
    }

    private func playCurrent(from: TimeInterval = 0) {
        deepWhy = nil
        if cardExpanded { Task { await loadNarration() } }
        guard let spot = active, let card = spot.current, let url = URL(string: card.audioUrl) else { return }
        markHeard(card.cyaniteId)
        let entity = soundingCopy(spot.key).flatMap { objectEntities[$0] }
        audioLoading = true
        Task {
            do {
                try await player.play(trackID: card.trackId, remote: url, on: entity, from: from)
            } catch {
                errorMessage = "Audio: \(error.localizedDescription)"
            }
            if active?.current?.trackId == card.trackId { audioLoading = false }
        }
    }

    /// Leaving an object closes its round: likes are written into the taste memory, tagged with
    /// the room/object/time prompt, so the profile learns "kitchen mornings" vs "study nights".
    private func closeRound() async {
        guard let spot = active, let api, !liked.isEmpty else { return }
        try? await api.finishRound(sessionID: spot.sessionID)
        liked.removeAll()
    }
}
