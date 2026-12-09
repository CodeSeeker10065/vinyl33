import AppKit
import SwiftUI

/// The listener's saved albums as a record collection on a shelf: spines
/// out, filed A–Z by artist behind little letter dividers, in a dark
/// walnut cabinet over the deck. Hover a spine and it slides out a touch;
/// click it and the record comes off the shelf, turning to show its cover
/// (the vinyl peeking out), with Play album and Put back.
struct ShelfView: View {
    let commands: PlayerController
    let onClose: () -> Void
    /// Flip to the YouTube Music face (to sign in).
    let onBrowse: () -> Void

    @State private var model: ShelfModel
    private var store: ShelfStore { ShelfStore.shared }

    init(commands: PlayerController, initialPull: String? = nil,
         onClose: @escaping () -> Void, onBrowse: @escaping () -> Void) {
        self.commands = commands
        self.onClose = onClose
        self.onBrowse = onBrowse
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

                if !store.albums.isEmpty {
                    spines(cabinet)
                } else {
                    stateMessage
                        .frame(width: min(cabinet.interior.width - 80, 440))
                        .position(x: cabinet.interior.midX,
                                  y: cabinet.spineBase - cabinet.spineHeight / 2)
                }

                caption
                    .frame(width: cabinet.interior.width - 40)
                    .position(x: cabinet.interior.midX, y: cabinet.captionY)
                    .allowsHitTesting(false)

                if let album = model.pulled {
                    pulledOut(album, size: geo.size)
                }

                header
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(.top, 54)
                    .padding(.horizontal, 34)

                footer
                    .position(x: geo.size.width / 2, y: geo.size.height - 14)
                    .allowsHitTesting(false)
            }
        }
        .onAppear {
            model.installMonitor()
            commands.openShelf()
        }
        .onDisappear {
            model.removeMonitor()
            commands.closeShelf()
        }
    }

    // MARK: The records

    private func spines(_ cabinet: ShelfCabinet) -> some View {
        let headroom = ShelfCabinet.headroom
        return ScrollView(.horizontal, showsIndicators: false) {
            Group {
                // A big library only builds the spines in view (and only
                // they fetch their cover colours).
                if store.albums.count > 60 {
                    LazyHStack(alignment: .bottom, spacing: 1) { row(cabinet) }
                } else {
                    HStack(alignment: .bottom, spacing: 1) { row(cabinet) }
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
            case .album(let album):
                spine(album, height: cabinet.spineHeight)
            case .bookend:
                Bookend(height: cabinet.spineHeight)
                    .padding(.leading, 1)
            }
        }
    }

    private func spine(_ album: ShelfAlbum, height: CGFloat) -> some View {
        let hovered = model.hovered == album.id && model.pulled == nil
        let pulled = model.pulled?.id == album.id
        return SpineView(album: album, height: height, pulled: pulled)
            // Hovered: slid a little out toward you, catching more light.
            .scaleEffect(hovered ? 1.035 : 1, anchor: .bottom)
            .offset(y: hovered ? -9 : 0)
            .brightness(hovered ? 0.06 : 0)
            .shadow(color: .black.opacity(hovered ? 0.55 : 0), radius: 8, x: 0, y: 6)
            .zIndex(hovered ? 1 : 0)
            .animation(.spring(response: 0.28, dampingFraction: 0.72), value: hovered)
            .contentShape(Rectangle())
            .onHover { inside in
                if inside { model.hovered = album.id }
                else if model.hovered == album.id { model.hovered = nil }
            }
            .onTapGesture { model.pull(album) }
            .help("\(album.title) — \(album.artist)")
    }

    private enum Slot: Identifiable {
        case divider(String)
        case album(ShelfAlbum)
        case bookend

        var id: String {
            switch self {
            case .divider(let letter): "divider|" + letter
            case .album(let album): album.id
            case .bookend: "bookend"
            }
        }
    }

    /// The albums with a divider card in front of each letter.
    private var slots: [Slot] {
        var out: [Slot] = []
        var letter: String?
        for album in store.albums {
            if album.letter != letter {
                letter = album.letter
                out.append(.divider(album.letter))
            }
            out.append(.album(album))
        }
        out.append(.bookend)
        return out
    }

    // MARK: Pulled out

    /// Three layers straight into the stage's ZStack, so each comes and
    /// goes with its own transition.
    @ViewBuilder
    private func pulledOut(_ album: ShelfAlbum, size: CGSize) -> some View {
        let record = min(size.height * 0.6, size.width * 0.34, 420)
        let detailsWidth: CGFloat = 300
        let total = record * (1 + RecordFace.vinylSlide) + 44 + detailsWidth
        let left = max((size.width - total) / 2, 30)
        let center = CGPoint(x: left + record / 2, y: size.height * 0.5)
        // Over the shelf, between it and the record in your hands;
        // click it to put the record back.
        Color.black.opacity(0.86)
            .contentShape(Rectangle())
            .onTapGesture { model.putBack() }
            .transition(.opacity)

        PulledRecord(album: album, size: record, vinylOut: model.vinylOut,
                     cueing: model.cueing == album.id)
            .position(center)
            .transition(.modifier(active: TakenOff(progress: 0), identity: TakenOff(progress: 1)))

        details(album)
            .frame(width: detailsWidth, alignment: .leading)
            .position(x: left + record * (1 + RecordFace.vinylSlide) + 44 + detailsWidth / 2,
                      y: center.y)
            .transition(.opacity.combined(with: .offset(x: 24)))
    }

    private func details(_ album: ShelfAlbum) -> some View {
        let cueing = model.cueing == album.id
        return VStack(alignment: .leading, spacing: 10) {
            Text("FROM THE SHELF · \(album.letter)")
                .font(.system(size: 10, weight: .heavy, design: .monospaced))
                .kerning(2)
                .foregroundStyle(.white.opacity(0.4))
            Text(album.title)
                .font(.system(size: 28, weight: .bold, design: .serif))
                .foregroundStyle(.white)
                .lineLimit(3)
                .minimumScaleFactor(0.6)
            if !album.artist.isEmpty {
                Text(album.artist)
                    .font(.system(size: 16, design: .serif))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(2)
            }
            Text((album.year.isEmpty ? "ALBUM" : "ALBUM · \(album.year)"))
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .kerning(1.5)
                .foregroundStyle(.white.opacity(0.45))
            HStack(spacing: 10) {
                ShelfPill(title: cueing ? "Cueing it up…" : "Play album",
                          symbol: cueing ? "opticaldisc.fill" : "play.fill", primary: true) {
                    model.play()
                }
                .disabled(!album.canPlay || model.cueing != nil)
                .opacity(album.canPlay ? 1 : 0.4)
                ShelfPill(title: "Put back", symbol: nil, primary: false) { model.putBack() }
            }
            .padding(.top, 8)
            if !album.canPlay {
                Text("YouTube Music didn't say how to play this one.")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.4))
            }
        }
    }

    // MARK: Chrome

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("THE SHELF")
                .font(.system(size: 12, weight: .heavy, design: .monospaced))
                .kerning(2.5)
                .foregroundStyle(.white.opacity(0.75))
            if !store.albums.isEmpty {
                let count = store.albums.count
                Text("\(count) record\(count == 1 ? "" : "s") · A–Z by artist")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.4))
            }
            if store.refreshing {
                Text("dusting off…")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.3))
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

    /// Under the shelf: the hovered record in full (spines cut titles short).
    private var caption: some View {
        let album = store.albums.first { $0.id == model.hovered }
        return Group {
            if let album, model.pulled == nil {
                (Text(album.title).font(.system(size: 17, weight: .bold, design: .serif))
                    .foregroundColor(.white.opacity(0.92))
                 + Text("  ·  " + [album.artist, album.year].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 13, design: .serif))
                    .foregroundColor(.white.opacity(0.55)))
                    .lineLimit(1)
            } else {
                Text(" ").font(.system(size: 17))
            }
        }
    }

    private var footer: some View {
        Group {
            if let notice = model.notice {
                Text(notice)
                    .foregroundStyle(Color(red: 1.0, green: 0.62, blue: 0.42))
            } else {
                Text(model.pulled != nil ? "⏎ to play · esc or click outside to put it back"
                     : store.albums.isEmpty ? "esc to close"
                     : "hover to read a spine · click to pull it out · scroll for more · esc to close")
                    .foregroundStyle(.white.opacity(0.32))
            }
        }
        .font(.system(size: 10, weight: .medium))
        .kerning(0.4)
    }

    /// Loading / empty / signed out / failed, on the bare shelf.
    @ViewBuilder
    private var stateMessage: some View {
        switch store.status {
        case .idle, .loading:
            VStack(spacing: 12) {
                ProgressView().controlSize(.small)
                message("pulling records off the shelf…")
            }
        case .loaded:
            message("Save albums in YouTube Music and they'll line up here.")
        case .signedOut:
            VStack(spacing: 14) {
                message("Sign in to YouTube Music to see the albums you've saved.")
                ShelfPill(title: "Open YouTube Music", symbol: "chevron.left", primary: false,
                          action: onBrowse)
            }
        case .failed(let reason):
            VStack(spacing: 14) {
                message("Couldn't get to your records.")
                Text(reason)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.3))
                    .lineLimit(2)
                ShelfPill(title: "Try again", symbol: "arrow.clockwise", primary: false) {
                    commands.reloadShelf()
                }
            }
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 15, design: .serif))
            .foregroundStyle(.white.opacity(0.5))
            .multilineTextAlignment(.center)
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
    var pulled: ShelfAlbum?
    /// The vinyl slides out once the record has come off the shelf.
    var vinylOut = false
    /// Play album in flight (that record's ID).
    var cueing: String?
    var notice: String?
    var scroll = ScrollPosition(edge: .leading)
    @ObservationIgnored var scrollMetrics = ScrollMetrics()

    @ObservationIgnored private let commands: PlayerController
    @ObservationIgnored private let onClose: () -> Void
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var pullTask: Task<Void, Never>?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?

    init(commands: PlayerController, initialPull: String?, onClose: @escaping () -> Void) {
        self.commands = commands
        self.onClose = onClose
        if let initialPull, let album = ShelfStore.shared.albums.first(where: { $0.id == initialPull }) {
            pulled = album
            vinylOut = true
        }
    }

    func pull(_ album: ShelfAlbum) {
        guard pulled == nil else { return }
        hovered = nil
        withAnimation(.spring(response: 0.55, dampingFraction: 0.84)) { pulled = album }
        pullTask?.cancel()
        pullTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(320))
            guard !Task.isCancelled else { return }
            self?.vinylOut = true
        }
    }

    func putBack() {
        guard pulled != nil, cueing == nil else { return }
        pullTask?.cancel()
        vinylOut = false
        withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) { pulled = nil }
    }

    func play() {
        guard let album = pulled, album.canPlay, cueing == nil else { return }
        cueing = album.id
        Task { [weak self, commands] in
            let playing = await commands.playAlbum(album)
            guard let self else { return }
            self.cueing = nil
            if playing {
                self.onClose()
            } else {
                self.show(notice: "Couldn't put that album on — try again, or play it in YouTube Music.")
            }
        }
    }

    private func show(notice text: String) {
        notice = text
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.notice = nil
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
        noticeTask?.cancel()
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
            if pulled != nil { return true } // the shelf stays put meanwhile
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
/// its cover, title and artist running down it, the year at the foot.
private struct SpineView: View {
    let album: ShelfAlbum
    let height: CGFloat
    /// Taken off the shelf: an empty slot where it stood.
    let pulled: Bool

    @State private var rgb: SpinePalette.RGB?

    /// Singles, doubles, gatefolds: not every spine is as thick.
    static func thickness(_ album: ShelfAlbum, height: CGFloat) -> CGFloat {
        let widths: [CGFloat] = [17, 19, 19, 21, 18, 25, 20]
        return (widths[album.seed % widths.count] * max(min(height / 340, 1.15), 0.8)).rounded()
    }

    var body: some View {
        let width = Self.thickness(album, height: height)
        let tall = height - CGFloat(album.seed % 4) // a little uneven, like real sleeves
        return ZStack {
            if pulled {
                // Where it stood: a dark gap into the back of the cabinet.
                LinearGradient(colors: [.black.opacity(0.75), .black.opacity(0.45)],
                               startPoint: .leading, endPoint: .trailing)
                    .transition(.opacity)
            } else {
                card(width: width, height: tall)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(width: width, height: tall)
        .task(id: album.thumbnail) {
            if let hit = SpinePalette.shared.cached(album.thumbnail) { rgb = hit; return }
            let found = await SpinePalette.shared.color(for: album.thumbnail)
            withAnimation(.easeOut(duration: 0.4)) { rgb = found }
        }
    }

    private func card(width: CGFloat, height: CGFloat) -> some View {
        let color = spineColor
        let ink = color.isLight ? Color(white: 0.07).opacity(0.85) : Color.white.opacity(0.9)
        let fontSize = min(width * 0.5, 11.5)
        return ZStack {
            Color(nsColor: color.nsColor)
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
            Text(album.title)
                .font(.system(size: fontSize, weight: .bold, design: .serif))
                .lineLimit(1)
                // Short spines leave the artist a little more room.
                .frame(maxWidth: height * (height < 280 ? 0.5 : 0.58), alignment: .leading)
                .layoutPriority(1)
            if !album.artist.isEmpty {
                // In full, cut short with room to read, or not at all (the
                // caption under the shelf has it on hover).
                let artist = Text(album.artist.uppercased())
                    .font(.system(size: max(fontSize * 0.66, 6.5), weight: .semibold, design: .monospaced))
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
            if !album.year.isEmpty {
                Text(album.year)
                    .font(.system(size: max(fontSize * 0.6, 6), weight: .medium, design: .monospaced))
                    .kerning(0.6)
                    .opacity(0.5)
                    .fixedSize()
            }
        }
        .foregroundStyle(ink)
        .padding(.horizontal, 12)
        .frame(width: height, height: width)
        .rotationEffect(.degrees(90))
        .frame(width: width, height: height)
    }

    private var spineColor: SpineColor {
        guard let rgb else {
            // Not loaded yet (or no cover): a muted colour of its own.
            return SpineColor(nsColor: NSColor(hue: album.record.hue, saturation: 0.38,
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

/// Out of the shelf: the sleeve facing you, the vinyl slid half out (it
/// spins up while the album is being put on).
private struct PulledRecord: View {
    let album: ShelfAlbum
    let size: CGFloat
    let vinylOut: Bool
    let cueing: Bool

    var body: some View {
        let record = album.record
        return ZStack {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !cueing)) { context in
                VinylDisc(item: record, diameter: size * 0.96,
                          angle: cueing ? context.date.timeIntervalSinceReferenceDate
                              .truncatingRemainder(dividingBy: 1.8) / 1.8 * 360 : 0)
            }
            .shadow(color: .black.opacity(0.5), radius: 10, x: 4, y: 6)
            .offset(x: vinylOut ? size * RecordFace.vinylSlide : 0)
            .animation(.spring(response: 0.6, dampingFraction: 0.8), value: vinylOut)
            SleeveFront(item: record, size: size)
                .shadow(color: .black.opacity(0.55), radius: 22, x: -4, y: 14)
        }
        .frame(width: size, height: size)
    }
}

/// Coming off the shelf: the record turns from spine-on to face-on as it
/// rises out of the row.
private struct TakenOff: ViewModifier {
    let progress: Double

    func body(content: Content) -> some View {
        content
            .rotation3DEffect(.degrees((1 - progress) * -82), axis: (x: 0, y: 1, z: 0),
                              perspective: 0.6)
            .scaleEffect(0.55 + 0.45 * progress)
            .offset(y: (1 - progress) * 160)
            .opacity(progress)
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
