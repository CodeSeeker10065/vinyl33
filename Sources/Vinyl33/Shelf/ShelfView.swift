import AppKit
import SwiftUI

/// The listener's own shelf: the songs they put on it from the deck or the
/// crate, spines out in a dark walnut cabinet over the deck — filed A–Z by
/// artist behind little letter dividers, or newest first. Hover a spine and
/// it slides up a touch while its cover pops out beside it; click it and the
/// record rises out of its slot, turning to show its cover (the vinyl
/// peeking out), with Play, Take off shelf and Put back.
struct ShelfView: View {
    /// The stage's coordinate space: where a spine's slot is, for the
    /// record coming out of it and going back in.
    nonisolated static let stage = "shelfStage"

    let commands: PlayerController
    let onClose: () -> Void

    @State private var model: ShelfModel
    private var store: ShelfStore { ShelfStore.shared }

    init(commands: PlayerController, initialPull: String? = nil, onClose: @escaping () -> Void) {
        self.commands = commands
        self.onClose = onClose
        _model = State(initialValue: ShelfModel(commands: commands, initialPull: initialPull,
                                                onClose: onClose))
    }

    var body: some View {
        GeometryReader { geo in
            let cabinet = ShelfCabinet(size: geo.size)
            ZStack {
                // Scrim: the deck stays faintly visible behind the shelf.
                Color.black.opacity(0.9)
                    .allowsHitTesting(false)

                CabinetView(cabinet: cabinet)

                if !store.records.isEmpty {
                    spines(cabinet)
                } else {
                    emptyMessage
                        .frame(width: min(cabinet.interior.width - 80, 460))
                        .position(x: cabinet.interior.midX,
                                  y: cabinet.spineBase - cabinet.spineHeight / 2)
                        .allowsHitTesting(false)
                }

                tippedRecord(cabinet)
                    .allowsHitTesting(false)
                    .zIndex(5)

                caption
                    .frame(width: cabinet.interior.width - 40)
                    .position(x: cabinet.interior.midX, y: cabinet.captionY)
                    .allowsHitTesting(false)

                if let record = model.pulled {
                    pulledOut(record, size: geo.size)
                }

                header
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(.top, 54)
                    .padding(.horizontal, 34)

                footer
                    .position(x: geo.size.width / 2, y: geo.size.height - 14)
                    .allowsHitTesting(false)
            }
            .coordinateSpace(.named(Self.stage))
        }
        .onAppear {
            model.installMonitor()
            ShelfFlight.shared.shelfOpen = true
        }
        .onDisappear {
            model.removeMonitor()
            ShelfFlight.shared.shelfOpen = false
        }
        // Put on while the shelf is open: it slides into its place; bring
        // it into view.
        .onChange(of: store.lastAdded) { _, id in
            guard let id else { return }
            withAnimation(.easeInOut(duration: 0.4)) { model.scroll.scrollTo(id: id, anchor: .center) }
        }
    }

    // MARK: The records

    private func spines(_ cabinet: ShelfCabinet) -> some View {
        let headroom = ShelfCabinet.headroom
        return ScrollView(.horizontal, showsIndicators: false) {
            Group {
                // A big shelf only builds the spines in view (and only
                // they fetch their cover colours).
                if store.records.count > 60 {
                    LazyHStack(alignment: .bottom, spacing: 1) { row(cabinet) }
                        .scrollTargetLayout()
                } else {
                    HStack(alignment: .bottom, spacing: 1) { row(cabinet) }
                        .scrollTargetLayout()
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, headroom)
            .frame(height: cabinet.spineHeight + headroom, alignment: .bottom)
            // The packed row casts one shadow on the back of the cabinet.
            .shadow(color: .black.opacity(0.6), radius: 9, x: 4, y: -2)
        }
        .scrollPosition($model.scroll)
        .onScrollGeometryChange(for: ShelfModel.ScrollMetrics.self) { geometry in
            ShelfModel.ScrollMetrics(x: geometry.contentOffset.x,
                                     maxX: max(geometry.contentSize.width - geometry.containerSize.width, 0))
        } action: { _, metrics in
            model.scrollMetrics = metrics
        }
        .frame(width: cabinet.interior.width, height: cabinet.spineHeight + headroom)
        .position(x: cabinet.interior.midX,
                  y: cabinet.spineBase - (cabinet.spineHeight + headroom) / 2)
    }

    private func row(_ cabinet: ShelfCabinet) -> some View {
        ForEach(slots) { slot in
            switch slot {
            case .divider(let letter):
                LetterDivider(letter: letter, height: cabinet.spineHeight)
                    .padding(.horizontal, 1)
                    .zIndex(2)
                    .transition(.opacity)
            case .record(let record):
                spine(record, height: cabinet.spineHeight)
                    // A new one drops into its slot from above.
                    .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity),
                                            removal: .opacity))
            case .bookend:
                Bookend(height: cabinet.spineHeight)
                    .padding(.leading, 1)
            }
        }
    }

    private func spine(_ record: ShelfRecord, height: CGFloat) -> some View {
        let hovered = model.hovered == record.id && model.pulled == nil
        let tipped = model.tipped == record.id && model.pulled == nil
        let pulled = model.pulled?.id == record.id
        return ZStack {
            SpineView(record: record, height: height, pulled: pulled)
                // Under the pointer: nudged up a touch, catching more light;
                // tipped out, the cover stands in for it.
                .offset(y: hovered && !tipped ? -6 : 0)
                .brightness(hovered ? 0.08 : 0)
                .opacity(tipped ? 0 : 1)
                .animation(.easeOut(duration: 0.15), value: hovered)
                .animation(.easeOut(duration: 0.12), value: tipped)
            // The pointer is tracked on the slot itself, which never moves
            // or hides: tracked on the spine, nudging or hiding it took it
            // out from under the pointer, which untipped it, which put it
            // back under the pointer… and the records flapped.
            Color.white.opacity(0.001)
                .onHover { inside in
                    if inside { model.hover(record.id) } else { model.unhover(record.id) }
                }
                .onTapGesture { model.pull(record) }
                .help("\(record.title) — \(record.artist)")
        }
        // Where its slot is, for the record coming out and going back.
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.stage)) } action: {
            model.slotFrames[record.id] = $0
        }
    }

    private enum Slot: Identifiable {
        case divider(String)
        case record(ShelfRecord)
        case bookend

        var id: String {
            switch self {
            case .divider(let letter): "divider|" + letter
            case .record(let record): record.id
            case .bookend: "bookend"
            }
        }
    }

    /// The records in shelf order; A–Z gets a divider card in front of
    /// each letter.
    private var slots: [Slot] {
        var out: [Slot] = []
        var letter: String?
        let byArtist = store.sortOrder == .artist
        for record in store.sorted {
            if byArtist, record.letter != letter {
                letter = record.letter
                out.append(.divider(record.letter))
            }
            out.append(.record(record))
        }
        out.append(.bookend)
        return out
    }

    // MARK: Pulled out

    /// Three layers straight into the stage's ZStack, so each comes and
    /// goes with its own transition.
    @ViewBuilder
    private func pulledOut(_ record: ShelfRecord, size: CGSize) -> some View {
        let side = min(size.height * 0.6, size.width * 0.34, 420)
        let detailsWidth: CGFloat = 300
        let total = side * (1 + RecordFace.vinylSlide) + 44 + detailsWidth
        let left = max((size.width - total) / 2, 30)
        let center = CGPoint(x: left + side / 2, y: size.height * 0.5)
        // Over the shelf, between it and the record in your hands;
        // click it to put the record back.
        // Explicit z-order: leaving, a view without one is drawn under its
        // siblings (behind the cabinet), and the put-back is never seen.
        Color.black.opacity(0.86)
            .contentShape(Rectangle())
            .onTapGesture { model.putBack() }
            .transition(.opacity)
            .zIndex(10)

        // Rises out of its slot and turns to face you; put back, it turns
        // edge-on and drops back down into the slot.
        PulledRecord(record: record, size: side, vinylOut: model.vinylOut)
            .modifier(Discarded(gone: model.discarding))
            .transition(.modifier(
                active: TakenOff(progress: 0, slot: model.pullSlot, center: center, side: side),
                identity: TakenOff(progress: 1, slot: model.pullSlot, center: center, side: side)))
            .zIndex(12)

        details(record)
            .frame(width: detailsWidth, alignment: .leading)
            .position(x: left + side * (1 + RecordFace.vinylSlide) + 44 + detailsWidth / 2,
                      y: center.y)
            .transition(.opacity.combined(with: .offset(x: 24)))
            .zIndex(11)
    }

    private func details(_ record: ShelfRecord) -> some View {
        let kind = record.kind == .album ? " · ALBUM" : record.kind == .mixtape ? " · MIXTAPE" : ""
        return VStack(alignment: .leading, spacing: 10) {
            Text((store.sortOrder == .artist ? "FROM THE SHELF · \(record.letter)" : "FROM THE SHELF") + kind)
                .font(.system(size: 10, weight: .heavy, design: .monospaced))
                .kerning(2)
                .foregroundStyle(.white.opacity(0.4))
            Text(record.title)
                .font(.system(size: 28, weight: .bold, design: .serif))
                .foregroundStyle(.white)
                .lineLimit(3)
                .minimumScaleFactor(0.6)
            if !record.artist.isEmpty {
                Text(record.artist)
                    .font(.system(size: 16, design: .serif))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(2)
            }
            Text(([record.countLabel?.uppercased()].compactMap { $0 }
                  + ["ADDED " + record.addedAt.formatted(.dateTime.day().month(.abbreviated).year()).uppercased()])
                    .joined(separator: " · "))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .kerning(1.5)
                .foregroundStyle(.white.opacity(0.45))
            if let tracks = record.tracks, !tracks.isEmpty {
                tracklist(tracks)
            }
            HStack(spacing: 10) {
                ShelfPill(title: record.isSong ? "Play" : "Play from the top", symbol: "play.fill",
                          primary: true) { model.play() }
                ShelfPill(title: "Put back", symbol: nil, primary: false) { model.putBack() }
            }
            .padding(.top, 8)
            Button { model.takeOff() } label: {
                HStack(spacing: 5) {
                    Image(systemName: "minus.circle").font(.system(size: 10, weight: .semibold))
                    Text("Take off shelf").font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(.white.opacity(0.6))
            }
            .buttonStyle(.plain)
            .padding(.top, 2)
        }
    }

    /// An album's or mixtape's songs; click one to play from there.
    private func tracklist(_ tracks: [ShelfTrack]) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(tracks.enumerated()), id: \.offset) { index, track in
                    TrackLine(number: index + 1, track: track,
                              showArtist: model.pulled?.kind == .mixtape) {
                        model.play(track: index)
                    }
                }
            }
        }
        .frame(height: min(CGFloat(tracks.count) * 24, 9 * 24))
        .padding(.vertical, 2)
    }

    // MARK: Chrome

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("THE SHELF")
                .font(.system(size: 12, weight: .heavy, design: .monospaced))
                .kerning(2.5)
                .foregroundStyle(.white.opacity(0.75))
            if !store.records.isEmpty {
                let count = store.records.count
                Text("\(count) record\(count == 1 ? "" : "s")")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.4))
                sortToggle
            }
            Spacer()
            Button(action: onClose) {
                HStack(spacing: 5) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                    Text("Close shelf")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(.white.opacity(0.85))
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(Capsule().fill(.white.opacity(0.10)))
            }
            .buttonStyle(.plain)
        }
    }

    /// "A–Z · Recently added": how the records are filed (remembered).
    private var sortToggle: some View {
        HStack(spacing: 6) {
            sortOption("A–Z", .artist)
            Text("·").foregroundStyle(.white.opacity(0.25))
            sortOption("Recently added", .recent)
        }
        .font(.system(size: 11, weight: .semibold, design: .monospaced))
        .padding(.leading, 6)
    }

    private func sortOption(_ title: String, _ order: ShelfStore.SortOrder) -> some View {
        Button {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { store.sortOrder = order }
        } label: {
            Text(title)
                .foregroundStyle(store.sortOrder == order ? .white.opacity(0.9) : .white.opacity(0.35))
                .underline(store.sortOrder == order, color: .white.opacity(0.4))
        }
        .buttonStyle(.plain)
    }

    /// The record the pointer rests on, tipped forward in its own slot like
    /// one being flicked through: its foot stays on the shelf, it leans out
    /// on its spine edge and its cover shows at an angle over its
    /// neighbours (toward the side with room).
    @ViewBuilder
    private func tippedRecord(_ cabinet: ShelfCabinet) -> some View {
        if model.pulled == nil, let id = model.tipped,
           let record = store.records.first(where: { $0.id == id }),
           let slot = model.tippedSlot {
            let side = slot.height
            let reach = side * TippedOut.reach + 8
            let right = slot.minX + reach <= cabinet.interior.maxX - 4
            // Stood on the shelf, its spine edge where the spine is.
            let center = CGPoint(x: right ? slot.minX + side / 2 : slot.maxX - side / 2,
                                 y: slot.maxY - side / 2)
            // Tips itself out as it appears. (Not a .modifier transition: SwiftUI
            // also applied that to the whole stage, tipping it twice.)
            TippingRecord(record: record, side: side, opensRight: right, center: center)
                .id(id)
                .transition(.opacity.animation(.easeIn(duration: 0.12)))
                .zIndex(5) // leaving, it must stay over the cabinet (see pulledOut)
        }
    }

    /// Under the shelf: the hovered record in full (spines cut titles short).
    private var caption: some View {
        let record = store.records.first { $0.id == model.hovered }
        return Group {
            if let record, model.pulled == nil {
                (Text(record.title).font(.system(size: 17, weight: .bold, design: .serif))
                    .foregroundColor(.white.opacity(0.92))
                 + Text(record.artist.isEmpty ? "" : "  ·  " + record.artist)
                    .font(.system(size: 13, design: .serif))
                    .foregroundColor(.white.opacity(0.55))
                 + Text(record.countLabel.map { "  ·  " + $0 } ?? "")
                    .font(.system(size: 12, design: .serif))
                    .foregroundColor(.white.opacity(0.4)))
                    .lineLimit(1)
            } else {
                Text(" ").font(.system(size: 17))
            }
        }
    }

    private var footer: some View {
        Text(model.pulled != nil ? "⏎ to play · esc or click outside to put it back"
             : store.records.isEmpty ? "esc to close"
             : "hover a spine to see its cover · click to pull it out · scroll for more · esc to close")
            .foregroundStyle(.white.opacity(0.32))
            .font(.system(size: 10, weight: .medium))
            .kerning(0.4)
    }

    private var emptyMessage: some View {
        VStack(spacing: 10) {
            Text("Your shelf is empty.")
                .font(.system(size: 17, weight: .semibold, design: .serif))
                .foregroundStyle(.white.opacity(0.6))
            (Text("Hit ") + Text(Image(systemName: "plus")) + Text(Image(systemName: "books.vertical"))
             + Text(" in the bar below while a song plays, or right-click a record in the crate, to keep it here."))
                .font(.system(size: 14, design: .serif))
                .foregroundStyle(.white.opacity(0.42))
                .multilineTextAlignment(.center)
        }
    }
}

// MARK: - Interaction

@MainActor
@Observable
final class ShelfModel {
    struct ScrollMetrics: Equatable {
        var x: CGFloat = 0
        var maxX: CGFloat = 0
    }

    var hovered: String?
    var pulled: ShelfRecord?
    /// The vinyl slides out once the record has come off the shelf.
    var vinylOut = false
    /// Where the pulled record's slot is on the stage (nil: no slot to go
    /// back to, it just fades).
    var pullSlot: CGRect?
    /// Taken off the shelf for good: it sinks away instead of going back.
    var discarding = false
    /// Every spine's slot, kept up to date as the row lays out and scrolls.
    /// Not observed: only read when a spine is hovered or pulled.
    @ObservationIgnored var slotFrames: [String: CGRect] = [:]
    /// The record tipped out to show its cover: the one the pointer has
    /// rested on for a moment (passing over spines only nudges them).
    var tipped: String?
    /// Its slot, as it was when it tipped (fixed, so it can't wander).
    var tippedSlot: CGRect?
    @ObservationIgnored private var tipTask: Task<Void, Never>?

    /// Long enough that sweeping across the shelf doesn't tip every record.
    static let tipDelay = Duration.milliseconds(170)

    func hover(_ id: String) {
        guard pulled == nil else { return }
        hovered = id
        guard tipped != id else { return }
        tipped = nil
        tipTask?.cancel()
        tipTask = Task { [weak self] in
            try? await Task.sleep(for: Self.tipDelay)
            guard let self, !Task.isCancelled, self.hovered == id, self.pulled == nil else { return }
            self.tippedSlot = self.slotFrames[id]
            self.tipped = id
        }
    }

    func unhover(_ id: String) {
        guard hovered == id else { return }
        tipTask?.cancel()
        hovered = nil
        tipped = nil
    }
    var scroll = ScrollPosition(edge: .leading)
    @ObservationIgnored var scrollMetrics = ScrollMetrics()

    @ObservationIgnored private let commands: PlayerController
    @ObservationIgnored private let onClose: () -> Void
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var pullTask: Task<Void, Never>?

    init(commands: PlayerController, initialPull: String?, onClose: @escaping () -> Void) {
        self.commands = commands
        self.onClose = onClose
        if let initialPull, let record = ShelfStore.shared.records.first(where: { $0.id == initialPull }) {
            pulled = record
            vinylOut = true
        }
        // Debug snapshots: a spine hovered, by title.
        if let title = ProcessInfo.processInfo.environment["VINYL33_SNAPSHOT_SHELF_HOVER"],
           let id = ShelfStore.shared.records.first(where: { $0.title == title })?.id {
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(1)) // once the row is laid out
                self?.hover(id)
            }
        }
    }

    /// Out of the slot and into your hands.
    static let pullDuration = 0.8
    /// Back down into the slot.
    static let putBackDuration = 0.75

    func pull(_ record: ShelfRecord) {
        guard pulled == nil else { return }
        tipTask?.cancel()
        hovered = nil
        tipped = nil
        pullSlot = slotFrames[record.id]
        discarding = false
        withAnimation(.timingCurve(0.3, 0, 0.2, 1, duration: Self.pullDuration)) { pulled = record }
        pullTask?.cancel()
        pullTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(560))
            guard !Task.isCancelled else { return }
            self?.vinylOut = true
        }
    }

    func putBack() {
        guard let record = pulled else { return }
        pullTask?.cancel()
        vinylOut = false
        // The slot may have moved (the window resized meanwhile).
        if let slot = slotFrames[record.id] { pullSlot = slot }
        withAnimation(.timingCurve(0.45, 0, 0.35, 1, duration: Self.putBackDuration)) { pulled = nil }
    }

    /// Play it (straight from its video, or found through search), and back
    /// to the deck.
    func play(track: Int = 0) {
        guard let record = pulled else { return }
        commands.playFromShelf(record, track: track)
        onClose()
    }

    /// Off the shelf for good: it goes, and its slot closes up.
    func takeOff() {
        guard let record = pulled, !discarding else { return }
        pullTask?.cancel()
        vinylOut = false
        // It sinks away where it is; then the slot closes up.
        withAnimation(.easeIn(duration: 0.3)) { discarding = true }
        pullTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard let self, !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) {
                self.pulled = nil
                ShelfStore.shared.remove(record)
            }
            self.discarding = false
        }
    }

    // MARK: Keys and the scroll wheel

    func installMonitor() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .keyDown]) { [weak self] event in
            // Local monitors run on the main thread. Only the verdict
            // crosses the isolation boundary (NSEvent isn't Sendable).
            nonisolated(unsafe) let unsafeEvent = event
            let used = MainActor.assumeIsolated {
                self?.handle(unsafeEvent) ?? false
            }
            return used ? nil : event
        }
    }

    func removeMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        pullTask?.cancel()
    }

    /// True when the shelf used the event.
    private func handle(_ event: NSEvent) -> Bool {
        // Only the deck's own window (the small modes are panels).
        guard let window = event.window, window.isVisible, !(window is NSPanel) else {
            return false
        }
        switch event.type {
        case .keyDown:
            switch event.keyCode {
            case 53: // esc
                if pulled != nil { putBack() } else { onClose() }
                return true
            case 36, 76: // return / enter
                guard pulled != nil else { return false }
                play()
                return true
            default:
                return false
            }
        case .scrollWheel:
            // The bottom bar keeps its own scrolling.
            guard event.locationInWindow.y > 88 else { return false }
            // The shelf stays put meanwhile; an album's or mixtape's
            // tracklist still scrolls.
            if let pulled { return pulled.isSong }
            return scrollSideways(event)
        default:
            return false
        }
    }

    /// The shelf runs sideways: a plain wheel or an up/down swipe moves
    /// along it too (sideways swipes scroll natively).
    private func scrollSideways(_ event: NSEvent) -> Bool {
        let dy = event.scrollingDeltaY
        guard abs(dy) > abs(event.scrollingDeltaX), scrollMetrics.maxX > 0 else { return false }
        let step = event.hasPreciseScrollingDeltas ? dy : dy * 14
        // The row slides out from under the pointer.
        tipTask?.cancel()
        hovered = nil
        tipped = nil
        let x = min(max(scrollMetrics.x - step, 0), scrollMetrics.maxX)
        scrollMetrics.x = x
        scroll.scrollTo(x: x)
        return true
    }
}

// MARK: - The cabinet (geometry)

/// Where the shelf sits in the stage: a dark walnut niche, centred, with
/// the header above it and the caption and hint below.
struct ShelfCabinet {
    let size: CGSize
    /// Room above the spines (dividers stick up, hovered records lift).
    static let headroom: CGFloat = 40
    static let side: CGFloat = 20
    static let plank: CGFloat = 16
    static let board: CGFloat = 22

    let spineHeight: CGFloat
    /// Where the records stand (top of the shelf board).
    let spineBase: CGFloat
    /// Underside of the plank above.
    let ceiling: CGFloat
    let interior: CGRect

    init(size: CGSize) {
        self.size = size
        spineHeight = min(max(size.height - 280, 150), 380)
        let block = Self.plank + 52 + spineHeight + Self.board + 52
        let top = 92 + max((size.height - 30 - 92 - block) / 2, 0)
        ceiling = top + Self.plank
        spineBase = ceiling + 52 + spineHeight
        let x0 = max(size.width * 0.04, 26) + Self.side
        interior = CGRect(x: x0, y: ceiling, width: size.width - 2 * x0, height: spineBase - ceiling)
    }

    var captionY: CGFloat { spineBase + Self.board + 30 }

}

/// Walnut: back panel, the plank above, the board the records stand on,
/// and the cabinet sides, lit from above.
private struct CabinetView: View {
    let cabinet: ShelfCabinet

    var body: some View {
        let inner = cabinet.interior
        let outer = inner.insetBy(dx: -ShelfCabinet.side, dy: 0)
        ZStack {
            // Back panel, in shadow, a pool of light in the middle.
            WoodGrain(base: Color(red: 0.13, green: 0.075, blue: 0.045), lines: 70, seed: 3)
                .overlay(RadialGradient(colors: [.white.opacity(0.07), .clear],
                                        center: UnitPoint(x: 0.5, y: 0.0),
                                        startRadius: 0, endRadius: inner.width * 0.6))
                .overlay(LinearGradient(colors: [.black.opacity(0.65), .black.opacity(0.1), .clear],
                                        startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.35)))
                .overlay(LinearGradient(stops: [.init(color: .black.opacity(0.55), location: 0),
                                                .init(color: .clear, location: 0.06),
                                                .init(color: .clear, location: 0.94),
                                                .init(color: .black.opacity(0.55), location: 1)],
                                        startPoint: .leading, endPoint: .trailing))
                .frame(width: inner.width, height: inner.height)
                .position(x: inner.midX, y: inner.midY)

            // The plank above.
            plank(width: outer.width, height: ShelfCabinet.plank, seed: 11)
                .position(x: outer.midX, y: cabinet.ceiling - ShelfCabinet.plank / 2)

            // Sides.
            ForEach([outer.minX + ShelfCabinet.side / 2, outer.maxX - ShelfCabinet.side / 2],
                    id: \.self) { x in
                WoodGrain(base: Color(red: 0.24, green: 0.14, blue: 0.085), lines: 14, seed: Int(x),
                          vertical: true)
                    .overlay(LinearGradient(colors: [.white.opacity(0.10), .clear, .black.opacity(0.35)],
                                            startPoint: .leading, endPoint: .trailing))
                    .frame(width: ShelfCabinet.side,
                           height: inner.height + ShelfCabinet.plank + ShelfCabinet.board)
                    .position(x: x, y: inner.midY + (ShelfCabinet.board - ShelfCabinet.plank) / 2)
            }

            // The board the records stand on: a lit top edge, then its face.
            VStack(spacing: 0) {
                Rectangle()
                    .fill(LinearGradient(colors: [Color(red: 0.42, green: 0.27, blue: 0.17),
                                                  Color(red: 0.30, green: 0.18, blue: 0.11)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(height: 5)
                plank(width: outer.width, height: ShelfCabinet.board - 5, seed: 29)
            }
            .frame(width: outer.width, height: ShelfCabinet.board)
            .shadow(color: .black.opacity(0.7), radius: 14, y: 10)
            .position(x: outer.midX, y: cabinet.spineBase + ShelfCabinet.board / 2)
        }
        .allowsHitTesting(false)
    }

    private func plank(width: CGFloat, height: CGFloat, seed: Int) -> some View {
        WoodGrain(base: Color(red: 0.26, green: 0.155, blue: 0.095), lines: 6, seed: seed)
            .overlay(LinearGradient(colors: [.white.opacity(0.08), .clear, .black.opacity(0.3)],
                                    startPoint: .top, endPoint: .bottom))
            .frame(width: width, height: height)
    }
}

/// Wavy grain lines over a base colour; deterministic per seed.
private struct WoodGrain: View {
    let base: Color
    let lines: Int
    let seed: Int
    var vertical = false

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(base))
            var rng = UInt64(truncatingIfNeeded: seed &* 2_654_435_761 &+ 1)
            func next() -> Double {
                rng = rng &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return Double(rng >> 33) / Double(1 << 31)
            }
            let length = vertical ? size.height : size.width
            let across = vertical ? size.width : size.height
            for _ in 0..<lines {
                let offset = next() * across
                let amplitude = 0.6 + next() * 2.4
                let wavelength = 120 + next() * 260
                let phase = next() * .pi * 2
                var path = Path()
                var t: CGFloat = 0
                while t <= length {
                    let wobble = amplitude * sin(Double(t) / wavelength * .pi * 2 + phase)
                    let point = vertical ? CGPoint(x: offset + wobble, y: t) : CGPoint(x: t, y: offset + wobble)
                    if t == 0 { path.move(to: point) } else { path.addLine(to: point) }
                    t += 8
                }
                let light = next() > 0.55
                context.stroke(path, with: .color(light ? .white.opacity(0.025 + next() * 0.035)
                                                        : .black.opacity(0.10 + next() * 0.14)),
                               lineWidth: 0.5 + next() * 1.4)
            }
        }
    }
}

// MARK: - Spines and dividers

/// A record seen spine-out: a strip of printed cardboard in a colour from
/// its cover, title and artist running down it.
private struct SpineView: View {
    let record: ShelfRecord
    let height: CGFloat
    /// Taken off the shelf: an empty slot where it stood.
    let pulled: Bool

    @State private var rgb: SpinePalette.RGB?

    /// Singles, doubles, gatefolds: not every spine is as thick.
    static func thickness(_ record: ShelfRecord, height: CGFloat) -> CGFloat {
        let widths: [CGFloat] = [24, 26, 26, 28, 25, 32, 27]
        // An album is a fatter sleeve (a gatefold); a mixtape a little too.
        let kind: CGFloat = record.kind == .album ? 1.45 : record.kind == .mixtape ? 1.2 : 1
        return (widths[record.seed % widths.count] * kind * max(min(height / 340, 1.15), 0.8)).rounded()
    }

    var body: some View {
        let width = Self.thickness(record, height: height)
        let tall = height - CGFloat(record.seed % 4) // a little uneven, like real sleeves
        return ZStack {
            if pulled {
                // Where it stood: a dark gap into the back of the cabinet.
                LinearGradient(colors: [.black.opacity(0.75), .black.opacity(0.45)],
                               startPoint: .leading, endPoint: .trailing)
                    // Stays dark until the record is back down in it.
                    .transition(.asymmetric(
                        insertion: .opacity.animation(.easeOut(duration: 0.1)),
                        removal: .opacity.animation(.linear(duration: 0.08)
                            .delay(ShelfModel.putBackDuration * 0.86))))
            } else {
                // Leaves as the record rises out; back when it has landed.
                card(width: width, height: tall)
                    .transition(.asymmetric(
                        insertion: .opacity.animation(.easeOut(duration: 0.1)
                            .delay(ShelfModel.putBackDuration * 0.86)),
                        removal: .opacity.animation(.easeOut(duration: 0.1))))
            }
        }
        .frame(width: width, height: tall)
        .task(id: record.paletteURL) {
            if let hit = SpinePalette.shared.cached(record.paletteURL) { rgb = hit; return }
            let found = await SpinePalette.shared.color(for: record.paletteURL)
            withAnimation(.easeOut(duration: 0.4)) { rgb = found }
        }
    }

    private func card(width: CGFloat, height: CGFloat) -> some View {
        let mixtape = record.kind == .mixtape
        let color = spineColor
        // A mixtape is a home-made sleeve: plain card, written on, with a
        // strip of its first cover's colour down each edge.
        let ink = mixtape || color.isLight ? Color(white: 0.07).opacity(0.85) : Color.white.opacity(0.9)
        let fontSize = min(width * 0.5, 14)
        return ZStack {
            if mixtape {
                Color(red: 0.88, green: 0.84, blue: 0.74)
                HStack(spacing: 0) {
                    Color(nsColor: color.nsColor).frame(width: 3)
                    Spacer(minLength: 0)
                    Color(nsColor: color.nsColor).frame(width: 3)
                }
            } else {
                Color(nsColor: color.nsColor)
            }
            if record.kind == .album {
                // The gatefold: a second fold line down the spine.
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Rectangle().fill(.black.opacity(0.22)).frame(width: 1)
                    Rectangle().fill(.white.opacity(0.08)).frame(width: 1)
                    Spacer(minLength: 0).frame(width: width * 0.3)
                }
            }
            // The fold: rounded at the edges, a highlight just in from the left.
            LinearGradient(stops: [.init(color: .black.opacity(0.45), location: 0),
                                   .init(color: .white.opacity(0.13), location: 0.16),
                                   .init(color: .clear, location: 0.42),
                                   .init(color: .black.opacity(0.10), location: 0.78),
                                   .init(color: .black.opacity(0.5), location: 1)],
                           startPoint: .leading, endPoint: .trailing)
            // Lit from above; scuffed and in shadow at the foot.
            LinearGradient(stops: [.init(color: .white.opacity(0.10), location: 0),
                                   .init(color: .clear, location: 0.3),
                                   .init(color: .black.opacity(0.08), location: 0.8),
                                   .init(color: .black.opacity(0.35), location: 1)],
                           startPoint: .top, endPoint: .bottom)
            lettering(ink: ink, fontSize: fontSize, width: width, height: height)
            // Edge wear.
            Rectangle().stroke(.white.opacity(color.isLight ? 0.18 : 0.07), lineWidth: 0.6)
        }
        .clipShape(RoundedRectangle(cornerRadius: 1.5))
    }

    /// Reads top to bottom, as spines do.
    private func lettering(ink: Color, fontSize: CGFloat, width: CGFloat, height: CGFloat) -> some View {
        HStack(spacing: fontSize * 0.8) {
            Text(record.title)
                .font(record.kind == .mixtape
                      ? .system(size: fontSize, weight: .semibold, design: .serif).italic()
                      : .system(size: fontSize, weight: .bold, design: .serif))
                .lineLimit(1)
                // Short spines leave the artist a little more room.
                .frame(maxWidth: height * (height < 280 ? 0.5 : 0.58), alignment: .leading)
                .layoutPriority(1)
            if !spineByline.isEmpty {
                // In full, cut short with room to read, or not at all (the
                // hover tile has it in full).
                let artist = Text(spineByline)
                    .font(.system(size: max(fontSize * 0.7, 8.5), weight: .semibold, design: .monospaced))
                    .kerning(1.1)
                ViewThatFits(in: .horizontal) {
                    artist.fixedSize()
                    ForEach([96, 80, 64, 50] as [CGFloat], id: \.self) { width in
                        artist.lineLimit(1).frame(width: width, alignment: .leading)
                    }
                    Color.clear.frame(width: 0, height: 0)
                }
                .opacity(0.72)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(ink)
        .padding(.horizontal, 12)
        .frame(width: height, height: width)
        .rotationEffect(.degrees(90))
        .frame(width: width, height: height)
    }

    /// The small print down the spine: the artist; a mixtape says so.
    private var spineByline: String {
        if record.kind == .mixtape { return "MIXTAPE · \(record.tracks?.count ?? 0)" }
        return record.artist.uppercased()
    }

    private var spineColor: SpineColor {
        guard let rgb else {
            // Not loaded yet (or no cover): a muted colour of its own.
            return SpineColor(nsColor: NSColor(hue: record.record.hue, saturation: 0.38,
                                               brightness: 0.40, alpha: 1))
        }
        return SpineColor(rgb: rgb)
    }
}

/// A cover colour made printable: not neon, not lost in the dark.
private struct SpineColor {
    let nsColor: NSColor

    init(nsColor: NSColor) { self.nsColor = nsColor }

    init(rgb: SpinePalette.RGB) {
        let raw = NSColor(srgbRed: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        raw.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        // Printed on card stock: a little duller than the cover on screen.
        nsColor = NSColor(hue: h, saturation: min(s * 0.8, 0.66),
                          brightness: min(max(b * 0.86, 0.16), 0.8), alpha: 1)
    }

    var isLight: Bool {
        guard let c = nsColor.usingColorSpace(.sRGB) else { return false }
        return 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent > 0.56
    }
}

/// A record-store divider seen edge-on between the records: a thin
/// card, its index tab sticking up above them with the letter.
private struct LetterDivider: View {
    let letter: String
    let height: CGFloat

    private static let card = Color(red: 0.88, green: 0.84, blue: 0.74)
    private static let ink = Color(red: 0.16, green: 0.10, blue: 0.06)
    static let tab: CGFloat = 22

    var body: some View {
        // The card's edge, in the shade of the records either side; the
        // tab is wider than it and rests over their tops.
        Rectangle()
            .fill(LinearGradient(colors: [Self.card.opacity(0.75), Self.card.opacity(0.35)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay(LinearGradient(colors: [.black.opacity(0.35), .clear, .black.opacity(0.45)],
                                    startPoint: .leading, endPoint: .trailing))
            .frame(width: 5, height: height + Self.tab - 4)
            .overlay(alignment: .top) {
                Text(letter)
                    .font(.system(size: 11, weight: .heavy, design: .serif))
                    .foregroundStyle(Self.ink)
                    .frame(width: 19, height: Self.tab)
                    .background(
                        UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4)
                            .fill(LinearGradient(colors: [Self.card, Self.card.opacity(0.9)],
                                                 startPoint: .top, endPoint: .bottom))
                            .shadow(color: .black.opacity(0.4), radius: 2, y: 1.5)
                    )
                    .fixedSize()
            }
    }
}

/// Holds the end of the row up: a steel bookend, seen edge-on.
private struct Bookend: View {
    let height: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3)
                .fill(LinearGradient(colors: [Color(white: 0.42), Color(white: 0.16)],
                                     startPoint: .leading, endPoint: .trailing))
                .overlay(alignment: .leading) {
                    Rectangle().fill(.white.opacity(0.35)).frame(width: 1)
                }
                .frame(width: 7, height: height * 0.55)
            // Its foot, slid under the last record.
            Rectangle()
                .fill(Color(white: 0.2))
                .frame(width: 30, height: 3)
                .offset(x: -11)
        }
        .frame(width: 8, height: height)
    }
}

// MARK: - The record off the shelf

/// Out of the shelf: the sleeve facing you, the vinyl slid half out.
private struct PulledRecord: View {
    let record: ShelfRecord
    let size: CGFloat
    let vinylOut: Bool

    var body: some View {
        let item = record.record
        return ZStack {
            VinylDisc(item: item, diameter: size * 0.96)
            .shadow(color: .black.opacity(0.5), radius: 10, x: 4, y: 6)
            .offset(x: vinylOut ? size * RecordFace.vinylSlide : 0)
            .animation(.spring(response: 0.6, dampingFraction: 0.8), value: vinylOut)
            SleeveFront(item: item, size: size)
                .shadow(color: .black.opacity(0.55), radius: 22, x: -4, y: 14)
        }
        .frame(width: size, height: size)
    }
}

/// Coming off the shelf: the record rises straight up out of its slot,
/// still edge-on and spine-sized, then turns to face you as it comes over
/// to the middle. Run backwards it's the record being put back: it turns
/// edge-on over its slot and drops down into it.
private struct TakenOff: ViewModifier, @preconcurrency Animatable {
    var progress: Double
    let slot: CGRect?
    let center: CGPoint
    let side: CGFloat

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    private static func beat(_ p: Double, _ start: Double, _ end: Double) -> Double {
        let t = min(max((p - start) / (end - start), 0), 1)
        return t * t * (3 - 2 * t)
    }

    func body(content: Content) -> some View {
        let p = min(max(progress, 0), 1)
        guard let slot, slot.height > 1 else {
            // Nowhere to come from: it just fades up.
            return AnyView(content
                .frame(width: side, height: side)
                .scaleEffect(0.92 + 0.08 * p)
                .opacity(p)
                .position(x: center.x, y: center.y + (1 - p) * 20))
        }
        let rise = Self.beat(p, 0, 0.34)
        let turn = Self.beat(p, 0.22, 1)
        // Clear of the row, standing on end over its slot.
        let raised = CGPoint(x: slot.midX, y: slot.midY - slot.height * 0.62 * rise)
        let x = raised.x + (center.x - raised.x) * turn
        let y = raised.y + (center.y - raised.y) * turn
        let small = slot.height / side
        let scale = small + (1 - small) * turn
        return AnyView(content
            .frame(width: side, height: side)
            .rotation3DEffect(.degrees(-86 * (1 - turn)), axis: (x: 0, y: 1, z: 0),
                              perspective: 0.45)
            .brightness(-0.25 * (1 - turn))
            .scaleEffect(scale)
            // Into the slot: gone the moment it's down (the spine takes over).
            .opacity(min(p / 0.05, 1))
            .position(x: x, y: y))
    }
}

/// One song in a pulled-out album's or mixtape's list.
private struct TrackLine: View {
    let number: Int
    let track: ShelfTrack
    let showArtist: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text("\(number)")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.35))
                    .frame(width: 20, alignment: .trailing)
                (Text(track.title).foregroundColor(.white.opacity(hovered ? 1 : 0.82))
                 + Text(showArtist && !track.artist.isEmpty ? "  " + track.artist : "")
                    .foregroundColor(.white.opacity(0.4)))
                    .font(.system(size: 12, design: .serif))
                    .lineLimit(1)
                Spacer(minLength: 6)
                Image(systemName: "play.fill")
                    .font(.system(size: 8))
                    .foregroundStyle(.white.opacity(hovered ? 0.7 : 0))
                Text(track.duration)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.35))
            }
            .frame(height: 24)
            .padding(.trailing, 8)
            .background(RoundedRectangle(cornerRadius: 4).fill(.white.opacity(hovered ? 0.07 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .disabled(track.videoId == nil && track.title.isEmpty)
    }
}

/// Taken off the shelf for good: sinks and fades where it is.
private struct Discarded: ViewModifier {
    let gone: Bool

    func body(content: Content) -> some View {
        content
            .scaleEffect(gone ? 0.9 : 1)
            .offset(y: gone ? 40 : 0)
            .opacity(gone ? 0 : 1)
    }
}

/// A tipped-out record's front: the sleeve, a little worn at the edges,
/// darker at the spine edge it leans on.
private struct TippedSleeve: View {
    let record: ShelfRecord
    let side: CGFloat
    let opensRight: Bool

    var body: some View {
        SleeveFront(item: record.record, size: side)
            .overlay(
                LinearGradient(colors: [.black.opacity(0.4), .clear],
                               startPoint: opensRight ? .leading : .trailing,
                               endPoint: opensRight ? UnitPoint(x: 0.15, y: 0.5)
                                                    : UnitPoint(x: 0.85, y: 0.5)))
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(.white.opacity(0.12), lineWidth: 1))
            .frame(width: side, height: side)
    }
}

/// A tipped-out record: appears edge-on in its slot and tips out.
private struct TippingRecord: View {
    let record: ShelfRecord
    let side: CGFloat
    let opensRight: Bool
    let center: CGPoint
    @State private var progress = 0.0

    var body: some View {
        TippedSleeve(record: record, side: side, opensRight: opensRight)
            .frame(width: side, height: side)
            .modifier(TippedOut(progress: progress, opensRight: opensRight, center: center))
            .onAppear { withAnimation(.easeOut(duration: 0.24)) { progress = 1 } }
    }
}

/// Edge-on in the row (progress 0) to tipped out (1): turned on its spine
/// edge so the cover shows, the free edge nearer you (so a little taller),
/// its foot on the shelf, its shadow falling on the records beside it.
private struct TippedOut: ViewModifier {
    let progress: Double
    let opensRight: Bool
    let center: CGPoint

    /// How far it stays turned from facing you, tipped out (degrees).
    static let angle: Double = 64
    /// Eye distance, in sleeve widths (smaller is a stronger perspective).
    static let eye: CGFloat = 8
    /// How far past its spine it reaches, in sleeve widths.
    static var reach: CGFloat {
        let a = angle * .pi / 180
        return cos(a) * eye / (eye - sin(a))
    }

    func body(content: Content) -> some View {
        content
            .modifier(Hinged(turn: 90 - (90 - Self.angle) * progress, opensRight: opensRight, eye: Self.eye))
            .shadow(color: .black.opacity(0.5 * progress), radius: 10, x: opensRight ? 8 : -8, y: 2)
            .opacity(progress < 0.1 ? progress / 0.1 : 1)
            .position(center)
    }
}

/// Turns a view about one vertical edge (its hinge), seen in perspective
/// from in front of the hinge's foot: the hinge stays put, the free edge
/// swings toward you, and the foot stays on the line it stands on.
private struct Hinged: GeometryEffect {
    /// Degrees from facing you: 90 is edge-on.
    var turn: Double
    let opensRight: Bool
    let eye: CGFloat

    var animatableData: Double {
        get { turn }
        set { turn = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        let hinge = CGPoint(x: opensRight ? 0 : size.width, y: size.height)
        let a = turn * .pi / 180 * (opensRight ? -1 : 1) // free edge toward you
        var perspective = CATransform3DIdentity
        perspective.m34 = -1 / (eye * max(size.width, 1))
        var t = CATransform3DMakeTranslation(-hinge.x, -hinge.y, 0)
        t = CATransform3DConcat(t, CATransform3DMakeRotation(a, 0, 1, 0))
        t = CATransform3DConcat(t, perspective)
        t = CATransform3DConcat(t, CATransform3DMakeTranslation(hinge.x, hinge.y, 0))
        return ProjectionTransform(t)
    }
}

private struct ShelfPill: View {
    let title: String
    let symbol: String?
    let primary: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 11, weight: .bold))
                }
                Text(title).font(.system(size: 12, weight: primary ? .bold : .semibold))
            }
            .foregroundStyle(primary ? .black : .white.opacity(0.85))
            .padding(.horizontal, primary ? 16 : 14)
            .frame(height: 32)
            .background(Capsule().fill(primary ? .white.opacity(0.9) : .white.opacity(0.10)))
        }
        .buttonStyle(.plain)
    }
}
