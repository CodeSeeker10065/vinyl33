import SwiftUI

/// Full-window vinyl deck, MD Vinyl-style layout: a big slightly-tilted album
/// sleeve on the left, the record overlapping it on the right with the track
/// title on its (spinning) label, a tonearm hanging from the top-right that
/// swings onto the record when music plays (drag it to seek), and one slim
/// bottom row holding transport, progress, and the recently-spun crate.
struct VinylView: View {
    let state: PlayerState
    let history: HistoryStore
    let commands: PlayerController
    let onBrowse: () -> Void
    /// Shrink to the mini player / dock pill (nil hides the buttons).
    var onChangeMode: ((DisplayMode) -> Void)?
    /// What's New, which comes in over the stage and opens things on it.
    var whatsNew: WhatsNewModel?
    /// The Update pill and its slip.
    var updates = UpdateChecker.shared
    /// The welcome tour, whose stops are this view's controls.
    var tour: WelcomeTour?

    var initialShowLyrics = false // snapshot/debug hook
    var initialShowQueue = false  // snapshot/debug hook
    var initialQueuePull: CrateModel.Pull = .none // snapshot/debug hook
    var initialDrop: RecordDrop? // snapshot/debug hook
    var initialSleeveFlipped = false // snapshot/debug hook
    var initialAlbumBack: AlbumBackModel? // snapshot/debug hook
    var initialShowShelf = false  // snapshot/debug hook
    var initialShelfPull: String? // snapshot/debug hook
    var turntable: Turntable? // snapshot/debug hook (else the saved choice)

    /// A friend's record landing on the deck.
    @Environment(GiftPost.self) private var gifts: GiftPost?
    @State private var spin = SpinModel()
    @State private var dragFraction: Double?
    @State private var showLyrics = false
    @State private var showQueue = false
    @State private var showShelf = false
    /// The friend's record on the deck was opened from the shelf.
    @State private var giftFromShelf = false
    @State private var showLooks = false
    /// A record taken from the queue crate on its way onto the turntable.
    @State private var drop: RecordDrop?
    /// The sleeve shows its back (kept across songs).
    @State private var sleeveFlipped = false
    @State private var albumBack = AlbumBackModel()
    /// The turntable the record sits on (View ▸ Turntable, the turntable button).
    @AppStorage(Settings.turntableKey) private var turntableChoice = Turntable.original.rawValue

    private var deckKind: Turntable { turntable ?? Turntable(rawValue: turntableChoice) ?? .original }

    private var turntableBinding: Binding<Turntable> {
        Binding(get: { deckKind }, set: { turntableChoice = $0.rawValue })
    }

    // The body's changes are watched in a few steps, one property each: as a
    // single chain it's more than a slower Mac's compiler gets through.

    var body: some View {
        keepingUpWithTheSong
    }

    private var deck: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
            content(now: context.date)
                .onChange(of: context.date) { (_: Date, now: Date) in
                    CratePerf.shared.countDeckFrame()
                    spin.tick(now, playing: state.isPlaying)
                }
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .environment(\.welcomeTour, tour)
        .onAppear {
            if initialShowLyrics { showLyrics = true }
            if initialShowQueue { showQueue = true }
            if initialSleeveFlipped { sleeveFlipped = true }
            if initialShowShelf { showShelf = true }
        }
    }

    /// The shelf and the Up next crate share the stage: one at a time.
    private var sharingTheStage: some View {
        deck
            .onChange(of: showShelf) { (_: Bool, on: Bool) in
                if on, showQueue { withAnimation(.easeInOut(duration: 0.3)) { showQueue = false } }
                if on { updates.slip.foldAway() }
            }
            .onChange(of: showQueue) { (_: Bool, on: Bool) in
                if on, showShelf { withAnimation(.easeInOut(duration: 0.3)) { showShelf = false } }
                if on { updates.slip.foldAway() }
            }
            // So does the slip on the Update pill.
            .onChange(of: updates.slip.isOpen) { (_: Bool, open: Bool) in
                if open { clearTheStage() }
            }
    }

    private func clearTheStage() {
        guard showQueue || showShelf else { return }
        withAnimation(.easeInOut(duration: 0.3)) {
            showQueue = false
            showShelf = false
        }
    }

    /// What's New takes the stage too; its "Show me" hands it on.
    private var makingWayForWhatsNew: some View {
        sharingTheStage
            .onChange(of: whatsNew?.isShown) { (_: Bool?, on: Bool?) in
                if on == true { clearTheStage() }
            }
            .onChange(of: gifts?.arrival != nil) { (_: Bool, here: Bool) in
                if here {
                    giftFromShelf = showShelf && gifts?.arrival?.parcel.isFromShelf == true
                    clearTheStage()
                    showLooks = false
                } else if giftFromShelf, gifts?.wasPlayed == false {
                    // Put away again: back to the shelf it was opened from.
                    withAnimation(.easeInOut(duration: 0.3)) { showShelf = true }
                }
            }
            .onChange(of: whatsNew?.request) { (_: WhatsNewModel.Request?, request: WhatsNewModel.Request?) in
                open(request?.action)
            }
    }

    private func open(_ action: WhatsNewAction?) {
        withAnimation(.easeInOut(duration: 0.3)) {
            switch action {
            case .upNext: showQueue = true
            case .shelf: showShelf = true
            case .albumWall, .welcomeTour, nil: break
            }
        }
        if action == .upNext { leaveEmptyCrate() }
    }

    /// Set aside, What's New comes back once nothing's open here.
    /// (What's open by now, not what it was told: SwiftUI can leave out the
    /// last of several changes in one pass, such as the slip closing Up next.)
    private var tellingWhatsOpen: some View {
        makingWayForWhatsNew
            .onChange(of: onDeck, initial: true) {
                whatsNew?.deckHas(onDeck)
                tour?.deckHas(onDeck, coverAway: isCoverAway)
            }
            .onChange(of: isCoverAway) { tour?.deckHas(onDeck, coverAway: isCoverAway) }
            .onChange(of: tour?.isOn) { (_: Bool?, on: Bool?) in
                if on == true { clearForTheTour() }
            }
    }

    /// The welcome tour wants the deck as it is with nothing open.
    private func clearForTheTour() {
        showLooks = false
        withAnimation(.easeInOut(duration: 0.3)) {
            showQueue = false
            showShelf = false
            showLyrics = false
            sleeveFlipped = false
        }
    }

    private var keepingUpWithTheSong: some View {
        tellingWhatsOpen
            .onChange(of: showLyrics) { (_: Bool, on: Bool) in
                commands.setLyricsEnabled(on)
            }
            .onReceive(NotificationCenter.default.publisher(for: .vinyl33DemoOpenCrate)) { _ in
                withAnimation(.easeInOut(duration: 0.3)) { showQueue = true }
            }
            .onChange(of: state.title) {
                placeDropIfReady()
                tour?.evaluate()
            }
            .onChange(of: state.artwork) { placeDropIfReady() }
    }

    /// What's open on the deck, for What's New to wait for.
    private var onDeck: WhatsNewModel.OnDeck {
        WhatsNewModel.OnDeck(upNext: showQueue, shelf: showShelf, looks: showLooks,
                             landing: drop != nil, slip: updates.slip.isShown)
    }

    /// The lyrics or the sleeve's back are where its front would be.
    private var isCoverAway: Bool { showLyrics || sleeveFlipped }

    /// What's New opened Up next and there's nothing in it: its label says
    /// so for a moment, then it closes and What's New comes back.
    private func leaveEmptyCrate() {
        Task { @MainActor in
            var empty = 0.0
            // Never read in all that time (YouTube Music isn't up): the same.
            for _ in 0..<32 where empty < 3 {
                try? await Task.sleep(for: .milliseconds(250))
                guard showQueue, state.queue.isEmpty, whatsNew?.isAside == true else { return }
                if state.queueLoaded { empty += 0.25 }
            }
            withAnimation(.easeInOut(duration: 0.3)) { showQueue = false }
        }
    }

    // MARK: Crate → turntable

    /// "Play now" in the crate: YouTube Music is already loading the song.
    /// Meanwhile the deck dims and the record comes up big in front of it;
    /// the vinyl is slowly drawn out of its sleeve, and it waits there until
    /// the song (title and cover) has loaded. Only then is it put on the
    /// turntable — sleeve to the sleeve spot, vinyl onto the platter — as
    /// the deck, already showing the new song, comes back up.
    private func startDrop(_ item: QueueItem, from origin: RecordDropOrigin?) {
        let origin = origin ?? RecordDropOrigin(vinylCenter: .zero, vinylDiameter: 0,
                                                sleeveCenter: .zero, sleeveSize: 0, sleeveSpin: 0)
        let drop = RecordDrop(item: item, origin: origin, previousTitle: state.title,
                              previousArtwork: state.artwork)
        self.drop = drop
        withAnimation(.easeInOut(duration: 0.35)) { showQueue = false }
        // The flight lands showing a front cover: turn the deck's to match.
        withAnimation(.spring(response: 0.6, dampingFraction: 0.82)) { sleeveFlipped = false }
        Task { @MainActor in
            // One frame at the crate's spot first, then up in front of you.
            try? await Task.sleep(for: .milliseconds(30))
            withAnimation(.spring(response: 0.6, dampingFraction: 0.85)) {
                self.drop?.stage = .presented
            }
            try? await Task.sleep(for: .milliseconds(550))
            guard self.drop?.id == drop.id else { return }
            // Slowly draw the vinyl out of the sleeve.
            withAnimation(.easeInOut(duration: 1.4)) { self.drop?.stage = .pulled }
            try? await Task.sleep(for: .milliseconds(1400))
            placeDropIfReady()
            // Never keep the deck covered for good: put it on anyway.
            try? await Task.sleep(for: .seconds(12))
            if self.drop?.id == drop.id, self.drop?.stage == .pulled { placeDrop() }
        }
    }

    /// The song has loaded (its title, then its cover): put the record on.
    private func placeDropIfReady(allowSameCover: Bool = false) {
        guard let drop, drop.stage == .pulled else { return }
        let title = state.title.lowercased()
        let wanted = drop.item.title.lowercased()
        let arrived = !title.isEmpty
            && (title == wanted || title.contains(wanted) || wanted.contains(title)
                || title != drop.previousTitle.lowercased())
        guard arrived, state.artwork != nil else { return }
        if state.artwork === drop.previousArtwork, !allowSameCover {
            // Still the old cover: the new one is loading (or it is the
            // same album). Give it a moment, then go ahead anyway.
            let id = drop.id
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.5))
                if self.drop?.id == id { placeDropIfReady(allowSameCover: true) }
            }
            return
        }
        placeDrop()
    }

    /// Sleeve and vinyl fly to their spots on the deck while the dimming
    /// lifts. Then the deck's own record (drawn exactly like this one) is
    /// switched on underneath and this one fades off the top, unnoticed.
    private func placeDrop() {
        guard let id = drop?.id else { return }
        withAnimation(.spring(response: 0.9, dampingFraction: 0.86)) {
            drop?.stage = .placed
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(950))
            guard self.drop?.id == id else { return }
            self.drop?.revealed = true
            try? await Task.sleep(for: .milliseconds(150))
            if self.drop?.id == id { clearDrop() }
        }
    }

    private func clearDrop() {
        withAnimation(.easeOut(duration: 0.35)) { drop = nil }
    }

    /// The record from the crate, over the deck, from "Play now" until the
    /// deck has the song.
    private func dropLayer(_ drop: RecordDrop, stage size: CGSize,
                           sleeveSize: CGFloat, sleeveCenter: CGPoint,
                           discDiameter: CGFloat, discCenter: CGPoint) -> some View {
        let origin = drop.origin
        // Presented: the sleeve big, left of centre, so the drawn-out vinyl
        // and the sleeve together sit in the middle.
        let big = min(size.height * 0.62, size.width * 0.36)
        let bigCenter = CGPoint(x: size.width / 2 - big * 0.5, y: size.height * 0.45)
        let sleeve: (center: CGPoint, size: CGFloat, spin: Double) = switch drop.stage {
        case .inCrate: (origin.sleeveCenter, origin.sleeveSize, origin.sleeveSpin)
        case .presented, .pulled: (bigCenter, big, 0)
        case .placed: (sleeveCenter, sleeveSize, -3.5)
        }
        let vinyl: (center: CGPoint, diameter: CGFloat) = switch drop.stage {
        case .inCrate: (origin.vinylCenter, origin.vinylDiameter)
        case .presented: (CGPoint(x: bigCenter.x + big * RecordFace.vinylSlide, y: bigCenter.y),
                          big * 0.96)
        // All the way out, just clear of the sleeve's edge.
        case .pulled: (CGPoint(x: bigCenter.x + big * 1.04, y: bigCenter.y - big * 0.02),
                       big * 0.96)
        case .placed: (discCenter, discDiameter)
        }
        let dimmed = drop.stage != .placed
        // On its way out (and still in the sleeve) the vinyl is behind the
        // sleeve; once clear of it, on top — as on the deck.
        let vinylOnTop = drop.stage == .placed
        return ZStack {
            Color.black.opacity(dimmed ? 0.92 : 0)
                .allowsHitTesting(dimmed)

            VStack(spacing: 6) {
                Text(drop.item.title)
                    .font(.system(size: 22, weight: .bold, design: .serif))
                    .foregroundStyle(.white)
                Text(drop.item.artist)
                    .font(.system(size: 14, design: .serif))
                    .foregroundStyle(.white.opacity(0.6))
                Text(drop.stage == .pulled ? "CUEING IT UP…" : "OUT OF THE SLEEVE…")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .kerning(2)
                    .foregroundStyle(.white.opacity(0.35))
                    .padding(.top, 6)
            }
            .lineLimit(1)
            .frame(maxWidth: big * 2)
            .opacity(drop.stage == .presented || drop.stage == .pulled ? 1 : 0)
            .position(x: size.width / 2, y: bigCenter.y + big / 2 + 52)

            VinylDisc(item: drop.item, diameter: vinyl.diameter, angle: spin.angle)
                // Still while it's handled; on the platter it catches up
                // with the motor (and so with the deck's own record).
                .rotationEffect(.degrees(drop.stage == .placed ? 0 : -spin.angle))
                .shadow(color: .black.opacity(0.5), radius: 20, x: 4, y: 12)
                .position(vinyl.center)
                .zIndex(vinylOnTop ? 2 : 0)

            SleeveFront(item: drop.item, size: sleeve.size, deckStyle: drop.stage == .placed)
                .rotationEffect(.degrees(sleeve.spin))
                .shadow(color: .black.opacity(0.55), radius: 26, x: -6, y: 14)
                // The lyrics panel has the sleeve's spot: it fades there.
                .opacity(drop.stage == .placed && showLyrics ? 0 : 1)
                .position(sleeve.center)
                .zIndex(1)
        }
    }

    /// A new turntable fades in over the old one this long (the record spins on).
    static let turntableFade: TimeInterval = 0.6

    private func content(now: Date) -> some View {
        GeometryReader { geo in
            let drop = self.drop ?? initialDrop
            // While a record from the crate is on its way, the old one is
            // taken off the deck (its sleeve too) so the two never overlap.
            let deckCleared = drop.map { !$0.revealed } ?? false
            // The bottom bar lives in a safeAreaInset below this stage, so
            // geo already excludes it — stage content can never cover it.
            let stageHeight = geo.size.height
            let sleeveSize = min(stageHeight * 0.80, geo.size.width * 0.44)
            let sleeveCenter = CGPoint(x: geo.size.width * 0.29, y: stageHeight * 0.54)
            let discDiameter = sleeveSize * 1.02
            // Record overlaps the sleeve's right edge by ~16% of its width.
            let discCenter = CGPoint(x: sleeveCenter.x + sleeveSize / 2 + discDiameter * 0.34,
                                     y: sleeveCenter.y)
            let originalPivot = CGPoint(
                x: min(discCenter.x + discDiameter * 0.60, geo.size.width - 40),
                y: max(sleeveCenter.y - discDiameter * 0.66, 40)
            )
            let kind = deckKind
            let table = TurntableLayout(stage: geo.size, discCenter: discCenter, discDiameter: discDiameter,
                                        originalPivot: originalPivot)
            let pivot = table.pivot(kind)

            ZStack {
                BackgroundView(artwork: state.artwork)

                // The turntable's plinth, behind the sleeve; a new one fades in over the old.
                ZStack {
                    if kind != .original {
                        TurntableBase(turntable: kind, layout: table)
                            .equatable()
                            .id(kind)
                            .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: Self.turntableFade), value: kind)

                if showLyrics {
                    LyricsPanel(state: state, size: sleeveSize, now: now)
                        .shelfAnchor("sleeve")
                        .position(sleeveCenter)
                        .transition(.opacity)
                } else {
                    FlippingSleeve(flipped: $sleeveFlipped) {
                        AlbumSleeve(artwork: state.artwork, size: sleeveSize, written: state.written,
                                    like: state.hasTrack ? state.likeStatus : .unavailable,
                                    onToggleLike: {
                                        LikeActions.toggle(.like, state: state, commands: commands)
                                    })
                    } back: {
                        DeckSleeveBack(state: state, model: initialAlbumBack ?? albumBack,
                                       commands: commands, size: sleeveSize,
                                       shown: sleeveFlipped)
                    }
                        .contextMenu { LikeMenuItems(state: state, commands: commands) }
                        .modifier(LiftedOff(lifted: deckCleared))
                        .shelfAnchor("sleeve") // where "put on shelf" lifts off
                        .position(sleeveCenter)
                        .transition(.opacity)
                }

                ZStack {
                    if kind != .original {
                        TurntablePlatter(turntable: kind, discDiameter: discDiameter,
                                         platterDiameter: table.platterDiameter(kind), angle: spin.angle)
                            .id(kind)
                            .transition(.opacity)
                    }
                }
                .position(discCenter)
                .animation(.easeInOut(duration: Self.turntableFade), value: kind)

                RecordView(state: state, angle: spin.angle, diameter: discDiameter)
                    .contextMenu { LikeMenuItems(state: state, commands: commands) }
                    .modifier(LiftedOff(lifted: deckCleared))
                    .position(discCenter)

                // Each turntable its own arm: the new one fades in as the old fades out.
                ZStack {
                    TonearmView(state: state, now: now,
                                discCenter: discCenter, discRadius: discDiameter / 2,
                                pivot: pivot, style: kind, dragFraction: $dragFraction,
                                onTap: { commands.playPause() },
                                onDrop: { fraction in
                                    if let fraction {
                                        // Needle dropped on the record: cue there,
                                        // and start the music if it was stopped.
                                        commands.seek(to: fraction * state.duration)
                                        if !state.isPlaying { commands.playPause() }
                                    } else if state.isPlaying {
                                        // Needle lifted off the edge: stop.
                                        commands.playPause()
                                    }
                                })
                        // Off while a record is being put on; back with it.
                        .opacity(deckCleared ? 0 : 1)
                        .animation(.easeOut(duration: 0.35), value: deckCleared)
                        .id(kind)
                        .transition(.opacity)
                }
                .animation(.easeInOut(duration: Self.turntableFade), value: kind)

                // The turntable the record is on, and the vinyl looks: beside
                // today's tonearm pivot, clear of its swing, and in that same
                // spot on every turntable, so they never move when the deck
                // changes (each deck's arm and controls sit lower and further
                // right). The tour lights the two together.
                HStack(spacing: 8) {
                    TurntableButton(turntable: turntableBinding)
                    VinylLooksButton(open: $showLooks)
                }
                .tourStop(.looks, .capsule)
                .position(x: originalPivot.x - 82, y: originalPivot.y + 6)
                .opacity(deckCleared ? 0 : 1)

                if let drop {
                    dropLayer(drop, stage: geo.size, sleeveSize: sleeveSize,
                              sleeveCenter: sleeveCenter, discDiameter: discDiameter,
                              discCenter: discCenter)
                        .transition(.opacity)
                }

                // The "Up next" crate, over the turntable (the transport
                // below and the top bar stay usable).
                if showQueue {
                    QueueCrateView(state: state, commands: commands,
                                   initialPull: initialQueuePull,
                                   onClose: {
                                       withAnimation(.easeInOut(duration: 0.3)) { showQueue = false }
                                   },
                                   onPlay: { item, origin in startDrop(item, from: origin) })
                        .equatable()
                        .transition(.opacity)
                }

                // The listener's shelf, over the turntable too.
                if showShelf {
                    ShelfView(commands: commands, initialPull: initialShelfPull,
                              onClose: {
                                  withAnimation(.easeInOut(duration: 0.3)) { showShelf = false }
                              })
                        .transition(.opacity)
                }

                // Window-level controls, clear of the traffic lights and the
                // tonearm pivot (top-right).
                VStack {
                    TopBar(onBrowse: onBrowse, onChangeMode: onChangeMode, updates: updates,
                           stageHeight: stageHeight)
                    Spacer()
                }
            }
            .coordinateSpace(name: "stage")
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BottomBar(state: state, history: history, commands: commands,
                      now: now, dragFraction: dragFraction,
                      showLyrics: $showLyrics, showQueue: $showQueue, showShelf: $showShelf,
                      albumBack: initialAlbumBack ?? albumBack,
                      onBrowse: onBrowse)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 88)
                .background(Color.black.opacity(0.35))
        }
        // A record on its way to the shelf flies over the stage and the
        // bottom bar alike.
        .overlayPreferenceValue(ShelfAnchorKey.self) { anchors in
            ShelfFlightLayer(anchors: anchors)
        }
    }
}

// MARK: - Spin model (accumulates rotation only while playing)

@MainActor
@Observable
final class SpinModel {
    private(set) var angle: Double = 0
    private var rpm: Double = 0
    private var last: Date?

    func tick(_ now: Date, playing: Bool) {
        defer { last = now }
        guard let last else { return }
        let dt = now.timeIntervalSince(last)
        guard dt > 0, dt < 1 else { return }
        // Ease the platter up to / down from 33⅓ rpm like a real motor.
        let target: Double = playing ? 100.0 / 3.0 : 0
        rpm += (target - rpm) * min(dt * 2.5, 1)
        if rpm > 0.05 {
            angle = (angle + dt * rpm / 60 * 360)
                .truncatingRemainder(dividingBy: 360)
        }
    }
}

// MARK: - Background

struct BackgroundView: View {
    let artwork: NSImage?

    var body: some View {
        ZStack {
            Color(red: 0.08, green: 0.06, blue: 0.06)
            if let artwork {
                // scaledToFill overflows its frame massively on a square
                // image — clip it, or the blurred layer spills over siblings.
                GeometryReader { geo in
                    Image(nsImage: artwork)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .blur(radius: 80)
                        .saturation(1.1)
                        .opacity(0.6)
                }
            }
            LinearGradient(colors: [.black.opacity(0.25), .black.opacity(0.66)],
                           startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.8), value: artwork)
    }
}

// MARK: - Album sleeve

private struct AlbumSleeve: View {
    let artwork: NSImage?
    let size: CGFloat
    /// The record was pressed by a friend: its own sleeve.
    var written: GiftFace?
    /// Liked: a heart in silver paint pen low on the cover's right; with
    /// the pointer on the sleeve, a sketch of it to click.
    var like: PlayerState.LikeStatus = .unavailable
    var onToggleLike: () -> Void = {}

    @State private var hovered = false

    var body: some View {
        let _ = CratePerf.shared.countSleeve()
        Group {
            if let written {
                GiftSleeve(face: written, size: size).equatable()
            } else if let artwork {
                Image(nsImage: artwork)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [Color(white: 0.16), Color(white: 0.08)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.16))
                        .foregroundStyle(.white.opacity(0.18))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: written == nil ? 6 : size * GiftSleeve.corner))
        .overlay {
            // (Plain card has no shiny edge.)
            if written == nil { RoundedRectangle(cornerRadius: 6).stroke(.white.opacity(0.10), lineWidth: 1) }
        }
        .overlay {
            SleeveLikeHeart(status: like, sleeveSize: size, sleeveHovered: hovered,
                            onToggle: onToggleLike)
        }
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.18)) { hovered = inside }
        }
        .tourStop(.cover, .rounded(6))
        .rotationEffect(.degrees(-3.5))
        .shadow(color: .black.opacity(0.55), radius: 26, x: -6, y: 14)
    }
}

// MARK: - Lyrics panel (shown in the sleeve's spot)

private struct LyricsPanel: View {
    let state: PlayerState
    let size: CGFloat
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("LYRICS")
                    .font(.system(size: 11, weight: .heavy, design: .monospaced))
                    .kerning(2.5)
                    .foregroundStyle(.white.opacity(0.55))
                Spacer()
                if !state.lyricsSource.isEmpty {
                    Text(state.lyricsSource)
                        .font(.system(size: 9))
                        .foregroundStyle(.white.opacity(0.3))
                }
            }
            .frame(height: 16)

            switch state.lyricsStatus {
            case .loaded:
                // Timed lines that come after the plain words take their place with a slow fade.
                ZStack {
                    if state.lyricsLines.isEmpty {
                        ScrollView(showsIndicators: false) {
                            Text(state.lyricsText)
                                .font(.system(size: size * 0.032, weight: .medium, design: .serif))
                                .foregroundStyle(.white.opacity(0.85))
                                .lineSpacing(size * 0.016)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.bottom, 20)
                        }
                        .transition(.inTurn(1))
                    } else {
                        karaoke
                            .id(state.lyricsTrackID)
                            .transition(.inTurn(1))
                    }
                }
                .animation(LyricsFollow.swap, value: state.lyricsLines.isEmpty)
            case .loading:
                VStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("reading the liner notes…")
                        .font(.system(size: 12, design: .serif))
                        .foregroundStyle(.white.opacity(0.4))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .unavailable:
                Text("No lyrics for this record.")
                    .font(.system(size: 13, design: .serif))
                    .foregroundStyle(.white.opacity(0.4))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .idle:
                Text(state.hasTrack ? "Waiting for the music…"
                                    : "Drop a record first.")
                    .font(.system(size: 13, design: .serif))
                    .foregroundStyle(.white.opacity(0.4))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(18)
        .frame(width: size, height: size)
        .background(
            RoundedRectangle(cornerRadius: 6).fill(.black.opacity(0.55))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6).stroke(.white.opacity(0.10), lineWidth: 1)
        )
        .rotationEffect(.degrees(-3.5))
        .shadow(color: .black.opacity(0.55), radius: 26, x: -6, y: 14)
    }

    /// Timed lines: highlighted current line, auto-scrolled to center.
    private var karaoke: some View {
        let position = state.currentPosition(at: now) + 0.25 // slight lead
        let currentIndex = state.lyricsLines.lastIndex { $0.time <= position } ?? -1

        return LyricsScroll(current: currentIndex, now: now) {
            VStack(alignment: .leading, spacing: size * 0.022) {
                ForEach(Array(state.lyricsLines.enumerated()), id: \.offset) { index, line in
                    Text(line.text.isEmpty ? "♪" : line.text)
                        .font(.system(size: size * (index == currentIndex ? 0.037 : 0.030),
                                      weight: index == currentIndex ? .bold : .medium,
                                      design: .serif))
                        .foregroundStyle(index == currentIndex
                            ? .white : .white.opacity(0.35))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .id(index)
                }
            }
            .padding(.vertical, size * 0.35) // room to center first/last lines
        }
    }
}

// MARK: - Record

private struct RecordView: View {
    let state: PlayerState
    let angle: Double
    let diameter: CGFloat

    var body: some View {
        let _ = CratePerf.shared.countRecord()
        PressingReader(source: .image(state.artwork), title: state.title) { pressing in
            RecordDiscFace(title: state.hasTrack ? state.title : "VINYL 33⅓",
                           artist: state.hasTrack ? state.artist : "drop a record",
                           diameter: diameter, angle: angle,
                           pressing: state.written == nil ? pressing : nil, written: state.written)
        }
        .shadow(color: .black.opacity(0.5), radius: 20, x: 4, y: 12)
    }
}

// MARK: - Tonearm

private struct TonearmView: View {
    let state: PlayerState
    let now: Date
    let discCenter: CGPoint
    let discRadius: CGFloat
    let pivot: CGPoint
    var style: Turntable = .original
    @Binding var dragFraction: Double?
    let onTap: () -> Void
    /// Called when a drag ends: a groove fraction, or nil = lifted off the record.
    let onDrop: (Double?) -> Void

    @State private var draggedOffRecord = false

    // Needle radius on the record: outer groove → label edge.
    private static let outerR: CGFloat = 0.92
    private static let innerR: CGFloat = 0.44

    private var fraction: Double {
        if let dragFraction { return dragFraction }
        guard state.duration > 0 else { return 0 }
        return min(max(state.currentPosition(at: now) / state.duration, 0), 1)
    }

    /// Arm rests off the record (right) when stopped; rides the groove when
    /// playing or being dragged.
    private var onRecord: Bool {
        state.hasTrack && (state.isPlaying || dragFraction != nil)
    }

    private var needleRadius: CGFloat {
        onRecord
            ? discRadius * (Self.outerR - (Self.outerR - Self.innerR) * fraction)
            : discRadius * 1.08 // resting just off the record's edge
    }

    var body: some View {
        // Fixed-length arm that only rotates around its pivot (like a real
        // deck). The needle sweeps an arc of radius L around the pivot; the
        // angle that puts it at `needleRadius` from the disc center comes
        // from the law of cosines in the pivot–center–needle triangle.
        let toCenter = CGPoint(x: discCenter.x - pivot.x, y: discCenter.y - pivot.y)
        let pivotDistance = max(hypot(toCenter.x, toCenter.y), 1)
        let armLength = max(pivotDistance - discRadius * 0.22, 60)
        let r = min(max(needleRadius, pivotDistance - armLength + 0.5),
                    pivotDistance + armLength - 0.5)
        let cosAlpha = (pivotDistance * pivotDistance + armLength * armLength - r * r)
            / (2 * pivotDistance * armLength)
        let alpha = acos(min(max(cosAlpha, -1), 1)) * 180 / .pi
        let centerAngle = atan2(-toCenter.x, toCenter.y) * 180 / .pi
        let angle = centerAngle - alpha

        return arm(length: armLength)
            .rotationEffect(.degrees(angle), anchor: .top)
            .position(x: pivot.x, y: pivot.y + armLength / 2)
            .animation(.spring(response: 0.9, dampingFraction: 0.82), value: onRecord)
            .onTapGesture { onTap() } // tap the arm = play/pause
            .gesture(armDrag)
    }

    @ViewBuilder
    private func arm(length: CGFloat) -> some View {
        if style != .original {
            TurntableArm(style: style, length: length).equatable()
                .contentShape(Rectangle().inset(by: -14))
        } else {
            originalArm(length: length)
        }
    }

    private func originalArm(length: CGFloat) -> some View {
        VStack(spacing: 0) {
            // Pivot housing
            RoundedRectangle(cornerRadius: 4)
                .fill(LinearGradient(colors: [Color(white: 0.22), Color(white: 0.05)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 26, height: 34)
            // Shaft
            RoundedRectangle(cornerRadius: 2.5)
                .fill(LinearGradient(colors: [Color(white: 0.88), Color(white: 0.45)],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: 5, height: max(length - 78, 20))
            // Cartridge with stylus ring
            ZStack {
                RoundedRectangle(cornerRadius: 3)
                    .fill(LinearGradient(colors: [Color(white: 0.20), Color(white: 0.04)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: 18, height: 34)
                Circle()
                    .stroke(.white.opacity(0.9), lineWidth: 2.5)
                    .frame(width: 11, height: 11)
                    .offset(y: 6)
            }
        }
        .frame(width: 30)
        .shadow(color: .black.opacity(0.55), radius: 8, x: 5, y: 8)
        .contentShape(Rectangle().inset(by: -14))
    }

    private var armDrag: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named("stage"))
            .onChanged { value in
                guard state.hasTrack, state.duration > 0 else { return }
                let r = hypot(value.location.x - discCenter.x,
                              value.location.y - discCenter.y) / discRadius
                draggedOffRecord = r > Self.outerR + 0.04
                let clamped = min(max(r, Self.innerR), Self.outerR)
                dragFraction = Double((Self.outerR - clamped) / (Self.outerR - Self.innerR))
            }
            .onEnded { _ in
                guard let fraction = dragFraction else { return }
                dragFraction = nil
                onDrop(draggedOffRecord ? nil : fraction)
                draggedOffRecord = false
            }
    }
}

// MARK: - Top bar (back to YouTube Music · player size)

private struct TopBar: View {
    let onBrowse: () -> Void
    let onChangeMode: ((DisplayMode) -> Void)?
    let updates: UpdateChecker
    let stageHeight: CGFloat

    var body: some View {
        ZStack {
            HStack {
                Button(action: onBrowse) {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10, weight: .bold))
                        Text("YouTube Music")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(Capsule().fill(.black.opacity(0.35)))
                }
                .buttonStyle(.plain)
                .help("Back to YouTube Music to browse and search — the music keeps playing")
                UpdatePill(checker: updates, stageHeight: stageHeight)
                PageWarningPill()
                Spacer()
            }
            .padding(.leading, 84) // clear of the traffic lights

            if let onChangeMode {
                // This view only lives in the full window: Deck is current.
                ModeSwitcher(current: .full, labeled: true, onSelect: onChangeMode)
                    .tourStop(.sizes, .capsule)
            }
        }
        .padding(.top, 10)
        .padding(.trailing, 20)
    }
}

/// A newer release: click for the slip that says what's new and installs it,
/// × to hide it until the next one. While it installs it says how far it has
/// got, the download filling it from the left.
private struct UpdatePill: View {
    let checker: UpdateChecker
    let stageHeight: CGFloat
    @State private var hovering = false

    var body: some View {
        if let release = checker.pill {
            let step = checker.installStep
            HStack(spacing: 0) {
                Button { checker.update() } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 11, weight: .bold))
                        Text(step.map(UpdateChecker.label) ?? "Update \(release.version)")
                            .font(.system(size: 11, weight: .semibold))
                            .monospacedDigit()
                    }
                    .padding(.leading, 11)
                    .padding(.trailing, step == nil ? 6 : 12)
                    .frame(height: 28)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain) // a click while it installs does nothing (offer() won't)
                .help(step != nil
                      ? "Installing Vinyl 33⅓ \(release.version) — it relaunches when it's done"
                      : "Vinyl 33⅓ \(release.version) is out — see what's new in it")
                if step == nil {
                    Button { withAnimation(.easeOut(duration: 0.2)) { checker.dismissPill() } } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 8, weight: .bold))
                            .opacity(hovering ? 0.9 : 0.5)
                            .frame(width: 20, height: 28)
                            .padding(.trailing, 4)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Hide until the next version")
                }
            }
            .foregroundStyle(Color(red: 0.16, green: 0.09, blue: 0.07))
            .background {
                Capsule().fill(Color(red: 0.98, green: 0.72, blue: 0.55))
                    .overlay(alignment: .leading) {
                        GeometryReader { box in
                            Rectangle()
                                .fill(Color(red: 0.93, green: 0.55, blue: 0.38))
                                .frame(width: box.size.width * Self.filled(step))
                                .animation(.linear(duration: 0.25), value: Self.filled(step))
                        }
                    }
                    .clipShape(Capsule())
            }
            .onHover { hovering = $0 }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { checker.slip.pillFrame = $0 }
            .padding(.leading, 6)
            .overlay(alignment: .topLeading) {
                if checker.slip.isShown {
                    UpdateSlipView(updates: checker, release: release,
                                   room: stageHeight - Self.slipTop - 24)
                        .id(checker.slip.times)
                        .fixedSize()
                        .offset(y: Self.slipTop - 10) // the bar's own top padding
                        .transition(.identity)
                }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.9)))
        }
    }

    /// Where the slip hangs, from the top of the window.
    private static let slipTop: CGFloat = 46

    /// How much of the pill the download fills: all of it once it's in.
    private static func filled(_ step: UpdateInstaller.Step?) -> Double {
        switch step {
        case .downloading(let share?): share
        case .checking: 1
        default: 0
        }
    }
}

/// YouTube Music's page changed (PageCheck): a quiet note, click to report
/// it on GitHub, × to hide it until the next launch.
private struct PageWarningPill: View {
    private let warning = PageWarning.shared
    @State private var hovering = false

    var body: some View {
        if let missing = warning.pill {
            HStack(spacing: 0) {
                Button { warning.report() } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color(red: 0.98, green: 0.72, blue: 0.55))
                        Text("YouTube Music changed")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .padding(.leading, 11)
                    .padding(.trailing, 6)
                    .frame(height: 28)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Couldn't find YouTube Music's \(missing.map(\.label).joined(separator: ", ")), "
                      + "so some features may not work — click to report it")
                Button { withAnimation(.easeOut(duration: 0.2)) { warning.dismiss() } } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .opacity(hovering ? 0.9 : 0.5)
                        .frame(width: 20, height: 28)
                        .padding(.trailing, 4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Hide until the next launch")
            }
            .foregroundStyle(.white.opacity(0.85))
            .background(Capsule().fill(.black.opacity(0.35)))
            .onHover { hovering = $0 }
            .padding(.leading, 6)
            .transition(.opacity.combined(with: .scale(scale: 0.9)))
        }
    }
}

// MARK: - Bottom bar (transport · progress · crate, one analog row)

private struct BottomBar: View {
    let state: PlayerState
    let history: HistoryStore
    let commands: PlayerController
    let now: Date
    let dragFraction: Double?
    @Binding var showLyrics: Bool
    @Binding var showQueue: Bool
    @Binding var showShelf: Bool
    let albumBack: AlbumBackModel
    /// Flips to the YouTube Music face (used by search to show results).
    let onBrowse: () -> Void
    @State private var searchText = ""
    @State private var searchOpen = false
    /// How much room the bar has (changes only when the window crosses a step).
    @State private var room = BarRoom.roomy

    var body: some View {
        // The played row has first claim on the room: everything else is
        // measured at its least, and the row gets exactly what's left.
        BarStack(spacing: 16) {
            // Transport
            HStack(spacing: 12) {
                smallButton("backward.fill", size: 11) { commands.previous() }
                Button {
                    commands.playPause()
                } label: {
                    ZStack {
                        Circle().fill(.white.opacity(0.88)).frame(width: 36, height: 36)
                        Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.black)
                            .offset(x: state.isPlaying ? 0 : 1)
                    }
                }
                .buttonStyle(.plain)
                smallButton("forward.fill", size: 11) { commands.next() }
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) { showLyrics.toggle() }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "text.quote")
                            .font(.system(size: 10, weight: .bold))
                        if room.pillWords {
                            Text("Lyrics")
                                .font(.system(size: 11, weight: .semibold))
                        }
                    }
                    .foregroundStyle(showLyrics ? .black : .white.opacity(0.8))
                    .padding(.horizontal, room.pillWords ? 11 : 9)
                    .frame(height: 28)
                    .background(Capsule().fill(showLyrics ? .white.opacity(0.85)
                                                         : .white.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .fixedSize()
                .accessibilityLabel("Lyrics")
                .tourStop(.lyrics, .capsule)
                .help(showLyrics ? "Hide lyrics (show the album sleeve)"
                                 : "Show lyrics in place of the album sleeve")
                pillToggle("Up next", symbol: "square.stack.3d.down.forward.fill",
                           on: showQueue,
                           help: showQueue ? "Close the crate of upcoming records"
                                           : "Flip through what's playing next (autoplay included)") {
                    withAnimation(.easeInOut(duration: 0.3)) { showQueue.toggle() }
                }
                .tourStop(.upNext, .capsule)
                ShelfControls(state: state, showShelf: $showShelf)
            }

            if state.hasTrack {
                SongNameStrip(text: "\(state.title) — \(state.artist)", width: room.name)
                KeepButton(state: state, commands: commands, albumBack: albumBack)
            }

            // Progress
            if state.duration > 0 {
                let fraction = dragFraction
                    ?? min(state.currentPosition(at: now) / state.duration, 1)
                Text(Self.time(fraction * state.duration))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.45))
                    .fixedSize()
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.14))
                        Capsule().fill(.white.opacity(0.7))
                            .frame(width: max(geo.size.width * fraction, 2))
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(minWidth: room.progress.lowerBound, maxWidth: room.progress.upperBound, maxHeight: 3)
                Text(Self.time(state.duration))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.45))
                    .fixedSize()
            }

            Rectangle()
                .fill(.white.opacity(0.10))
                .frame(width: 1, height: 40)

            // Search: leaves the deck and shows YTM's results to pick from.
            // A magnifier that unfolds into the field; the played row makes room.
            SearchMagnifier(text: $searchText, open: $searchOpen, onSubmit: search)

            Rectangle()
                .fill(.white.opacity(0.10))
                .frame(width: 1, height: 40)

            // Crate
            if history.entries.isEmpty {
                Text("records you play will stack up here")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.3))
                    .lineLimit(2)
            } else {
                PlayedRow(history: history, currentID: state.trackID, commands: commands, searchOpen: searchOpen)
                    .equatable()
                    .layoutPriority(1)
            }
        }
        .padding(.horizontal, 34)
        .padding(.top, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: BarRoom.self, of: { BarRoom(width: $0.size.width) }) { room = $0 }
    }

    private func search() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        commands.showSearch(query)
        searchText = ""
        onBrowse()
    }

    private func pillToggle(_ title: String, symbol: String, on: Bool, help: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .bold))
                if room.pillWords {
                    Text(title)
                        .font(.system(size: 11, weight: .semibold))
                }
            }
            .foregroundStyle(on ? .black : .white.opacity(0.8))
            .padding(.horizontal, room.pillWords ? 11 : 9)
            .frame(height: 28)
            .background(Capsule().fill(on ? .white.opacity(0.85) : .white.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel(title)
        .help(help)
    }

    private func smallButton(_ symbol: String, size: CGFloat,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(.white.opacity(0.75))
                .frame(width: 28, height: 28)
                .background(Circle().fill(.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
    }

    private static func time(_ interval: TimeInterval) -> String {
        let total = Int(interval.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// A record on its way from the queue crate onto the turntable.
struct RecordDrop: Equatable {
    enum Stage {
        /// Where it was held up in the crate.
        case inCrate
        /// Up big in front of the dimmed deck, vinyl half out.
        case presented
        /// The vinyl drawn all the way out: waiting for the song.
        case pulled
        /// On the turntable.
        case placed
    }

    let id = UUID()
    let item: QueueItem
    let origin: RecordDropOrigin
    /// The song on the deck when it was dropped (any change means the new
    /// one has arrived, even if YouTube Music titles it differently).
    let previousTitle: String
    /// The deck's cover when it was dropped: the hand-over waits for the
    /// new one, so the sleeve doesn't flick back to the old cover.
    var previousArtwork: NSImage? = nil
    let startedAt = Date()
    var stage: Stage = .inCrate
    /// The deck shows the new song: its own record is back, under this one.
    var revealed = false
}

/// The deck's own record and sleeve while a crate record replaces them:
/// lifted off (faded, a touch smaller) as the new one flies in, and back at
/// once — under the identical landed record — when the song arrives.
private struct LiftedOff: ViewModifier {
    let lifted: Bool

    func body(content: Content) -> some View {
        content
            .scaleEffect(lifted ? 0.94 : 1)
            .opacity(lifted ? 0 : 1)
            .animation(lifted ? .easeOut(duration: 0.3) : nil, value: lifted)
    }
}

/// The bar's row of controls: like an HStack (centred on one line, the same
/// gap between each), but whatever has a `layoutPriority` (the played row)
/// has first claim on the width (all of it but the others' least widths); the
/// rest share what's left as an HStack would. (An HStack with
/// `layoutPriority` gave the played row ~20 pt that weren't there when the
/// song name and the progress line could still shrink, and the bar ran past
/// its end.)
private struct BarStack: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let parts = parts(proposal.width, subviews)
        let height = zip(subviews, parts).map { $0.sizeThatFits(ProposedViewSize(width: $1.offer, height: proposal.height)).height }.max() ?? 0
        return CGSize(width: parts.reduce(0) { $0 + $1.width } + spacing * CGFloat(max(subviews.count - 1, 0)), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        // Shared out from the width offered, as when measured (the bounds are
        // only what the parts took, so sharing them again leaves no spare).
        for (subview, part) in zip(subviews, parts(proposal.width ?? bounds.width, subviews)) {
            subview.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading,
                          proposal: ProposedViewSize(width: part.offer, height: bounds.height))
            x += part.width + spacing
        }
    }

    /// What each one is offered, and the width it takes for it (`total` nil:
    /// each its own ideal width).
    private func parts(_ total: CGFloat?, _ subviews: Subviews) -> [(offer: CGFloat?, width: CGFloat)] {
        guard let total else { return subviews.map { (nil, $0.sizeThatFits(.unspecified).width) } }
        let least = subviews.map { $0.sizeThatFits(ProposedViewSize(width: 0, height: nil)).width }
        let most = subviews.map { $0.sizeThatFits(ProposedViewSize(width: .infinity, height: nil)).width }
        var parts: [(offer: CGFloat?, width: CGFloat)] = least.map { (0, $0) }
        var room = total - spacing * CGFloat(max(subviews.count - 1, 0))
        // First claim: the prioritised ones get all but the others' least.
        let spare = room - least.reduce(0, +)
        for index in subviews.indices where subviews[index].priority > 0 {
            let offer = least[index] + max(spare, 0)
            parts[index] = (offer, subviews[index].sizeThatFits(ProposedViewSize(width: offer, height: nil)).width)
            room -= parts[index].width
        }
        // The rest as an HStack shares out: the least able to grow first, each
        // offered an even share of the room still left (never less than its
        // least, nor so much the ones after it can't have theirs).
        var rest = subviews.indices.filter { subviews[$0].priority <= 0 && most[$0] > least[$0] }
            .sorted { most[$0] - least[$0] < most[$1] - least[$1] }
        room -= subviews.indices.filter { subviews[$0].priority <= 0 && most[$0] <= least[$0] }.reduce(0) { $0 + least[$1] }
        while let index = rest.first {
            rest.removeFirst()
            let after = rest.reduce(0) { $0 + least[$1] }
            let offer = min((room / CGFloat(rest.count + 1)).rounded(.down), room - after)
            if offer >= most[index] {
                parts[index] = (nil, most[index]) // all it wants: its ideal
            } else if offer > least[index] {
                parts[index] = (offer, subviews[index].sizeThatFits(ProposedViewSize(width: offer, height: nil)).width)
            }
            room -= parts[index].width
        }
        return parts
    }
}
