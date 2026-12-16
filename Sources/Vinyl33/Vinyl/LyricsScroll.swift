import SwiftUI

/// Timed lyrics that keep the line being sung in the middle, on the deck's
/// panel and in the mini player. Scrolled by hand they stay where they're
/// put, then glide back a few seconds after they're let go.
struct LyricsScroll<Content: View>: View {
    /// The line being sung (-1: none yet). `content` gives its lines their
    /// index as their id.
    let current: Int
    let now: Date
    @ViewBuilder let content: () -> Content

    @State private var follow = LyricsFollow()

    var body: some View {
        let following = follow.isFollowing(at: now)
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false, content: content)
                .onAppear {
                    if current >= 0 { proxy.scrollTo(current, anchor: .center) }
                }
                .onChange(of: current) { _, index in
                    guard following else { return }
                    withAnimation(.easeInOut(duration: 0.35)) {
                        proxy.scrollTo(max(index, 0), anchor: .center)
                    }
                }
                .onChange(of: following) { _, following in
                    guard following else { return }
                    withAnimation(.easeInOut(duration: 1.1)) {
                        proxy.scrollTo(max(current, 0), anchor: .center)
                    }
                }
                .onScrollPhaseChange { _, phase in
                    switch phase {
                    case .tracking, .interacting, .decelerating: follow.handOn()
                    case .idle, .animating: follow.handOff(at: now)
                    @unknown default: break
                    }
                }
        }
    }
}

/// Whether the lyrics follow the song, or the listener is reading ahead.
struct LyricsFollow: Equatable {
    /// How long after the last scroll by hand they follow again.
    static let pause: TimeInterval = 4
    /// Timed lines taking over from the plain words.
    static let swap = Animation.easeInOut(duration: 1)

    private var isHeld = false
    private var letGo: Date?

    mutating func handOn() { isHeld = true }

    mutating func handOff(at now: Date) {
        guard isHeld else { return } // only the song's own scrolling
        (isHeld, letGo) = (false, now)
    }

    func isFollowing(at now: Date) -> Bool {
        if isHeld { return false }
        guard let letGo else { return true }
        return now.timeIntervalSince(letGo) >= Self.pause
    }
}

extension AnyTransition {
    /// One text taking another's place: the old one fades away, then the
    /// new one fades in, so they're never read through each other.
    static func inTurn(_ seconds: Double) -> AnyTransition {
        .asymmetric(insertion: .opacity.animation(.easeInOut(duration: seconds * 0.6).delay(seconds * 0.4)),
                    removal: .opacity.animation(.easeInOut(duration: seconds * 0.45)))
    }
}
