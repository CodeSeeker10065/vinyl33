import AppKit
import SwiftUI

/// The listener's own shelf: the songs they put on it from the deck or the
/// crate, spines out on a frosted glass shelf over the deck (in the deck's
/// own tinted light) — filed A–Z by artist behind little letter dividers,
/// or newest first. Rest on a spine and its record tips out of the row to
/// show its cover; click it and the
/// record rises out of its slot, turning to show its cover (the vinyl
/// peeking out), with Play, Take off shelf and Put back. Its other sides are
/// the albums in the YouTube Music library, and what friends sent.
struct ShelfView: View {
    /// The stage's coordinate space: where a spine's slot is, for the
    /// record coming out of it and going back in.
    nonisolated static let stage = "shelfStage"

    let commands: PlayerController
    let onClose: () -> Void

    @State private var model: ShelfModel
    /// Where "Send to a Friend" takes a record.
    @Environment(GiftPost.self) private var gifts: GiftPost?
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
                // The deck's own backdrop (its cover's light), the deck
                // itself hidden: the shelf reads as part of the same room.
                BackgroundView(artwork: commands.state.artwork)
                    .overlay(Color.black.opacity(0.3))
                    .allowsHitTesting(false)

                CabinetView(cabinet: cabinet)

                if !store.shown.isEmpty {
                    spines(cabinet)
                } else {
                    emptyMessage(cabinet.spineHeight)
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
            if store.source == .library { commands.syncLibrary() }
            model.isCovered = { [gifts] in gifts?.isShown == true }
            model.openParcel = { [gifts] in gifts?.open($0) }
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
                if store.shown.count > 60 {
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
            // The packed row casts one soft shadow on the panel behind.
            .shadow(color: .black.opacity(0.4), radius: 8, x: 3, y: 0)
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
            Group {
                if record.sealed == true, let gift = record.gift {
                    ParcelView(card: gift, height: height)
                        .accessibilityLabel("\(record.parcelName), not opened yet")
                } else {
                    SpineView(record: record, height: height, pulled: pulled)
                }
            }
                // Under the pointer: nudged up a touch, catching more light.
                // Pulled out, it's drawn coming out (see PulledPeek): the
                // slot behind it is empty.
                .offset(y: hovered && !tipped ? -6 : 0)
                .brightness(hovered ? 0.08 : 0)
                .opacity(tipped ? 0 : 1)
                .animation(nil, value: tipped)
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
                .onTapGesture { model.pick(record) }
                .help(record.sealed == true ? "\(record.parcelName), not opened yet. Click to open it"
                      : record.gift != nil ? record.title + (record.sender.map { " — from " + $0 } ?? "")
                      : "\(record.title) — \(record.artist)")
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
        Color.black.opacity(0.72)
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

        // There's more to say about a friend's: in a small window it keeps
        // clear of the header, and a little lower.
        let header: CGFloat = 90, sent = record.gift != nil
        let middle = sent && size.height < 560 ? (header + size.height - 26) / 2 : center.y
        details(record, in: size)
            .frame(width: detailsWidth, alignment: .leading)
            .frame(height: sent ? 2 * (middle - header) : nil)
            .position(x: left + side * (1 + RecordFace.vinylSlide) + 44 + detailsWidth / 2,
                      y: middle)
            .transition(.opacity.combined(with: .offset(x: 24)))
            .zIndex(11)
    }

    private func details(_ record: ShelfRecord, in size: CGSize) -> some View {
        let library = record.fromLibrary == true, sent = record.gift != nil
        return VStack(alignment: .leading, spacing: 8) {
            Text((library ? "IN YOUR YOUTUBE MUSIC LIBRARY" : sent ? "FROM FRIENDS" : "ON YOUR SHELF")
                 + (store.sortOrder == .artist ? " · \(record.letter)" : ""))
                .font(.system(size: 10, weight: .bold))
                .kerning(1.2)
                .foregroundStyle(.white.opacity(0.45))
            Text(record.title)
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(sent ? 4 : 3)
                .minimumScaleFactor(0.6)
            if !record.artist.isEmpty {
                Text(record.artist)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(2)
            }
            if let gift = record.gift { written(gift) }
            Text(([record.kind == .album && record.songs.isEmpty ? "Album" : record.countLabel ?? "Song"]
                  + (library ? [] : [(sent ? "came " : "added ") + record.addedAt.formatted(.dateTime.day().month(.abbreviated).year())]))
                    .joined(separator: " · "))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.45))
            if let tracks = record.tracks, !tracks.isEmpty {
                if sent {
                    // As many as there's room for, under the note.
                    ViewThatFits(in: .vertical) {
                        ForEach((1...6).reversed(), id: \.self) { tracklist(tracks, rows: $0) }
                    }
                    .layoutPriority(-1)
                } else {
                    tracklist(tracks, rows: rows(record, in: size))
                }
            } else if record.kind == .album {
                HStack(spacing: 8) {
                    if model.tracksFailed {
                        Image(systemName: "exclamationmark.triangle").font(.system(size: 11))
                        Text("Couldn't load its songs.")
                    } else {
                        ProgressView().controlSize(.small)
                        Text("Getting its songs…")
                    }
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.5))
                .frame(height: 40)
            }
            HStack(spacing: 10) {
                ShelfPill(title: record.songs.count == 1 ? "Play" : "Play from the top", symbol: "play.fill",
                          primary: true) { model.play() }
                ShelfPill(title: "Put back", symbol: nil, primary: false) { model.putBack() }
            }
            .padding(.top, 8)
            HStack(spacing: 14) {
                SendToFriend(missing: model.songsMissing(from: record)) { gifts?.press(record) }
                if library {
                    // Your YouTube Music library is only read, never changed:
                    // the one thing to do here is keep a copy on this Mac.
                    let kept = store.contains(record)
                    Button { store.keep(record) } label: {
                        HStack(spacing: 5) {
                            Image(systemName: kept ? "checkmark.circle.fill" : "plus.circle")
                                .font(.system(size: 10, weight: .semibold))
                            Text(kept ? "On my shelf too" : "Keep on my shelf")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(.white.opacity(kept ? 0.45 : 0.75))
                    }
                    .buttonStyle(.plain)
                    .disabled(kept || record.tracks == nil)
                } else if !sent {
                    quietButton("Take off shelf", symbol: "minus.circle") { model.takeOff() }
                }
            }
            .padding(.top, 2)
            if sent {
                ZStack(alignment: .leading) {
                    if model.isAsking { askingFirst.transition(.opacity) } else { friendsButtons(record).transition(.opacity) }
                }
                .frame(height: 38, alignment: .top)
                .padding(.top, 4)
            }
        }
    }

    private func friendsButtons(_ record: ShelfRecord) -> some View {
        HStack(spacing: 16) {
            quietButton("Open the parcel again", symbol: "shippingbox") { model.openParcel(record) }
            quietButton("Take off shelf", symbol: "minus.circle") { model.askFirst() }
        }
    }

    /// A friend's record can't be got back: asked once before it goes.
    private var askingFirst: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Delete it for good? It can't be got back.")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
            HStack(spacing: 16) {
                quietButton("Delete it", symbol: "trash", tint: Color(red: 1, green: 0.52, blue: 0.45)) { model.takeOff() }
                quietButton("Keep it", symbol: nil) { model.stopAsking() }
            }
        }
        .fixedSize()
    }

    private func quietButton(_ title: String, symbol: String?, tint: Color = .white.opacity(0.6),
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .semibold)) }
                Text(title).font(.system(size: 11.5, weight: .semibold))
            }
            .foregroundStyle(tint)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
    }

    /// What a friend wrote on it.
    private func written(_ gift: GiftCard) -> some View {
        // (With no name of its own a record is "A record from …": a long name isn't said twice.)
        let isSaid = gift.label.isEmpty && gift.from.unicodeScalars.count > Handwriting.Names.short
        let from = isSaid ? "" : gift.from
        return VStack(alignment: .leading, spacing: 6) {
            if !from.isEmpty || !gift.to.isEmpty {
                Text([gift.to.isEmpty ? "Pressed" : "Pressed for \(gift.to)", from.isEmpty ? "" : "by \(from)"]
                    .filter { !$0.isEmpty }.joined(separator: " "))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !gift.note.isEmpty {
                Text(gift.note)
                    .font(.gift(13.5, 500))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(4)
                    .minimumScaleFactor(0.8)
            }
        }
    }

    /// How many show at once: fewer where the buttons would be pushed out of
    /// a small window.
    private func rows(_ record: ShelfRecord, in size: CGSize) -> Int {
        size.height < 560 ? (record.artist.isEmpty ? 6 : 5) : 9
    }

    /// An album's or mixtape's songs; click one to play from there.
    private func tracklist(_ tracks: [ShelfTrack], rows: Int) -> some View {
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
        .frame(height: CGFloat(min(tracks.count, rows)) * 24)
        .padding(.vertical, 2)
    }

    // MARK: Chrome

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("Shelf")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white.opacity(0.92))
                .fixedSize()
            sourceToggle
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            if store.source == .library {
                libraryStatus
            }
            if !store.shown.isEmpty {
                let count = store.shown.count
                // (Left out where a small window hasn't the room.)
                ViewThatFits(in: .horizontal) {
                    Text("\(count) record\(count == 1 ? "" : "s")")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.45))
                        .fixedSize()
                    Color.clear.frame(width: 0, height: 1)
                }
                .layoutPriority(1)
                sortToggle
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            }
            Spacer(minLength: 0)
            ClosePill(title: "Close shelf", action: onClose).fixedSize()
        }
    }

    /// My shelf | YouTube Music library | From friends: the records kept
    /// here, the albums saved in YTM, or what friends sent (remembered).
    private var sourceToggle: some View {
        HStack(spacing: 2) {
            sourceOption("My shelf", symbol: "books.vertical", .mine)
            sourceOption("YouTube Music library", symbol: "music.note.house", .library)
            sourceOption("From friends", symbol: "shippingbox", .friends)
        }
        .padding(3)
        .background(Capsule().fill(.black.opacity(0.3)))
        .padding(.leading, 6)
    }

    private func sourceOption(_ title: String, symbol: String, _ source: ShelfStore.Source) -> some View {
        let on = store.source == source
        return Button { model.show(source) } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 10, weight: .semibold))
                Text(title).font(.system(size: 11.5, weight: .semibold))
            }
            .foregroundStyle(on ? .black : .white.opacity(0.75))
            .padding(.horizontal, 11)
            .frame(height: 24)
            .background(Capsule().fill(on ? .white.opacity(0.85) : .clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
    }

    /// Syncing… / a refresh button.
    @ViewBuilder
    private var libraryStatus: some View {
        if store.libraryStatus == .syncing {
            ProgressView().controlSize(.mini)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
        } else {
            Button { commands.syncLibrary(force: true) } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(.white.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .help("Sync with your YouTube Music library")
            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
        }
    }

    /// A–Z | Recently added: how the records are filed (remembered); the
    /// same segmented capsule as the deck's Deck/Mini/Pill/Notch.
    private var sortToggle: some View {
        HStack(spacing: 2) {
            sortOption("A–Z", .artist)
            sortOption("Recently added", .recent)
        }
        .padding(3)
        .background(Capsule().fill(.black.opacity(0.3)))
        .padding(.leading, 8)
    }

    private func sortOption(_ title: String, _ order: ShelfStore.SortOrder) -> some View {
        let on = store.sortOrder == order
        return Button {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { store.sortOrder = order }
        } label: {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(on ? .black : .white.opacity(0.75))
                .padding(.horizontal, 11)
                .frame(height: 24)
                .background(Capsule().fill(on ? .white.opacity(0.85) : .clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
    }

    /// The record the pointer rests on, tipped forward in its own slot like
    /// one being flicked through: its foot stays on the shelf, it leans out
    /// on its spine edge and its cover shows at an angle over its
    /// neighbours (toward the side with room).
    @ViewBuilder
    private func tippedRecord(_ cabinet: ShelfCabinet) -> some View {
        if model.pulled == nil, let id = model.tipped,
           let record = store.shown.first(where: { $0.id == id }),
           let slot = model.tippedSlot {
            let reach = slot.height * PulledPeek.reach + 8
            let right = slot.minX + reach <= cabinet.interior.maxX - 4
            // Comes out of its slot and turns as it appears. (Not a
            // .modifier transition: SwiftUI also applied that to the whole
            // stage, tipping it twice.)
            TippingRecord(record: record, slot: slot, opensRight: right)
                .id(id)
                // Solid as it swings out (it starts edge-on, a hairline);
                // it fades only as it goes.
                .transition(.asymmetric(insertion: .identity,
                                        removal: .opacity.animation(.easeIn(duration: 0.12))))
                .zIndex(5) // leaving, it must stay over the cabinet (see pulledOut)
        }
    }

    /// Under the shelf: the hovered record in full (spines cut titles short).
    private var caption: some View {
        let record = store.shown.first { $0.id == model.hovered }
        return Group {
            if let record, model.pulled == nil, record.sealed == true {
                (Text(record.parcelName).font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white.opacity(0.92))
                 + Text("  ·  not opened yet").font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white.opacity(0.6)))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6) // (a friend's name may be long)
            } else if let record, model.pulled == nil {
                (Text(record.title).font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white.opacity(0.92))
                 + Text(record.sender.map { "  ·  from " + $0 } ?? (record.artist.isEmpty ? "" : "  ·  " + record.artist))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white.opacity(0.6))
                 + Text(record.countLabel.map { "  ·  " + $0 } ?? "")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.white.opacity(0.4)))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            } else {
                Text(" ").font(.system(size: 17))
            }
        }
    }

    private var footer: some View {
        Text(model.pulled != nil ? "⏎ to play · esc or click outside to put it back"
             : store.shown.isEmpty ? "esc to close"
             : "rest on a spine to see its cover · click to pull it out · scroll for more · esc to close")
            .foregroundStyle(.white.opacity(0.32))
            .font(.system(size: 10, weight: .medium))
            .kerning(0.4)
    }

    @ViewBuilder
    private func emptyMessage(_ height: CGFloat) -> some View {
        switch store.source {
        case .library: libraryEmptyMessage
        case .friends: friendsEmptyMessage(height)
        case .mine: mineEmptyMessage
        }
    }

    private func friendsEmptyMessage(_ height: CGFloat) -> some View {
        VStack(spacing: 10) {
            GiftSleeve(saying: "Nothing in the post yet", size: min(height * 0.56, 210))
                .shadow(color: .black.opacity(0.4), radius: 14, y: 8)
                .rotationEffect(.degrees(-2))
                .padding(.bottom, 16)
            Text("When a friend sends you a record, it's kept here by itself, with their note. To send one, pull a record off your shelf and press Send to a Friend.")
                .font(.system(size: 13.5))
                .foregroundStyle(.white.opacity(0.42))
                .multilineTextAlignment(.center)
        }
    }

    private var libraryEmptyMessage: some View {
        let (title, detail): (String, String) = switch store.libraryStatus {
        case .syncing: ("Bringing in your library…", "Reading the albums saved in your YouTube Music library.")
        case .signedOut: ("Not signed in to YouTube Music.",
                          "Sign in (‹ YouTube Music, top left) and the albums saved in your library show up here.")
        case .failed: ("Couldn't read your YouTube Music library.", "Try ↻ again in a moment.")
        case .idle: ("No saved albums yet.",
                     "Albums you save to your library in YouTube Music show up here.")
        }
        return VStack(spacing: 10) {
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
            Text(detail)
                .font(.system(size: 13.5))
                .foregroundStyle(.white.opacity(0.42))
                .multilineTextAlignment(.center)
        }
    }

    private var mineEmptyMessage: some View {
        VStack(spacing: 10) {
            Text("Your shelf is empty.")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
            Text("Click the little record next to the song's name in the bar below, or right-click a record in the crate, to keep it here.")
                .font(.system(size: 13.5))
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
    /// Before a friend's record is deleted.
    private(set) var isAsking = false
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
        // A parcel isn't opened by looking at it.
        guard ShelfStore.shared.shown.first(where: { $0.id == id })?.sealed != true else { tipTask?.cancel(); return }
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
    /// A record is being pressed over the shelf: the keys are for that.
    @ObservationIgnored var isCovered: () -> Bool = { false }
    /// A friend's record that's still sealed comes in the post again.
    @ObservationIgnored var openParcel: (ShelfRecord) -> Void = { _ in }
    @ObservationIgnored private var pullTask: Task<Void, Never>?

    init(commands: PlayerController, initialPull: String?, onClose: @escaping () -> Void) {
        self.commands = commands
        self.onClose = onClose
        if let initialPull, let record = ShelfStore.shared.shown.first(where: { $0.id == initialPull }) {
            pulled = record
            vinylOut = true
        }
        // Debug snapshots: a spine hovered, by title.
        if let title = ProcessInfo.processInfo.environment["VINYL33_SNAPSHOT_SHELF_HOVER"],
           let id = ShelfStore.shared.shown.first(where: { $0.title == title })?.id {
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

    /// Its songs couldn't be fetched (an album pulled out).
    var tracksFailed = false
    @ObservationIgnored private var tracksTask: Task<Void, Never>?

    /// Show the other shelf (the record in your hands goes back first).
    func show(_ source: ShelfStore.Source) {
        let store = ShelfStore.shared
        guard store.source != source else { return }
        if pulled != nil { pulled = nil; vinylOut = false }
        isAsking = false
        tipTask?.cancel()
        hovered = nil
        tipped = nil
        withAnimation(.easeInOut(duration: 0.3)) { store.source = source }
        scroll.scrollTo(edge: .leading)
        if source == .library { commands.syncLibrary() }
    }

    /// Why it can't be sent to a friend (nil: it can).
    func songsMissing(from record: ShelfRecord) -> String? {
        if !record.songs.isEmpty { return nil }
        return tracksFailed ? "Its songs couldn't be loaded, so it can't be sent. Put it back and pull it out to try again."
            : record.kind == .album ? "Getting its songs first…" : "There are no songs on it to send"
    }

    /// An album's songs, the first time it comes out.
    private func loadTracks(_ record: ShelfRecord, then play: Int? = nil) {
        tracksFailed = false
        tracksTask?.cancel()
        tracksTask = Task { [weak self] in
            let full = await ShelfStore.shared.withTracks(record)
            guard let self, !Task.isCancelled, self.pulled?.id == record.id else { return }
            guard let full, !full.songs.isEmpty else { self.tracksFailed = true; return }
            self.pulled = full
            if let play { self.play(track: play) }
        }
    }

    /// Clicked in the row.
    func pick(_ record: ShelfRecord) {
        if record.sealed == true { openParcel(record) } else { pull(record) }
    }

    func pull(_ record: ShelfRecord) {
        guard pulled == nil else { return }
        if record.kind == .album, record.songs.isEmpty || (record.fromLibrary == true && !record.songsCurrent) { loadTracks(record) }
        tipTask?.cancel()
        hovered = nil
        tipped = nil
        pullSlot = slotFrames[record.id]
        discarding = false
        isAsking = false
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
        if record.kind == .album, record.songs.isEmpty {
            loadTracks(record, then: track) // plays once its songs are in
            return
        }
        commands.playFromShelf(record, track: track)
        onClose()
    }

    func askFirst() { withAnimation(.easeInOut(duration: 0.2)) { isAsking = true } }
    func stopAsking() { withAnimation(.easeInOut(duration: 0.2)) { isAsking = false } }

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
        guard let window = event.window, window.isVisible, !(window is NSPanel), !isCovered() else {
            return false
        }
        switch event.type {
        case .keyDown:
            switch event.keyCode {
            case 53: // esc
                if isAsking { stopAsking() } else if pulled != nil { putBack() } else { onClose() }
                return true
            case 36, 76: // return / enter
                guard pulled != nil else { return false }
                if !isAsking { play() }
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

/// A frosted glass case, like the app's other panels: a soft lit panel
/// behind the records and a glass ledge they stand on.
private struct CabinetView: View {
    let cabinet: ShelfCabinet

    var body: some View {
        let inner = cabinet.interior
        let top = cabinet.ceiling - ShelfCabinet.plank
        let panel = CGRect(x: inner.minX - ShelfCabinet.side, y: top,
                           width: inner.width + 2 * ShelfCabinet.side,
                           height: cabinet.spineBase + ShelfCabinet.board - top)
        ZStack {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(LinearGradient(colors: [.white.opacity(0.07), .white.opacity(0.025)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.04)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 1))
                .shadow(color: .black.opacity(0.35), radius: 30, y: 16)
                .frame(width: panel.width, height: panel.height)
                .position(x: panel.midX, y: panel.midY)

            // The ledge: a strip of glass, its front edge catching the light.
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.08)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .top) {
                    Rectangle().fill(.white.opacity(0.45)).frame(height: 1)
                }
                .shadow(color: .black.opacity(0.4), radius: 10, y: 8)
                .frame(width: inner.width + 12, height: 7)
                .position(x: inner.midX, y: cabinet.spineBase + 3.5)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Spines and dividers

private extension ShelfRecord {
    /// What's known of one before it's opened.
    var parcelName: String { "A parcel" + (sender.map { " from " + $0 } ?? " for you") }
}

/// A friend's record not opened yet: its mailer, standing in the row.
private struct ParcelView: View {
    let card: GiftCard
    let height: CGFloat

    var body: some View {
        SealedMailer(card: card, side: (height * 0.52).rounded())
            .shadow(color: .black.opacity(0.35), radius: 5, y: 2)
            .padding(.leading, 5)
            .padding(.trailing, 10) // (its tab sticks out)
            .frame(height: height, alignment: .bottom)
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
    }
}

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
        // A little uneven, like real sleeves; home-made ones more.
        let uneven: [CGFloat] = record.gift == nil ? [0, 1, 2, 3] : [3, 0, 11, 4, 0, 15, 6]
        let tall = height - uneven[record.seed % uneven.count]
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
        .frame(height: record.gift == nil ? tall : height, alignment: .bottom) // (a shorter one still stands on the shelf)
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
            if let face = record.face {
                GiftSpine(face: face, seed: record.seed, width: width, height: height)
            } else if mixtape {
                Color(white: 0.88)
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
            if record.gift == nil { lettering(ink: ink, fontSize: fontSize, width: width, height: height) }
            // Edge wear.
            Rectangle().stroke(.white.opacity(color.isLight ? 0.18 : 0.07), lineWidth: 0.6)
        }
        .clipShape(RoundedRectangle(cornerRadius: 1.5))
    }

    /// Reads top to bottom, as spines do.
    private func lettering(ink: Color, fontSize: CGFloat, width: CGFloat, height: CGFloat) -> some View {
        // Short spines leave the artist a little more room.
        let room = height * (height < 280 ? 0.5 : 0.58)
        return HStack(spacing: fontSize * 0.8) {
            Text(record.title)
                .font(record.kind == .mixtape
                      ? .system(size: fontSize, weight: .semibold).italic()
                      : .system(size: fontSize, weight: .bold))
                .lineLimit(1)
                .frame(maxWidth: room, alignment: .leading)
                .layoutPriority(1)
            if !spineByline.isEmpty {
                // In full, cut short with room to read, or not at all (the
                // hover tile has it in full).
                let small = Font.system(size: max(fontSize * 0.68, 8.5), weight: .semibold)
                let artist = Text(spineByline).font(small).kerning(0.9)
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
        if record.kind == .mixtape { return "MIXTAPE · \(record.songs.count)" }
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

/// A friend's record spine-out: its card, its name down it in marker and who
/// sent it at the foot.
private struct GiftSpine: View {
    let face: GiftFace
    let seed: Int
    let width: CGFloat
    let height: CGFloat
    @Environment(\.displayScale) private var scale

    var body: some View {
        // (To half a percent: a shelf being resized needn't ink them all again.)
        let thick = (width / height * 200).rounded() / 200
        ZStack {
            // Another part of the card for each.
            GiftCardStock(shade: face.shade)
                .frame(width: height * 1.1, height: height * 1.1)
                .offset(x: CGFloat(seed % 9 - 4) / 12 * height)
                .frame(width: width, height: height)
                .clipped()
                .brightness(-Double(seed % 5) * 0.022) // (some have stood in the light longer)
            InkView(.spine(face.title, from: face.card.from, thick: thick), side: height, pixels: height * scale)
                .frame(width: height, height: width, alignment: .topLeading)
                .rotationEffect(.degrees(90))
                .frame(width: width, height: height)
        }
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

/// A divider seen edge-on between the records: a thin pane of glass, its
/// index tab sticking up above them with the letter.
private struct LetterDivider: View {
    let letter: String
    let height: CGFloat

    static let tab: CGFloat = 22

    var body: some View {
        RoundedRectangle(cornerRadius: 1)
            .fill(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.1)],
                                 startPoint: .top, endPoint: .bottom))
            .frame(width: 3, height: height + Self.tab - 4)
            .overlay(alignment: .top) {
                Text(letter)
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.black.opacity(0.8))
                    .frame(width: 19, height: Self.tab - 2)
                    .background(
                        UnevenRoundedRectangle(topLeadingRadius: 6, topTrailingRadius: 6)
                            .fill(.white.opacity(0.82))
                            .shadow(color: .black.opacity(0.3), radius: 3, y: 1.5)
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
            Group {
                if let face = record.face {
                    RecordDiscFace(title: "", artist: "", diameter: size * 0.96, written: face)
                } else {
                    VinylDisc(item: item, diameter: size * 0.96)
                }
            }
            .shadow(color: .black.opacity(0.5), radius: 10, x: 4, y: 6)
            .offset(x: vinylOut ? size * RecordFace.vinylSlide : 0)
            .animation(.spring(response: 0.6, dampingFraction: 0.8), value: vinylOut)
            front(item)
                .shadow(color: .black.opacity(0.55), radius: 22, x: -4, y: 14)
        }
        .frame(width: size, height: size)
    }

    @ViewBuilder
    private func front(_ item: QueueItem) -> some View {
        if let face = record.face {
            GiftSleeve(face: face, size: size)
        } else {
            SleeveFront(item: item, size: size)
        }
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
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.35))
                    .frame(width: 20, alignment: .trailing)
                (Text(track.title).foregroundColor(.white.opacity(hovered ? 1 : 0.82))
                 + Text(showArtist && !track.artist.isEmpty ? "  " + track.artist : "")
                    .foregroundColor(.white.opacity(0.4)))
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 6)
                Image(systemName: "play.fill")
                    .font(.system(size: 8))
                    .foregroundStyle(.white.opacity(hovered ? 0.7 : 0))
                Text(track.duration)
                    .font(.system(size: 11).monospacedDigit())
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
        Group {
            if let face = record.face {
                GiftSleeve(face: face, size: side)
            } else {
                SleeveFront(item: record.record, size: side)
            }
        }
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
    let slot: CGRect
    let opensRight: Bool
    @State private var progress = 0.0

    var body: some View {
        PulledPeek(record: record, slot: slot, opensRight: opensRight, progress: progress)
            .onAppear { withAnimation(.easeInOut(duration: 0.55)) { progress = 1 } }
    }
}

/// A record pulled part way out of the row, seen from the front, as you'd
/// pull one out to look at it: first it slides out toward you (its spine
/// growing as it comes nearer), then it turns on its spine edge until its
/// cover nearly faces you, standing in front of the records beside it.
private struct PulledPeek: View, @preconcurrency Animatable {
    let record: ShelfRecord
    let slot: CGRect
    let opensRight: Bool
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    /// Out, how far it's still turned from facing you (degrees): a little.
    static let angle: Double = 30
    /// How much nearer than the row it comes (scale).
    static let forward: CGFloat = 0.08
    /// Eye distance for the turn, in sleeve widths.
    static let eye: CGFloat = 11
    /// How far past its spine edge it reaches, in sleeve heights.
    static var reach: CGFloat {
        let a = angle * .pi / 180
        return cos(a) * eye / (eye - sin(a)) * (1 + forward)
    }

    private static func beat(_ p: Double, _ start: Double, _ end: Double) -> Double {
        let t = min(max((p - start) / (end - start), 0), 1)
        return t * t * (3 - 2 * t)
    }

    var body: some View {
        let slide = Self.beat(progress, 0, 0.45)
        let open = Self.beat(progress, 0.3, 1)
        let side = slot.height
        let grow = 1 + Self.forward * slide
        let hingeX = opensRight ? slot.minX : slot.maxX
        ZStack {
            // The spine, coming out toward you.
            SpineView(record: record, height: slot.height, pulled: false)
                .frame(width: slot.width, height: slot.height, alignment: .bottom)
                .scaleEffect(grow, anchor: .bottom)
                .shadow(color: .black.opacity(0.5 * slide), radius: 8, y: 4)
                .position(x: slot.midX, y: slot.midY)

            // Then its cover comes round from the spine's edge.
            TippedSleeve(record: record, side: side, opensRight: opensRight)
                .frame(width: side, height: side)
                .modifier(Hinged(turn: 90 - (90 - Self.angle) * open, opensRight: opensRight, eye: Self.eye))
                .scaleEffect(grow, anchor: opensRight ? .bottomLeading : .bottomTrailing)
                .shadow(color: .black.opacity(0.55 * open), radius: 16, x: opensRight ? 10 : -10, y: 8)
                .opacity(open > 0.001 ? 1 : 0)
                .position(x: hingeX + (opensRight ? side / 2 : -side / 2), y: slot.maxY - side / 2)
        }
        // Its foot on the ledge (the nearer edge grows a touch).
        .mask(alignment: .top) {
            Rectangle().frame(height: slot.maxY + 7)
        }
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
        let hinge = CGPoint(x: opensRight ? 0 : size.width, y: size.height / 2)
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

/// "Send to a Friend": the shelf's pill, with the mailer's own stamp on it.
private struct SendToFriend: View {
    /// Why it can't be sent just now: it's dimmed, and says so.
    let missing: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                PostageStamp(width: 17).rotationEffect(.degrees(-5))
                Text("Send to a Friend").font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(.white.opacity(0.85))
            .padding(.leading, 11)
            .padding(.trailing, 14)
            .frame(height: 32)
            .background(Capsule().fill(.white.opacity(0.10)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .disabled(missing != nil)
        .opacity(missing == nil ? 1 : 0.45)
        .help(missing ?? "Press it as a one-off record and get a link to send")
    }
}
