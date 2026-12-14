import SwiftUI

// Liking a song, the way people mark a record they love: a heart drawn on
// the sleeve with a silver paint pen (and a tick beside the song on the back
// of the sleeve). Taking the like back rubs it out. Disliking leaves no
// mark. Both live in the right-click menu on the sleeve and the record, and
// in the Record menu (⌘L likes).

/// A heart drawn in one go: from the bottom tip round both lobes and a
/// little past the start, a touch uneven, as by hand.
struct PenHeartShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let steps = 160
        let start = Double.pi, end = 3 * Double.pi + 0.28
        for i in 0...steps {
            let theta = start + (end - start) * Double(i) / Double(steps)
            let wobble = 1 + 0.035 * sin(5 * theta + 1.2) + 0.02 * sin(9 * theta)
            let x = 16 * pow(sin(theta), 3) * wobble
            let y = -(13 * cos(theta) - 5 * cos(2 * theta) - 2 * cos(3 * theta) - cos(4 * theta)) * wobble
            // The curve spans about -17…17 across and -12…17 down.
            let point = CGPoint(x: rect.midX + CGFloat(x) / 34 * rect.width,
                                y: rect.midY + CGFloat(y - 2.5) / 30 * rect.height)
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}

/// A quick tick, as beside a favourite on a tracklist.
struct PenTickShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY + rect.height * 0.05))
        path.addQuadCurve(to: CGPoint(x: rect.minX + rect.width * 0.36, y: rect.maxY),
                          control: CGPoint(x: rect.minX + rect.width * 0.2, y: rect.maxY - rect.height * 0.1))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                          control: CGPoint(x: rect.minX + rect.width * 0.55, y: rect.midY - rect.height * 0.2))
        return path
    }
}

/// Silver paint pen: bright, slightly metallic, a hair of shadow so it
/// reads on light covers too. `drawn` runs the pen along the shape; `rub`
/// smears it sideways, thins it, and it's gone.
struct PenInk<S: Shape>: View {
    let shape: S
    let drawn: Double
    let width: CGFloat
    var rub: Double = 0

    var body: some View {
        ZStack {
            shape.trim(from: 0, to: drawn)
                .stroke(LinearGradient(colors: [.white, Color(white: 0.78), .white.opacity(0.92)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            // The paint's wet highlight.
            shape.trim(from: 0, to: drawn)
                .stroke(.white.opacity(0.35), style: StrokeStyle(lineWidth: width * 0.35, lineCap: .round))
                .offset(x: -width * 0.15, y: -width * 0.15)
        }
        .shadow(color: .black.opacity(0.35), radius: width * 0.3, y: width * 0.15)
        .blur(radius: width * 0.9 * rub)
        .scaleEffect(x: 1 + 0.12 * rub, y: 1 - 0.04 * rub)
        .offset(x: width * 2 * sin(rub * .pi * 3) * rub)
        .opacity(1 - rub)
    }
}

/// One pose of a pen mark, for its transitions: drawn on when it appears,
/// rubbed out when it goes.
private struct PenPose<S: Shape>: ViewModifier, @preconcurrency Animatable {
    let shape: S
    let width: CGFloat
    var drawn: Double
    var rub: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(drawn, rub) }
        set { drawn = newValue.first; rub = newValue.second }
    }

    func body(content: Content) -> some View {
        content.overlay { PenInk(shape: shape, drawn: drawn, width: width, rub: rub) }
    }
}

/// A pen mark that's there while `marked`. It's drawn on / rubbed out only
/// when the change comes in an animation (a click, the menu, ⌘L); a new
/// song's mark is simply there.
struct PenMark<S: Shape>: View {
    let shape: S
    let marked: Bool
    let width: CGFloat

    var body: some View {
        ZStack {
            if let pose = LikeHeartDebug.shared.pose {
                // Snapshot hook: the mark held at one point of its animation.
                Color.clear.modifier(PenPose(shape: shape, width: width, drawn: pose.drawn, rub: pose.rub))
            } else if marked {
                Color.clear
                    .modifier(PenPose(shape: shape, width: width, drawn: 1, rub: 0))
                    .transition(.asymmetric(
                        insertion: .modifier(active: PenPose(shape: shape, width: width, drawn: 0, rub: 0),
                                             identity: PenPose(shape: shape, width: width, drawn: 1, rub: 0)),
                        removal: .modifier(active: PenPose(shape: shape, width: width, drawn: 1, rub: 1),
                                           identity: PenPose(shape: shape, width: width, drawn: 1, rub: 0))))
            }
        }
        .allowsHitTesting(false)
    }
}

/// The heart on a sleeve's front cover, low on its right, sized to the
/// sleeve (`fraction` of its width).
struct SleeveHeart: View {
    let liked: Bool
    let sleeveSize: CGFloat
    var fraction: CGFloat = 0.125
    var inset: (bottom: CGFloat, trailing: CGFloat) = (0.08, 0.14)

    var body: some View {
        let width = sleeveSize * fraction
        PenMark(shape: PenHeartShape(), marked: liked, width: max(width * 0.068, 1.2))
            .frame(width: width, height: width * 0.9)
            .rotationEffect(.degrees(-9))
            .padding(.bottom, sleeveSize * inset.bottom)
            .padding(.trailing, sleeveSize * inset.trailing)
            .frame(width: sleeveSize, height: sleeveSize, alignment: .bottomTrailing)
    }
}

/// The deck sleeve's heart, and the way to it: with the pointer on the
/// sleeve, a faint dashed sketch of the heart shows where the pen would go.
/// Click it and the pen draws the heart; hover a drawn heart and it lifts a
/// little, click it and it's rubbed out. Only the heart's own corner takes
/// the click; the rest of the sleeve still flips it.
struct SleeveLikeHeart: View {
    let status: PlayerState.LikeStatus
    let sleeveSize: CGFloat
    /// The pointer is somewhere on the sleeve's front.
    let sleeveHovered: Bool
    let onToggle: () -> Void

    @State private var hovering = false
    /// "Like" is spelled out on every hover of the sleeve until the heart
    /// has been used once; after that only over the heart itself.
    @AppStorage("likeHeartHintSeen") private var hintSeen = false

    var body: some View {
        let width = sleeveSize * 0.125
        let liked = status == .like
        let usable = status != .unavailable
        let debug = LikeHeartDebug.shared.hover
        let overSleeve = usable && (sleeveHovered || debug != nil)
        let overHeart = usable && (hovering || debug == .heart)
        let showHint = overHeart || (overSleeve && !liked && !(debug == nil ? hintSeen : debug != .sleeveFirst))

        ZStack {
            if overSleeve && !liked {
                // The pencil sketch the pen will go over.
                PenHeartShape()
                    .stroke(Color.white.opacity(overHeart ? 0.62 : 0.34),
                            style: StrokeStyle(lineWidth: max(width * 0.035, 1), lineCap: .round,
                                               dash: [width * 0.075, width * 0.065]))
                    .shadow(color: .black.opacity(0.35), radius: 1.5, y: 0.5)
                    .transition(.opacity)
            }
            PenMark(shape: PenHeartShape(), marked: liked, width: max(width * 0.068, 1.2))
                // Over a drawn heart: it lifts, ready to be rubbed out.
                .opacity(liked && overHeart ? 0.72 : 1)
                .scaleEffect(liked && overHeart ? 1.06 : 1)
        }
        .frame(width: width, height: width * 0.9)
        .overlay(alignment: .leading) {
            if showHint {
                Text(liked ? "Unlike" : "Like")
                    .font(.system(size: max(width * 0.2, 10), design: .serif).italic())
                    .foregroundStyle(.white.opacity(0.7))
                    .shadow(color: .black.opacity(0.5), radius: 2, y: 0.5)
                    .fixedSize()
                    // Just left of the heart, running leftwards.
                    .frame(width: 0, alignment: .trailing)
                    .offset(x: -width * 0.1, y: width * 0.08)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .contentShape(Rectangle())
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.15)) { hovering = inside }
        }
        .onTapGesture {
            hintSeen = true
            onToggle()
        }
        .pointerStyle(usable ? .link : nil)
        .help(liked ? "Unlike: rub the heart out" : "Like")
        .allowsHitTesting(usable)
        .rotationEffect(.degrees(-9))
        .padding(.bottom, sleeveSize * 0.08)
        .padding(.trailing, sleeveSize * 0.14)
        .frame(width: sleeveSize, height: sleeveSize, alignment: .bottomTrailing)
    }
}

// MARK: - Liking

@MainActor
enum LikeActions {
    /// Like (or take the like back) / dislike (or take it back), with the
    /// pen's own timing: a heart takes a moment to draw, rubbing out less.
    static func toggle(_ thumb: PlayerState.LikeStatus, state: PlayerState, commands: PlayerController) {
        let liking = thumb == .like && state.likeStatus != .like
        let unliking = state.likeStatus == .like
        if liking {
            withAnimation(.easeInOut(duration: 0.8)) { commands.toggleLike(thumb) }
        } else if unliking {
            withAnimation(.easeOut(duration: 0.55)) { commands.toggleLike(thumb) }
        } else {
            commands.toggleLike(thumb)
        }
    }
}

/// Right-click on the sleeve or the record: Like / Not for me, ticked when
/// they're the song's. Nothing while there's no like to drive (signed out).
struct LikeMenuItems: View {
    let state: PlayerState
    let commands: PlayerController

    var body: some View {
        if state.hasTrack, state.likeStatus != .unavailable {
            Toggle("Like", isOn: binding(.like))
                .keyboardShortcut("l", modifiers: .command)
            Toggle("Not for Me", isOn: binding(.dislike))
        }
    }

    private func binding(_ thumb: PlayerState.LikeStatus) -> Binding<Bool> {
        Binding(get: { state.likeStatus == thumb },
                set: { _ in LikeActions.toggle(thumb, state: state, commands: commands) })
    }
}

/// Snapshot hook: holds every pen mark at one point of its animation.
@MainActor
@Observable
final class LikeHeartDebug {
    static let shared = LikeHeartDebug()
    var pose: (drawn: Double, rub: Double)?
    /// Holds the deck sleeve's heart as if the pointer were on it.
    enum Hover: String { case sleeve, sleeveFirst = "sleeve-first", heart }
    var hover: Hover?
}
