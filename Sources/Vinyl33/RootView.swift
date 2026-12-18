import SwiftUI
import WebKit

/// Two faces, one window: the real music.youtube.com UI for browsing and
/// sign-in, and the vinyl deck for listening. The web view is ALWAYS in the
/// hierarchy (the deck draws over it) so audio never stops or throttles.
struct RootView: View {
    let state: PlayerState
    let history: HistoryStore
    let commands: PlayerController
    let webView: WKWebView
    /// The album wall that comes up when nothing has played for a while.
    let wall: AlbumWallModel
    /// The crate of new features that comes in after an update.
    let whatsNew: WhatsNewModel
    /// The welcome tour of the deck's controls.
    let tour: WelcomeTour
    /// Records for friends, going out and coming in.
    var gifts = GiftPost()
    var updates = UpdateChecker.shared
    /// The dust cover that comes down over the deck after a quiet minute.
    var lid = DustCoverModel()
    let onChangeMode: (DisplayMode) -> Void

    enum Mode {
        case browse, deck
    }

    @State private var mode: Mode = .browse
    /// The face What's New came in over, to go back to when it's closed.
    @State private var faceBefore: Mode?
    /// The song playing when What's New was set aside ("": none was).
    @State private var songBefore = ""
    /// The welcome tour came in over YouTube Music.
    @State private var tourFromBrowse = false
    /// A friend's record came in over YouTube Music.
    @State private var giftFromBrowse = false

    // Watched in a few steps, as `VinylView`'s body is: the compiler's
    // time goes up fast with one long chain.

    var body: some View {
        makingWayForWhatsNew
    }

    private var faces: some View {
        ZStack {
            WebViewContainer(webView: webView)
                .allowsHitTesting(mode == .browse)

            if mode == .deck {
                deck
                    .allowsHitTesting(!tour.isOn)
                    .transition(.opacity)
            }

            // Always offered, even with nothing playing (YTM hides its own
            // player bar then) — the deck must never be out of reach.
            if mode == .browse {
                deckChip
            }

            if whatsNew.isShown {
                WhatsNewView(model: whatsNew)
                    .zIndex(9)
            }

            if wall.isShown {
                AlbumWallView(model: wall)
                    .allowsHitTesting(!tour.isOn)
                    .transition(.opacity)
                    .zIndex(10)
            }

            if tour.isShown {
                TourLayer(tour: tour)
                    .id(tour.run)
                    .zIndex(11)
            }

            GiftLayer(gifts: gifts)
                .zIndex(12)
        }
        .environment(gifts)
        .environment(\.deckLight, state.artwork)
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
    }

    private var deck: VinylView {
        VinylView(state: state, history: history, commands: commands,
                  onBrowse: { browse() },
                  onChangeMode: onChangeMode, whatsNew: whatsNew, updates: updates, tour: tour, lid: lid)
    }

    private func browse() {
        withAnimation(.easeInOut(duration: 0.3)) { mode = .browse }
    }

    /// The face on top, and what's told of it.
    private var flipping: some View {
        faces
            .onChange(of: state.isPlaying) { (wasPlaying: Bool, isPlaying: Bool) in
                // Song starts while browsing → flip to the turntable.
                if !wasPlaying, isPlaying, mode == .browse, Settings.shared.autoFlipToDeck {
                    withAnimation(.easeInOut(duration: 0.35)) { mode = .deck }
                }
                // A song starting under What's New: its deck is what's wanted after.
                if !wasPlaying, isPlaying, Settings.shared.autoFlipToDeck { faceBefore = nil }
                wall.evaluate()
                tour.evaluate()
                lid.update(isPlaying: isPlaying, pausedSince: state.pausedSince)
            }
            .onChange(of: state.pausedSince, initial: true) {
                lid.update(isPlaying: state.isPlaying, pausedSince: state.pausedSince)
            }
            .onChange(of: mode, initial: true) {
                whatsNew.deckIsUp(mode == .deck)
                tour.deckIsUp(mode == .deck)
            }
    }

    /// The tour is of the deck: it comes up for it. With nothing playing
    /// at the end, YouTube Music comes back if that's where it began:
    /// there's a song to pick.
    private var makingWayForTheTour: some View {
        flipping
            .onChange(of: wall.isShown) { (_: Bool, shown: Bool) in tour.wallIsUp(shown) }
            .onChange(of: tour.isOn) { (_: Bool, on: Bool) in
                if on {
                    tourFromBrowse = mode == .browse
                    withAnimation(.easeInOut(duration: 0.35)) { mode = .deck }
                } else if tourFromBrowse, !state.isPlaying {
                    withAnimation(.easeInOut(duration: 0.35)) { mode = .browse }
                }
            }
            .onChange(of: gifts.arrival != nil) { (_: Bool, here: Bool) in
                if here { giftFromBrowse = mode == .browse }
                // It lands on the deck; not played, back to where it came in.
                guard here || (giftFromBrowse && !gifts.wasPlayed) else { return }
                withAnimation(.easeInOut(duration: 0.35)) { mode = here ? .deck : .browse }
            }
            .onChange(of: isDeckFree, initial: true) { (_: Bool, free: Bool) in
                updates.slip.deckIsFree(free)
            }
    }

    /// The deck is the face showing, with nothing over it.
    private var isDeckFree: Bool {
        mode == .deck && !whatsNew.isShown && !wall.isShown && !tour.isShown && !gifts.isShown
    }

    /// What's New is a crate on the deck: the deck comes up behind it,
    /// and the face it came in over comes back as it leaves (unless it
    /// leaves for a feature: those are on the deck; set aside, that face
    /// still counts when it's closed later, if no song started since).
    private var makingWayForWhatsNew: some View {
        makingWayForTheTour
            .onChange(of: whatsNew.isShown) { (_: Bool, shown: Bool) in
                if shown {
                    if !whatsNew.cameBack || mode == .browse {
                        faceBefore = mode
                    } else if state.isPlaying, song != songBefore {
                        faceBefore = nil
                    }
                    withAnimation(.easeInOut(duration: WhatsNewModel.Pace.scrim)) { mode = .deck }
                } else if whatsNew.isAside {
                    songBefore = state.isPlaying ? song : ""
                } else if let face = faceBefore {
                    mode = face
                    faceBefore = nil
                }
            }
            .onChange(of: whatsNew.isLeaving) { (_: Bool, leaving: Bool) in
                guard leaving, let face = faceBefore, !whatsNew.willComeBack else { return }
                faceBefore = nil
                guard whatsNew.leavingFor == nil else { return }
                withAnimation(.easeInOut(duration: WhatsNewModel.Pace.leaveFade).delay(0.2)) { mode = face }
            }
            .onChange(of: whatsNew.request) { (_: WhatsNewModel.Request?, request: WhatsNewModel.Request?) in
                if request?.action == .albumWall { wall.forceShow() }
                if request?.action == .welcomeTour { tour.begin() }
            }
            // A record picked on the wall: the deck comes back behind it.
            .onChange(of: wall.deckRequests) { mode = .deck }
    }

    private var song: String { state.title + "|" + state.artist }

    private var deckChip: some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.3)) { mode = .deck }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "opticaldisc.fill")
                            .font(.system(size: 12, weight: .bold))
                        Text("DECK")
                            .font(.system(size: 11, weight: .heavy, design: .monospaced))
                            .kerning(1.5)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(.black.opacity(0.78)))
                    .overlay(Capsule().stroke(.white.opacity(0.25), lineWidth: 1))
                    .shadow(color: .black.opacity(0.5), radius: 10, y: 4)
                }
                .buttonStyle(.plain)
                .padding(22)
            }
        }
    }
}

struct WebViewContainer: NSViewRepresentable {
    let webView: WKWebView

    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
