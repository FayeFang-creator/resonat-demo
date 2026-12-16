import SwiftUI

/// The card that floats above the object that's playing.
///   an illustration as the cover, set at a tilt and breaking out of the top-left corner
///   song title / artist / one "Because …" line, typed out
///   pinch the card → the details unfold: why this, now · about the song · keep / not here / next ·
///   style
/// The control window shows the same card.
struct NowPlayingCard: View {
    @Environment(AppModel.self) private var model
    @State private var whyDone = false
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace

    /// Widest the panel gets; in a narrower window it shrinks to fit and the text wraps.
    var width: CGFloat = 640
    /// In the window the cover is drawn here; in the room it's its own entity (CoverView) that
    /// floats in front of this corner and swings on its own.
    var inlineCover = true

    // layout: the cover hangs over the panel's top-left corner
    static let coverSize = CGSize(width: 150, height: 180)
    /// Clear space around the whole card for the breathing glow and the styles that spill over.
    static let glowPad: CGFloat = 36
    /// Full width of the card view in the room (glow + cover overhang + panel).
    static var cardWidthPoints: CGFloat { 640 + coverOverhang.width + glowPad * 2 }
    static let coverOverhang = CGSize(width: 28, height: 44)   // how far it sticks out
    private var coverSize: CGSize { Self.coverSize }
    private var coverOverhang: CGSize { Self.coverOverhang }
    private let pad: CGFloat = 46

    var body: some View {
        if let spot = model.active, let card = spot.current, let obj = model.object(spot.roomID, spot.objectID) {
            ZStack(alignment: .topLeading) {
                panel(card: card, obj: obj, spot: spot)
                    .padding(.top, coverOverhang.height)
                    .padding(.leading, coverOverhang.width)
                if inlineCover {
                    CoverView(trackID: card.trackId)
                        .onTapGesture { Task { await model.toggleCard() } }
                }
            }
            .frame(maxWidth: width + coverOverhang.width, alignment: .topLeading)
            .padding(Self.glowPad)
            .animation(.easeOut(duration: 0.25), value: model.cardExpanded)
            .onChange(of: card.trackId) { whyDone = false }
        }
    }

    // MARK: Panel

    private func panel(card: AmbientCard, obj: HomeObject, spot: ActiveSpot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 36) {
                header(card: card)
                TypewriterText(text: card.objectWhy.because ?? card.objectWhy.text, size: 22)
                    .id(card.trackId)
            }
            .contentShape(Rectangle())
            .onTapGesture { Task { await model.toggleCard() } }

            if model.cardExpanded {
                details(card: card, obj: obj, spot: spot)
                    .padding(.top, 34)
                    .transition(.opacity)
            }
        }
        .padding(pad)
        .frame(maxWidth: width, alignment: .leading)
        .liquidGlass(36, glow: !model.audioLoading)
    }

    /// Title and artist sit to the right of the cover; the row is as tall as the part of the cover
    /// inside the panel, so the typed line always starts below the picture.
    private func header(card: AmbientCard) -> some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text(card.title)
                    .font(Theme.title(28))
                    .foregroundStyle(Theme.lime)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
                Text(card.artist)
                    .font(Theme.body(20))
                    .foregroundStyle(Theme.limeSoft)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if model.audioLoading {
                ProgressView().tint(Theme.lime)
            } else {
                Image(systemName: model.cardExpanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.limeSoft)
            }
        }
        .padding(.leading, max(0, coverSize.width - coverOverhang.width - pad + 28))
        .frame(minHeight: coverSize.height - coverOverhang.height - pad + 8, alignment: .center)
    }

    // MARK: Details (after a pinch)

    @ViewBuilder
    private func details(card: AmbientCard, obj: HomeObject, spot: ActiveSpot) -> some View {
        VStack(alignment: .leading, spacing: 30) {
            Rectangle().fill(Theme.lime.opacity(0.3)).frame(height: 1)
            if let n = model.narration {
                section("Why this, now") {
                    TypewriterText(text: n.why, size: 18, color: Theme.lime.opacity(0.92),
                                   strongColor: Theme.accent) { whyDone = true }
                }
                if whyDone {
                    section("About the song") {
                        TypewriterText(text: n.story, size: 18, color: Theme.lime.opacity(0.92),
                                   strongColor: Theme.accent)
                    }
                }
            } else if model.narrationLoading {
                HStack(spacing: 10) {
                    ProgressView().tint(Theme.lime)
                    Text("Listening…").font(Theme.body(17)).foregroundStyle(Theme.limeSoft)
                }
            }
            controls(card: card)   // above the styles, which hang over the card's bottom edge
            styles(obj: obj, spot: spot)
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(Theme.label(14))
                .tracking(1.5)
                .foregroundStyle(Theme.limeSoft)
            content()
        }
    }

    private func controls(card: AmbientCard) -> some View {
        // keep / not here as icons; Home (back to the home window: the room's objects are put
        // away there, the two are never on at once) as a clear outline
        HStack(spacing: 14) {
            pill(nil, icon: model.liked.contains(card.cyaniteId) ? "heart.fill" : "heart") { await model.like() }
                .accessibilityLabel(model.liked.contains(card.cyaniteId) ? "Kept" : "Keep")
            pill(nil, icon: "hand.thumbsdown") { await model.dislike() }
                .accessibilityLabel("Not here")
            pill("Home", icon: "house", outlined: true) {
                await model.moveAudioToWindow()   // the song keeps going, now from the window
                await dismissImmersiveSpace()     // leaving the space brings the home window back
            }
        }
    }

    private func pill(_ title: String?, icon: String, outlined: Bool = false,
                      action: @escaping () async -> Void) -> some View {
        Button { Task { await action() } } label: {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 15, weight: .semibold))
                if let title { Text(title).font(Theme.label(17)).lineLimit(1).fixedSize() }
            }
            .foregroundStyle(outlined ? Theme.lime : .black)
            .padding(.horizontal, title == nil ? 14 : 20).padding(.vertical, 12)
            .frame(minWidth: 46)
            .background {
                if outlined {
                    Capsule().fill(.white.opacity(0.08))
                    Capsule().strokeBorder(Theme.lime.opacity(0.55), lineWidth: 1.5)
                } else {
                    Capsule().fill(Theme.lime)
                }
            }
            .contentShape(.hoverEffect, Capsule())
        }
        .buttonStyle(.plain)
        .hoverEffect()
    }

    /// Colour and look for this object: little live models, no tiles, turning slowly. They hang
    /// over the card's bottom edge. The material (genre) stays; the style leans the music.
    @ViewBuilder private func styles(obj: HomeObject, spot: ActiveSpot) -> some View {
        let options = ObjectVariants.of(obj.shape)
        if options.count > 1 {
            let current = model.variant(for: spot.key, shape: obj.shape)
            section("Style · \(current?.name ?? "")") {
                HStack(alignment: .bottom, spacing: 18) {
                    ForEach(Array(options.enumerated()), id: \.element.id) { i, v in
                        let on = v.id == current?.id
                        Button {
                            Task { await model.setVariant(v.id, roomID: spot.roomID, objectID: spot.objectID) }
                        } label: {
                            // all the same size and all turning; the clear glass box follows your
                            // eyes, the chosen one has a lime dot
                            VariantThumbnail(shape: obj.shape, variant: v, size: 112, spill: 1.15, index: i)
                                .padding(10)
                                .background { GazeBox(radius: 28) }
                                .overlay(alignment: .bottom) { ChosenDot(on: on).offset(y: 10) }
                                .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 28, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .hoverEffectGroup()
                        .accessibilityLabel(v.name)
                        .animation(.easeOut(duration: 0.25), value: on)
                    }
                }
                .padding(.bottom, -(pad + 34))   // spill past the card's bottom edge
            }
        }
    }
}

/// The illustration that stands in for album art, cut out as a postage stamp (perforated edge,
/// no paper border), with a soft shadow, set at a tilt.
struct CoverView: View {
    let trackID: String
    var size: CGSize = NowPlayingCard.coverSize
    var tilt: Double = Self.tilt
    static let tilt: Double = -12

    var body: some View {
        Group {
            if let img = Theme.cover(for: trackID) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                Theme.lime.opacity(0.3)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(StampShape(tooth: min(size.width, size.height) * 0.035))
        .shadow(color: .black.opacity(0.35), radius: 14, x: 3, y: 10)
        .rotationEffect(.degrees(tilt))
    }
}

/// A rectangle with a postage stamp's perforations: round bites taken out all round the edge.
struct StampShape: Shape {
    var tooth: CGFloat = 6

    func path(in r: CGRect) -> Path {
        var holes = Path()
        func bite(_ x: CGFloat, _ y: CGFloat) {
            holes.addEllipse(in: CGRect(x: x - tooth, y: y - tooth, width: tooth * 2, height: tooth * 2))
        }
        let nx = max(2, Int((r.width / (tooth * 2.8)).rounded())), ny = max(2, Int((r.height / (tooth * 2.8)).rounded()))
        for i in 0...nx {
            let x = r.minX + r.width * CGFloat(i) / CGFloat(nx)
            bite(x, r.minY); bite(x, r.maxY)
        }
        for j in 1..<ny {
            let y = r.minY + r.height * CGFloat(j) / CGFloat(ny)
            bite(r.minX, y); bite(r.maxX, y)
        }
        return Path(r).subtracting(holes)
    }
}

/// A clear glass box that shows only while you look at the control it sits behind (the app never
/// learns where you look: the system fades it in).
struct GazeBox: View {
    var radius: CGFloat
    var body: some View {
        let r = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            r.fill(.white.opacity(0.14))
            r.strokeBorder(.white.opacity(0.5), lineWidth: 1.5)
        }
        .hoverEffect { effect, isActive, _ in effect.opacity(isActive ? 1 : 0) }
    }
}

/// Marks the chosen style.
struct ChosenDot: View {
    var on: Bool
    var body: some View {
        Circle().fill(Theme.lime).frame(width: 7, height: 7).opacity(on ? 1 : 0)
    }
}
