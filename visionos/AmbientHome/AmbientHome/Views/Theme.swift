import SwiftUI
import UIKit

/// One look for the whole app, after Spotify's "listening place" cards: lime type, wide and heavy
/// for titles (system fonts read best on Vision Pro), on clear glass.
enum Theme {
    static let lime = Color(red: 0.80, green: 0.96, blue: 0.42)
    static let limeSoft = lime.opacity(0.75)
    /// Music words in the longer explanations (genres, instruments, moods): a warm pink that
    /// stands apart from the lime.
    static let accent = Color(red: 1.0, green: 0.60, blue: 0.80)

    static func title(_ size: CGFloat) -> Font { .system(size: size, weight: .black).width(.expanded) }
    static func label(_ size: CGFloat) -> Font { .system(size: size, weight: .bold).width(.expanded) }
    static func body(_ size: CGFloat) -> Font { .system(size: size, weight: .medium) }
    static func strong(_ size: CGFloat) -> Font { .system(size: size, weight: .heavy) }

    /// No album art in the catalogue, so every song gets one of the Hackathon illustrations
    /// (`pic/`, bundled small as Covers/cover_NN.jpg). Same song → same picture, every time.
    static let coverCount = 23
    static func cover(for trackID: String) -> UIImage? {
        let n = trackID.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % coverCount + 1
        return UIImage(named: String(format: "cover_%02d.jpg", n))
    }
}

extension View {
    /// Clear glass: a light frosted blur you can see the room through, with a bright rim. With
    /// `glow`, the breathing colour sits in the same background, so glass and glow share one frame.
    /// (The shadow is on the glass shape only, not the content, so it doesn't draw a second edge.)
    func liquidGlass(_ radius: CGFloat = 32, glow: Bool? = nil, spread: CGFloat = 20) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background {
            ZStack {
                if let glow { BreathingGlow(radius: radius, active: glow, spread: spread) }
                shape.fill(.ultraThinMaterial).opacity(0.55)
                    .shadow(color: .black.opacity(0.15), radius: 16, y: 6)
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.08)],
                                                  startPoint: .topLeading, endPoint: .bottomTrailing),
                                   lineWidth: 1.2)
            }
        }
    }
}

/// Text that appears a few characters at a time behind a blinking "|" caret, like someone typing.
/// Accepts markdown **bold**. Restarts when the text changes.
struct TypewriterText: View {
    let text: String
    var size: CGFloat = 20
    var color: Color = Theme.lime
    /// Colour for **bold** words; nil keeps them the text colour.
    var strongColor: Color? = nil
    var charactersPerSecond: Double = 34
    var onDone: () -> Void = {}
    @State private var shown = 0
    @State private var done = false

    private var full: AttributedString {
        var a = (try? AttributedString(markdown: text)) ?? AttributedString(text)
        a.font = Theme.body(size)
        for run in a.runs where run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true {
            a[run.range].font = Theme.strong(size)
            if let strongColor { a[run.range].foregroundColor = strongColor }
        }
        return a
    }

    var body: some View {
        let all = full
        let count = all.characters.count
        let end = all.index(all.startIndex, offsetByCharacters: min(shown, count))
        TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
            // solid while typing, blinking once it's finished
            let on = !done || Int(ctx.date.timeIntervalSinceReferenceDate * 2) % 2 == 0
            (Text(AttributedString(all[all.startIndex..<end]))
             + Text("|").font(Theme.body(size)).foregroundColor(on ? Theme.lime : .clear))
                .foregroundStyle(color)
                .lineSpacing(size * 0.3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: text) {
            shown = 0
            done = false
            let chars = Array(all.characters)
            while shown < chars.count {
                let last = shown > 0 ? chars[shown - 1] : " "
                let pause = ".!?—".contains(last) ? 0.3 : 0   // a breath after each sentence
                try? await Task.sleep(for: .seconds(1 / charactersPerSecond + pause))
                if Task.isCancelled { return }
                shown += 1
            }
            done = true
            onDone()
        }
    }
}

/// The soft colour that blooms around a card's edge while music plays (after Spotify Wrapped):
/// pink, violet, lime and amber drift slowly round the border and the whole glow breathes in and
/// out, about once every four seconds. Off when nothing is playing.
struct BreathingGlow: View {
    var radius: CGFloat
    var active: Bool
    /// How far the soft glow reaches; keep it inside the clear space around the view.
    var spread: CGFloat = 20
    static let colours: [Color] = [
        Color(red: 1.0, green: 0.45, blue: 0.70), Color(red: 0.62, green: 0.50, blue: 1.0),
        Theme.lime, Color(red: 1.0, green: 0.70, blue: 0.35), Color(red: 1.0, green: 0.45, blue: 0.70),
    ]

    @State private var turning = false
    @State private var breathing = false

    var body: some View {
        // a colour wheel spun behind the border and masked to it (rotation animates cheaply; no
        // per-frame redraw). The wheel is sized to the view's diagonal, so it covers every edge
        // of a wide card, not just a circle in the middle.
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        GeometryReader { geo in
            let d = (geo.size.width * geo.size.width + geo.size.height * geo.size.height).squareRoot() * 1.1
            let wheel = Circle()
                .fill(AngularGradient(colors: Self.colours, center: .center))
                .frame(width: d, height: d)
                .rotationEffect(.degrees(turning ? 360 : 0))
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
            ZStack {
                wheel.mask(shape.strokeBorder(lineWidth: spread)).blur(radius: spread * 0.9)
                    .opacity(breathing ? 0.95 : 0.4)
                wheel.mask(shape.strokeBorder(lineWidth: 2))
                    .opacity(breathing ? 0.9 : 0.5)
            }
        }
        .opacity(active ? 1 : 0)
        .onAppear {
            withAnimation(.linear(duration: 14).repeatForever(autoreverses: false)) { turning = true }
            withAnimation(.easeInOut(duration: 2).repeatForever(autoreverses: true)) { breathing = true }
        }
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.8), value: active)
    }
}
