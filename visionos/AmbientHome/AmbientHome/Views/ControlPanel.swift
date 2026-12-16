import SwiftUI

/// The window, on the same clear glass as the object cards.
///   top     → "Your ambient home" and a name for this moment (its colours breathe while music
///             plays); the playing song in one compact line
///   middle  → your home: a carousel of postage stamps, one live model on each, big in the middle
///             and smaller towards the sides. Pinch and drag sideways to scroll; tap a stamp to play
///             that object and open its page (story, song, keep / next / stop, styles). It shows
///             once every model is ready, with a waiting screen until then
///   bottom  → ambient space (only objects you've placed) · settings (server, walk-up,
///             furniture, forget spots)
struct ControlPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var showSettings = false
    /// The object whose page is open (room/object key), nil = the stamp pile.
    @State private var opened: String?
    @State private var placeFirst = false
    /// Which stamp is in the middle of the carousel (fractional while it scrolls). It never
    /// stops at an end: the carousel goes round, so this keeps counting past the last stamp.
    @State private var focus: CGFloat = 4
    @State private var dragFrom: CGFloat?
    /// A sideways drag just happened: the pinch that ends it isn't a tap on a stamp.
    @State private var scrolled = false
    /// Stamps whose model is built; the carousel shows when all are (or after a while regardless).
    @State private var built: Set<String> = []
    @State private var waitedLong = false

    /// Each stamp's tilt and ink colour (the x, y and scale were the old pile's; the carousel sets
    /// position and size by distance from the middle).
    static let layout: [(x: CGFloat, y: CGFloat, tilt: Double, ink: String, scale: CGFloat)] = [
        (0.12, 0.50, -9, "#3346C8", 0.68), (0.21, 0.58, 7, "#F4C534", 0.80), (0.305, 0.45, -4, "#F0A9B4", 0.93),
        (0.40, 0.57, 9, "#55606E", 1.06), (0.50, 0.48, -6, "#9FC4F0", 1.2), (0.60, 0.57, 5, "#E86A3A", 1.06),
        (0.695, 0.45, -10, "#2E7D5B", 0.93), (0.79, 0.58, 8, "#7B5CD6", 0.80), (0.88, 0.50, -5, "#F3D9B1", 0.68),
    ]

    var body: some View {
        @Bindable var model = model
        let all = model.scene?.rooms.flatMap { room in room.objects.map { (room, $0) } } ?? []
        VStack(alignment: .leading, spacing: 0) {
            Text("YOUR AMBIENT HOME")
                .font(Theme.label(14)).tracking(1.5).foregroundStyle(.white)
            BreathingTitle(lines: headline)
                .padding(.top, 4)

            if let error = model.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(Theme.body(14)).foregroundStyle(.orange)
                    .padding(.top, 10)
            }

            NowPlayingRow()
                .padding(.top, 14)

            let ready = model.scene != nil && (waitedLong || all.allSatisfy { built.contains($0.1.id) })
            ZStack {
                if !all.isEmpty {
                    // always there (hidden while a page is open), so coming back needs no reloading
                    carousel(all)
                        .opacity(ready && opened == nil ? 1 : 0)
                        .allowsHitTesting(ready && opened == nil)
                }
                if !ready {
                    Waiting(text: model.scene == nil ? "Looking for the server…" : "Bringing your objects in…")
                        .transition(.opacity)
                } else if let key = opened, let i = all.firstIndex(where: { AppModel.key($0.0.id, $0.1.id) == key }) {
                    ObjectPage(room: all[i].0, obj: all[i].1, ink: Self.layout[i % Self.layout.count].ink, index: i) {
                        opened = nil
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }
            }
            .frame(maxHeight: .infinity)
            .animation(.easeOut(duration: 0.5), value: ready)
            .task(id: model.scene == nil) {
                guard model.scene != nil else { return }
                try? await Task.sleep(for: .seconds(12))   // never wait forever on one slow model
                waitedLong = true
            }

            // footer
            HStack(spacing: 28) {
                // into the room: the objects appear around you and this window is put away
                Button { Task { await enterSpace() } } label: {
                    Label("Ambient space", systemImage: "visionpro").font(Theme.label(16)).foregroundStyle(.black)
                        .padding(.horizontal, 20).padding(.vertical, 11)
                        .background(Theme.lime, in: Capsule())
                        .contentShape(.hoverEffect, Capsule())
                }
                .buttonStyle(.plain).hoverEffect()
                // the space holds only placed objects; with none yet, say how to place one
                .popover(isPresented: $placeFirst, arrowEdge: .top) {   // below: clear of the stamps
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Place an object first", systemImage: "hand.pinch")
                            .font(Theme.title(22)).foregroundStyle(Theme.lime).fixedSize()
                        Text("Your ambient space only holds objects you've placed. Tap a stamp, then drag its object out into your room.")
                            .font(Theme.body(16)).foregroundStyle(.white.opacity(0.85))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(24)
                    .frame(width: 360)
                }
                .disabled(model.scene == nil)
                Spacer()
                Button { showSettings.toggle() } label: {
                    Image(systemName: "gearshape.fill").foregroundStyle(.black)
                }
                    .popover(isPresented: $showSettings) { SettingsPopover(reconnect: connect) }
            }
            .font(Theme.body(16))
            .padding(.top, 12)
        }
        .padding(.horizontal, 64)
        .padding(.vertical, 52)
        .animation(.spring(duration: 0.4), value: opened)
        // the same clear glass as the card over the playing object, instead of the system window glass
        .liquidGlass(46)
        .glassBackgroundEffect(displayMode: .never)
        .tint(Theme.lime)
        .task { await connect() }
    }

    /// "A jazz morning in the kitchen", "A lo-fi evening in the living room": the time of day
    /// and the playing track's first music word (from its "Because …" line) and where you are.
    /// Before anything plays: "Your home this evening". Two lines: the style and time, then where.
    private var headline: (String, String) {
        let tod = model.active?.timeOfDay
            ?? (model.timeOfDay == "auto" ? Self.clockTimeOfDay() : model.timeOfDay)
        guard let spot = model.active, let card = spot.current else { return ("Your home", "this \(tod)") }
        let line = card.objectWhy.because ?? ""
        let word = line.firstMatch(of: /\*\*(.+?)\*\*/).map { String($0.1) }
            ?? card.objectWhy.matched.first?.tag ?? "quiet"
        let room = model.scene?.rooms.first { $0.id == spot.roomID }?.name.lowercased() ?? "home"
        // by sound: "an R&B", "an indie", "a pop"
        let first = word.lowercased().first ?? "x"
        let initialism = word.count > 1 && word.prefix(2).allSatisfy { $0.isUppercase || $0 == "&" }
        let article = "aeiou".contains(first) || (initialism && "fhlmnrsx".contains(first)) ? "An" : "A"
        return ("\(article) \(word) \(tod)", "in the \(room)")
    }

    private static func clockTimeOfDay() -> String {
        switch Calendar.current.component(.hour, from: .now) {
        case 5..<12: "morning"
        case 12..<17: "afternoon"
        case 17..<22: "evening"
        default: "night"
        }
    }

    private func connect() async {
        await model.loadScene()
        let all = model.scene?.rooms.flatMap { room in room.objects.map { (room, $0) } } ?? []
        guard !all.isEmpty else { return }
        // nothing playing yet: start the stamp in the middle of the carousel
        guard model.active == nil else { return }
        let front = (Int(focus.rounded()) % all.count + all.count) % all.count
        await model.tap(roomID: all[front].0.id, objectID: all[front].1.id)
    }

    /// The stamps in a ring: the one in the middle biggest and in front, each step out smaller,
    /// further back and closer to its neighbour. Pinch and drag sideways to scroll; letting go
    /// settles on the nearest stamp. It goes round: a stamp that fades out at one end comes
    /// back in at the other. Nothing reacts to where you look.
    private func carousel(_ all: [(Room, HomeObject)]) -> some View {
        GeometryReader { geo in
            ZStack {
                ForEach(Array(all.enumerated()), id: \.element.1.id) { i, pair in
                    // its place relative to the middle, the short way round the ring
                    let d = Self.wrap(CGFloat(i) - focus, all.count)
                    let a = min(abs(d), 4.5)
                    let scale = max(0.68, ObjectStamp.biggest - 0.13 * a)
                    // (never exactly 1: a 3D scale of exactly 1 hid the middle stamp's paper)
                    let k = min(scale / ObjectStamp.biggest, 0.999)
                    let spot = Self.layout[i % Self.layout.count]
                    ObjectStamp(room: pair.0, obj: pair.1, tilt: spot.tilt, ink: spot.ink, index: i,
                                ready: { built.insert(pair.1.id) }) {
                        guard !scrolled, dragFrom == nil else { return }
                        if model.active?.key != AppModel.key(pair.0.id, pair.1.id) {
                            Task { await model.tap(roomID: pair.0.id, objectID: pair.1.id) }
                        }
                        withAnimation(.spring(duration: 0.45)) { focus += d }
                        opened = AppModel.key(pair.0.id, pair.1.id)
                    }
                    .scaleEffect(Size3D(width: k, height: k, depth: k))
                    .position(x: geo.size.width / 2 + (d < 0 ? -1 : 1) * a * (185 - 17 * a),
                              y: geo.size.height * 0.5)
                    .offset(z: (scale - 0.68) / 0.13 * ObjectStamp.step)
                    .zIndex(-Double(a))
                    .opacity(min(1, max(0, 4.5 - a)))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { v in
                        let start = dragFrom ?? focus
                        dragFrom = start
                        scrolled = true
                        focus = start - v.translation.width / 170
                    }
                    .onEnded { v in
                        let start = dragFrom ?? focus
                        dragFrom = nil
                        let target = (start - v.predictedEndTranslation.width / 170).rounded()
                        withAnimation(.spring(duration: 0.45)) { focus = target }
                        Task { try? await Task.sleep(for: .milliseconds(350)); scrolled = false }
                    }
            )
        }
    }

    /// x folded into -n/2 ..< n/2: how far a stamp is from the middle going round the ring.
    static func wrap(_ x: CGFloat, _ n: Int) -> CGFloat {
        let m = CGFloat(max(n, 1))
        var r = (x + m / 2).truncatingRemainder(dividingBy: m)
        if r < 0 { r += m }
        return r - m / 2
    }

    private func enterSpace() async {
        // the space holds only objects you've placed: with none, say how to place one first
        guard !model.placed.isEmpty else { placeFirst = true; return }
        // the room may already be open, holding only the objects dragged out of this window
        let wasOpen = model.immersiveOpen
        model.spaceMode = true   // first, so a room that opens now builds straight into it
        if !wasOpen {
            guard case .opened = await openImmersiveSpace(id: AppModel.immersiveSpaceID) else {
                model.spaceMode = false
                return
            }
        } else {
            model.moveAudio()   // the song now comes from its object in the room
        }
        dismissWindow(id: AppModel.homeWindowID)
    }

}

/// The headline, on two lines. Each line's colour always drifts slowly between two colours of its
/// own (violet ↔ orange, lime ↔ cyan: few enough to stay readable) and gently brightens and softens.
///
/// The text itself is never redrawn for this: a wide gradient slides behind it, seen through the
/// letters, and the system runs that one repeating animation (redrawing the text every frame made
/// it flicker).
private struct BreathingTitle: View {
    let lines: (String, String)

    var body: some View {
        VStack(alignment: .leading, spacing: -6) {
            Line(text: lines.0, colours: ["#8A73FF", "#FF9F2E"], period: 9)
            Line(text: lines.1, colours: ["#B4E34F", "#4FD3E6"], period: 11)
        }
    }

    private struct Line: View {
        let text: String
        let colours: [String]
        let period: Double
        @State private var swing = false
        @State private var glow = false

        var body: some View {
            let label = Text(text).font(Theme.title(60)).lineLimit(1).minimumScaleFactor(0.5)
            let a = Color(UIColor(hex: colours[0])), b = Color(UIColor(hex: colours[1]))
            label.hidden()   // sets the size
                .overlay {
                    GeometryReader { geo in
                        // three widths wide: a → b → a, slid by one width and back
                        LinearGradient(colors: [a, b, a], startPoint: .leading, endPoint: .trailing)
                            .frame(width: geo.size.width * 3)
                            .offset(x: swing ? -geo.size.width * 1.6 : -geo.size.width * 0.4)
                    }
                    .mask(label)
                    .brightness(glow ? 0.07 : -0.03)
                }
                .onAppear {
                    withAnimation(.easeInOut(duration: period).repeatForever(autoreverses: true)) { swing = true }
                    withAnimation(.easeInOut(duration: 4).repeatForever(autoreverses: true)) { glow = true }
                }
                .id(text)   // a new headline starts fresh rather than morphing letter by letter
                .transition(.opacity)
        }
    }
}

/// The playing song in one compact line: title, artist, progress.
private struct NowPlayingRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 14) {
            if let card = model.active?.current {
                Image(systemName: "waveform").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.lime)
                    .symbolEffect(.variableColor.iterative, isActive: !model.audioLoading)
                Text(card.title).font(Theme.strong(18)).foregroundStyle(.white).lineLimit(1)
                Text(card.artist).font(Theme.body(16)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                if model.audioLoading { ProgressView().controlSize(.small).tint(Theme.lime) }
                ProgressRow().frame(width: 300).padding(.leading, 10)
            } else {
                Text("Nothing yet. Tap a stamp to play it.")
                    .font(Theme.body(17)).foregroundStyle(.white.opacity(0.65))
            }
        }
        .frame(height: 26)
    }
}

/// Time gone, a thin bar with a dot, time left.
private struct ProgressRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let (t, d) = model.playback
            let f = d > 0 ? min(1, max(0, t / d)) : 0
            HStack(spacing: 12) {
                Text(d > 0 ? Self.clock(t) : "--:--").frame(width: 40, alignment: .trailing)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.22)).frame(height: 4)
                        Capsule().fill(.white).frame(width: geo.size.width * f, height: 4)
                        Circle().fill(.white).frame(width: 10, height: 10)
                            .offset(x: geo.size.width * f - 5)
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(height: 10)
                Text(d > 0 ? "-" + Self.clock(d - t) : "--:--").frame(width: 46, alignment: .leading)
            }
            .font(.system(size: 13, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.6))
        }
    }

    static func clock(_ s: TimeInterval) -> String {
        let n = max(0, Int(s.rounded(.down)))
        return String(format: "%d:%02d", n / 60, n % 60)
    }
}

/// Postage stamp paper: cream perforated edge, a coloured field with a fine inner line, and
/// typewriter print in two sizes: a small number up top, a small material line and the object's
/// name large at the bottom. Print is black or white, whichever reads better on the ink.
private struct StampPaper: View {
    let ink: String
    let name: String
    var caption = ""
    var number = 1
    let size: CGSize

    var body: some View {
        let tooth = max(4, size.width * 0.033)
        let field = CGSize(width: size.width - tooth * 4, height: size.height - tooth * 4)
        let colour = UIColor(hex: ink)
        let print: Color = Self.luminance(colour) > 0.45 ? .black.opacity(0.85) : .white.opacity(0.95)
        ZStack {
            StampShape(tooth: tooth).fill(Color(red: 0.97, green: 0.95, blue: 0.91))
            Rectangle().fill(Color(colour))
                .frame(width: field.width, height: field.height)
                .overlay(Rectangle().strokeBorder(print.opacity(0.35), lineWidth: 1).padding(5))
                .overlay(alignment: .topTrailing) {
                    Text(String(format: "Nº%02d", number))
                        .font(Self.typewriter(size.width * 0.075))
                        .padding(.top, 10).padding(.trailing, 11)
                }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 1) {
                        if !caption.isEmpty {
                            Text(caption.uppercased())
                                .font(Self.typewriter(size.width * 0.052))
                                .lineLimit(1).minimumScaleFactor(0.7)
                        }
                        Text(name)
                            .font(Self.typewriter(size.width * 0.105))
                            .lineLimit(2).minimumScaleFactor(0.7)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, 11).padding(.bottom, 10).padding(.trailing, 8)
                }
                .foregroundStyle(print)
        }
        .frame(width: size.width, height: size.height)
    }

    /// The hackathon's typewriter voice is Courier Prime; the system's Courier New is its stand-in
    /// until the font file is bundled.
    static func typewriter(_ size: CGFloat) -> Font { .custom("Courier New", size: size).bold() }

    /// Relative luminance (sRGB), 0 = black … 1 = white.
    static func luminance(_ c: UIColor) -> CGFloat {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getRed(&r, green: &g, blue: &b, alpha: &a)
        func lin(_ v: CGFloat) -> CGFloat { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }
}

/// One object on its own stamp, the live model standing upright on it (only the paper is tilted),
/// drawn at the carousel's biggest size (the carousel scales it down by distance from the middle).
/// The playing stamp glows lime round its perforations. Tap: the carousel plays it and opens its
/// page (unless the pinch was a scroll).
private struct ObjectStamp: View {
    @Environment(AppModel.self) private var model
    let room: Room
    let obj: HomeObject
    let tilt: Double
    let ink: String
    var index = 0
    var ready: () -> Void = {}
    var open: () -> Void
    static let base = CGSize(width: 170, height: 200)
    /// The middle stamp's size (× base).
    static let biggest: CGFloat = 1.2
    /// Object depth squash on the stamps: a relief about a fifth as deep as it is wide.
    static let relief: Float = 0.2
    /// Each step out from the middle sits this much further back (points): just more than the
    /// deepest relief, so an object never reaches the stamp in front.
    static let step: CGFloat = 26

    var body: some View {
        let key = AppModel.key(room.id, obj.id)
        let playing = model.active?.key == key
        let s = CGSize(width: Self.base.width * Self.biggest, height: Self.base.height * Self.biggest)
        let paper = StampPaper(ink: ink, name: obj.name, caption: obj.material?.label ?? "", number: index + 1, size: s)
            .compositingGroup()
            .shadow(color: .black.opacity(0.28), radius: 7, x: 2, y: 5)
            .rotationEffect(.degrees(tilt))
        let object = VariantThumbnail(shape: obj.shape,
                                      variant: model.variant(for: key, shape: obj.shape)
                                          ?? ObjectVariant(id: obj.shape, name: obj.name, swatch: .white),
                                      size: s.width * 0.58, spill: 0.9, index: index, speed: 0.4,
                                      flatten: Self.relief, onReady: ready)
            .offset(y: -s.height * 0.13)   // in the upper part, clear of the printed name
        ZStack {
            StampShape(tooth: 6.5).fill(Theme.lime)
                .frame(width: s.width, height: s.height)
                .blur(radius: 16)
                .rotationEffect(.degrees(tilt))
                .opacity(playing && !model.audioLoading ? 0.9 : 0)
                .allowsHitTesting(false)
            Button(action: open) {
                ZStack { paper; object }
                    .frame(width: s.width + 24, height: s.height + 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .hoverEffectDisabled()   // no reaction to where you look
        }
        .animation(.spring(duration: 0.4), value: playing)
        .accessibilityLabel(obj.name)
    }
}

/// Shown until the server answers and every stamp's model is ready.
private struct Waiting: View {
    let text: String
    var body: some View {
        VStack(spacing: 18) {
            ProgressView().controlSize(.large).tint(Theme.lime)
            Text(text).font(Theme.body(18)).foregroundStyle(.white.opacity(0.75))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// An object's page, opened from its stamp: the stamp large, its name, material and story, the
/// song it's playing with keep / next / stop, and its styles.
private struct ObjectPage: View {
    @Environment(AppModel.self) private var model
    let room: Room
    let obj: HomeObject
    let ink: String
    var index = 0
    var close: () -> Void
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.physicalMetrics) private var metrics
    /// The object is being carried out into the room (its stamp shows it gone meanwhile).
    @State private var carrying = false
    /// Getting the room ready for it (play it, open the room, put it out), started by the pinch.
    @State private var preparing: Task<Void, Never>?
    /// The copy being carried: the object itself the first time, a new copy once it's already
    /// standing in the room (the same object can be placed more than once).
    @State private var carried: String?
    /// The carried copy was already out in the room before this pull.
    @State private var carriedWasOut = false

    var body: some View {
        let key = AppModel.key(room.id, obj.id)
        let playing = model.active?.key == key
        HStack(alignment: .center, spacing: 56) {
            let s = CGSize(width: 236, height: 279)
            ZStack {
                StampPaper(ink: ink, name: obj.name, caption: obj.material?.label ?? "", number: index + 1, size: s)
                    .compositingGroup()
                    .shadow(color: .black.opacity(0.3), radius: 12, x: 3, y: 9)
                    .rotationEffect(.degrees(-4))
                // pinch the object and pull it out of the window: the real object follows the hand
                // into the room, and letting go sets it down there (the window stays)
                VariantThumbnail(shape: obj.shape,
                                 variant: model.variant(for: key, shape: obj.shape)
                                     ?? ObjectVariant(id: obj.shape, name: obj.name, swatch: .white),
                                 size: s.width * 0.62, spill: 0.95, index: index, speed: 0.5)
                    .offset(y: -s.height * 0.12)
                    .opacity(carrying ? 0 : 1)
                    .contentShape(Rectangle())
                    // reported in room coordinates, so the real object can follow the hand there
                    // (a window clips 3D content that leaves it, so the thumbnail can't travel)
                    .gesture(DragGesture(minimumDistance: 12, coordinateSpace: .immersiveSpace)
                        .onChanged { carry(key, to: $0.location3D) }
                        .onEnded { v in Task { await letGo(key, v.translation3D) } })
                    .accessibilityHint("Drag it out to place it in your room")
            }
            .frame(width: s.width + 30, height: s.height + 30)
            .overlay(alignment: .bottom) {
                Label("Drag it into your room", systemImage: "hand.pinch")
                    .font(Theme.label(12)).foregroundStyle(Theme.limeSoft)
                    .offset(y: 26)
                    .opacity(carrying ? 0 : 1)
            }

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text(obj.name).font(Theme.title(34)).foregroundStyle(Theme.lime)
                    Spacer()
                    Button(action: close) {
                        Image(systemName: "xmark").font(.system(size: 16, weight: .bold))
                            .frame(width: 40, height: 40)
                    }
                    .buttonStyle(.plain)
                    .background(.white.opacity(0.14), in: Circle())
                    .contentShape(.hoverEffect, Circle())
                    .hoverEffect()
                    .accessibilityLabel("Back to your home")
                }
                if let m = obj.material {
                    Text("\(m.label) · \(m.family)".uppercased())
                        .font(Theme.label(13)).tracking(1.2).foregroundStyle(Theme.limeSoft)
                        .padding(.top, 6)
                }
                Text(obj.story)
                    .font(Theme.body(18)).foregroundStyle(.white.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)

                if playing, let card = model.active?.current {
                    VStack(alignment: .leading, spacing: 10) {
                        if let because = card.objectWhy.because {
                            Text((try? AttributedString(markdown: because)) ?? AttributedString(because))
                                .font(Theme.body(16)).foregroundStyle(Theme.limeSoft).lineLimit(2)
                        }
                        HStack(spacing: 12) {
                            round(model.liked.contains(card.cyaniteId) ? "heart.fill" : "heart", "Keep") { await model.like() }
                            round("forward.fill", "Next") { await model.next() }
                            round("stop.fill", "Stop") { await model.stop() }
                        }
                    }
                    .padding(.top, 18)
                } else {
                    Button { Task { await model.tap(roomID: room.id, objectID: obj.id) } } label: {
                        Label("Play", systemImage: "play.fill").font(Theme.label(16)).foregroundStyle(.black)
                            .padding(.horizontal, 22).padding(.vertical, 12)
                            .background(Theme.lime, in: Capsule())
                            .contentShape(.hoverEffect, Capsule())
                    }
                    .buttonStyle(.plain).hoverEffect()
                    .padding(.top, 18)
                }

                styles(key: key)
                    .padding(.top, 18)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func meters(_ v: Double) -> Float { Float(metrics.convert(CGFloat(v), to: .meters)) }

    /// Pinching the object opens the room (home mode: it holds only what you carry out) and the
    /// object itself follows the hand there, out of the window.
    private func carry(_ key: String, to p: Point3D) {
        if !carrying {
            carrying = true
            carried = nil
            preparing = Task {
                if model.active?.key != key { await model.tap(roomID: room.id, objectID: obj.id) }
                if !model.immersiveOpen { _ = await openImmersiveSpace(id: AppModel.immersiveSpaceID) }
                guard model.immersiveOpen else { return }
                // the copy in the style chosen here: the one already out (moved, never doubled),
                // the object itself, or a new copy in this style
                guard let copy = await model.copyToCarry(key) else { return }
                carriedWasOut = model.putOut.contains(copy)
                carried = copy
                model.putOut.insert(copy)
                model.objectEntities[copy]?.isEnabled = model.inRoom(copy)
                model.voice[key] = copy   // the music follows the one in your hand
            }
        }
        guard let copy = carried, model.inRoom(copy), let e = model.objectEntities[copy] else { return }
        // room coordinates have y pointing down
        e.setPosition([meters(p.x), -meters(p.y), meters(p.z)], relativeTo: nil)
    }

    /// Letting go sets it down there and remembers the spot. A short tug puts it back.
    private func letGo(_ key: String, _ t: Vector3D) async {
        defer { carrying = false }
        await preparing?.value   // a quick pull can end before the room has opened
        preparing = nil
        let moved = SIMD3(meters(t.x), -meters(t.y), meters(t.z))
        guard let copy = carried else { return }   // the room didn't open
        guard simd_length(moved) > 0.08 else {
            // a short tug: it goes back
            if !carriedWasOut { model.putOut.remove(copy) }
            model.dropCopy(copy)   // (only a new copy that was never set down goes)
            model.voice[key] = nil
            return
        }
        guard model.inRoom(copy) else { return }
        if model.objectEntities[copy]?.isEnabled == true, let e = model.objectEntities[copy] {
            await model.pin(copy, entity: e)
        } else {
            // the object wasn't built yet while carried: set it down in front of you, the way
            // it was pulled
            await model.dropIn(copy, nudge: moved)
        }
        model.moveAudio()   // it plays from where it now stands
    }

    @ViewBuilder private func styles(key: String) -> some View {
        let options = ObjectVariants.of(obj.shape)
        if options.count > 1 {
            let current = model.variant(for: key, shape: obj.shape)
            HStack(spacing: 10) {
                ForEach(Array(options.enumerated()), id: \.element.id) { i, v in
                    let on = v.id == current?.id
                    Button {
                        Task { await model.setVariant(v.id, roomID: room.id, objectID: obj.id, restyleInRoom: false) }
                    } label: {
                        VariantThumbnail(shape: obj.shape, variant: v, size: 64, spill: 1.1, index: i, speed: 0.5)
                            .padding(6)
                            .background { GazeBox(radius: 18) }
                            .overlay(alignment: .bottom) { ChosenDot(on: on).offset(y: 8) }
                            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .hoverEffectGroup()
                    .accessibilityLabel(v.name)
                }
            }
        }
    }

    private func round(_ icon: String, _ label: String, action: @escaping () async -> Void) -> some View {
        Button { Task { await action() } } label: {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.black)
                .frame(width: 42, height: 42)
                .background(Theme.lime, in: Circle())
                .contentShape(.hoverEffect, Circle())
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .accessibilityLabel(label)
    }
}

/// Everything you set once: the server, walk-up hand-over, the virtual furniture, saved spots.
private struct SettingsPopover: View {
    @Environment(AppModel.self) private var model
    let reconnect: () async -> Void

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                TextField("Server", text: $model.backendURLString)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                    .frame(width: 280)
                Button("Reconnect") { Task { await reconnect() } }
            }
            Toggle("Walk-up hand-over", isOn: $model.walkUpEnabled)
            Toggle("Show virtual furniture", isOn: $model.showScaffold)
            HStack {
                Text("\(model.placed.count) placed").foregroundStyle(.secondary)
                Spacer()
                Button("Forget all spots", role: .destructive) { Task { await model.forgetAllSpots() } }
            }
            if let status = model.anchors.status {
                Label(status, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
        }
        .padding(24)
        .frame(width: 460)
    }
}
