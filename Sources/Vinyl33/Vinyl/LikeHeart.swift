import SwiftUI

// Liking a song, the way people mark a record they love: a heart drawn on
// the sleeve with a silver paint pen (and a tick beside the song on the back
// of the sleeve). Taking the like back rubs it out. Disliking leaves no
// mark. Both live in the right-click menu on the sleeve and the record, and
// in the Song menu (⌘L likes).

/// Rubbing a mark out: smeared sideways, thinned, and gone.
private struct RubOut: ViewModifier, @preconcurrency Animatable {
    let width: CGFloat
    var rub: Double

    var animatableData: Double {
        get { rub }
        set { rub = newValue }
    }

    func body(content: Content) -> some View {
        content
            .blur(radius: width * 0.9 * rub)
            .scaleEffect(x: 1 + 0.12 * rub, y: 1 - 0.04 * rub)
            .offset(x: width * 2 * sin(rub * .pi * 3) * rub)
            .opacity(1 - rub)
    }
}

/// Set the moment the listener likes a song, so the marks that appear
/// because of it are drawn by hand; marks that appear for any other reason
/// (a new song, a like made in the web player) are simply there.
@MainActor
final class PenCue {
    static let shared = PenCue()
    private var at = Date.distantPast
    func liked() { at = Date() }
    var isFresh: Bool { Date().timeIntervalSince(at) < 0.5 }
    /// The pen may still be drawing what that like started.
    var isDrawing: Bool { Date().timeIntervalSince(at) < PenTiming.total }
}

/// A mark that draws itself if it appeared because of a like just now:
/// the pen traces the line and lifts away. Otherwise it's simply there.
private struct PenDrawing<S: Shape>: View {
    let shape: S
    let width: CGFloat
    @State private var start: Date?
    @State private var done = false

    init(shape: S, width: CGFloat) {
        self.shape = shape
        self.width = width
        // Decided as the mark is made, so the first frame is already right.
        _start = State(initialValue: PenCue.shared.isFresh ? Date() : nil)
    }

    var body: some View {
        Group {
            if let start, !done {
                TimelineView(.animation) { timeline in
                    let t = timeline.date.timeIntervalSince(start)
                    PenStroke(shape: shape, width: width, progress: PenTiming.progress(t),
                              pen: PenTiming.penLift(t))
                }
            } else {
                PenStroke(shape: shape, width: width)
            }
        }
        .onAppear {
            guard start != nil else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + PenTiming.total + 0.05) { done = true }
        }
    }
}

/// A pen mark that's there while `marked`: drawn by hand when it comes from
/// a like (a click, the menu, ⌘L), rubbed out when the like is taken back.
/// A new song's mark is simply there.
struct PenMark<S: Shape>: View {
    let shape: S
    let marked: Bool
    let width: CGFloat

    var body: some View {
        ZStack {
            // Always full size, so nothing grows into place (and drags the
            // mark with it) when the mark appears inside a like's animation.
            Color.clear
            if let pose = LikeHeartDebug.shared.pose {
                // Snapshot hook: the mark held at one point of its animation.
                PenStroke(shape: shape, width: width, progress: pose.drawn,
                          pen: pose.drawn < 1 ? 0 : pose.lift)
                    .modifier(RubOut(width: width, rub: pose.rub))
            } else if marked {
                PenDrawing(shape: shape, width: width)
                    .transition(.asymmetric(
                        insertion: .identity,
                        removal: .modifier(active: RubOut(width: width, rub: 1),
                                           identity: RubOut(width: width, rub: 0))))
            }
        }
        // Appearing, the mark is only ever drawn in place by the pen: none of
        // the like's animation reaches it (no slide, scale or fade in). Going,
        // the like's animation carries the rub-out.
        .transaction { if marked { $0.animation = nil } }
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
    /// Off from a click on the heart until the pointer next leaves it, so a
    /// heart that's just been drawn isn't lifted for unliking under the
    /// pointer that drew it.
    @State private var settled = true
    /// "Like" is spelled out on every hover of the sleeve until the heart
    /// has been used once; after that only over the heart itself.
    @AppStorage("likeHeartHintSeen") private var hintSeen = false

    var body: some View {
        let width = sleeveSize * 0.125
        let liked = status == .like
        let usable = status != .unavailable
        let debug = LikeHeartDebug.shared.hover
        // The welcome tour is on it: there without the pointer.
        let pointedOut = LikeHeartDebug.shared.isPointedOut
        let overSleeve = usable && (sleeveHovered || debug != nil || pointedOut)
        let overHeart = usable && (hovering || debug == .heart)
        let lifts = liked && overHeart && settled && !PenCue.shared.isDrawing
        let showHint = !pointedOut && ((overHeart && (!liked || settled))
            || (overSleeve && !liked && !(debug == nil ? hintSeen : debug != .sleeveFirst)))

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
                .opacity(lifts ? 0.72 : 1)
                .scaleEffect(lifts ? 1.06 : 1)
        }
        .frame(width: width, height: width * 0.9)
        .tourStop(.like, .around, there: usable)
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
            withAnimation(.easeOut(duration: 0.15)) {
                hovering = inside
                if !inside { settled = true }
            }
        }
        .onTapGesture {
            hintSeen = true
            settled = false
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
            PenCue.shared.liked()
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

/// Snapshot hook: holds every pen mark at one point of its animation. The
/// welcome tour points the deck sleeve's heart out through it too.
@MainActor
@Observable
final class LikeHeartDebug {
    static let shared = LikeHeartDebug()
    var pose: (drawn: Double, rub: Double, lift: Double)?
    /// Holds the deck sleeve's heart as if the pointer were on it.
    enum Hover: String { case sleeve, sleeveFirst = "sleeve-first", heart }
    var hover: Hover?

    private(set) var isPointedOut = false

    func pointOut(_ on: Bool) {
        guard on != isPointedOut else { return }
        withAnimation(.easeInOut(duration: 0.6)) { isPointedOut = on }
    }
}
