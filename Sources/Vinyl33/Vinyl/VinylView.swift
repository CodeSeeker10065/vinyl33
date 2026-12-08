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

    var initialShowLyrics = false // snapshot/debug hook

    @State private var spin = SpinModel()
    @State private var dragFraction: Double?
    @State private var showLyrics = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
            content(now: context.date)
                .onChange(of: context.date) { _, now in
                    spin.tick(now, playing: state.isPlaying)
                }
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .onAppear {
            if initialShowLyrics { showLyrics = true }
        }
        .onChange(of: showLyrics) { _, on in
            commands.setLyricsEnabled(on)
        }
    }

    private func content(now: Date) -> some View {
        GeometryReader { geo in
            // The bottom bar lives in a safeAreaInset below this stage, so
            // geo already excludes it — stage content can never cover it.
            let stageHeight = geo.size.height
            let sleeveSize = min(stageHeight * 0.80, geo.size.width * 0.44)
            let sleeveCenter = CGPoint(x: geo.size.width * 0.29, y: stageHeight * 0.54)
            let discDiameter = sleeveSize * 1.02
            // Record overlaps the sleeve's right edge by ~16% of its width.
            let discCenter = CGPoint(x: sleeveCenter.x + sleeveSize / 2 + discDiameter * 0.34,
                                     y: sleeveCenter.y)
            let pivot = CGPoint(
                x: min(discCenter.x + discDiameter * 0.60, geo.size.width - 40),
                y: max(sleeveCenter.y - discDiameter * 0.66, 40)
            )

            ZStack {
                BackgroundView(artwork: state.artwork)

                if showLyrics {
                    LyricsPanel(state: state, commands: commands, size: sleeveSize, now: now)
                        .position(sleeveCenter)
                        .transition(.opacity)
                } else {
                    AlbumSleeve(artwork: state.artwork, size: sleeveSize)
                        .position(sleeveCenter)
                        .transition(.opacity)
                }

                RecordView(state: state, angle: spin.angle, diameter: discDiameter)
                    .position(discCenter)

                TonearmView(state: state, now: now,
                            discCenter: discCenter, discRadius: discDiameter / 2,
                            pivot: pivot, dragFraction: $dragFraction,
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

                // Window-level controls, clear of the traffic lights and the
                // tonearm pivot (top-right).
                VStack {
                    TopBar(onBrowse: onBrowse, onChangeMode: onChangeMode)
                    Spacer()
                }
            }
            .coordinateSpace(name: "stage")
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BottomBar(state: state, history: history, commands: commands,
                      now: now, dragFraction: dragFraction,
                      showLyrics: $showLyrics, onBrowse: onBrowse)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 88)
                .background(Color.black.opacity(0.35))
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

private struct BackgroundView: View {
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

    var body: some View {
        Group {
            if let artwork {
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
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(.white.opacity(0.10), lineWidth: 1)
        )
        .rotationEffect(.degrees(-3.5))
        .shadow(color: .black.opacity(0.55), radius: 26, x: -6, y: 14)
    }
}

// MARK: - Lyrics panel (shown in the sleeve's spot)

private struct LyricsPanel: View {
    let state: PlayerState
    let commands: PlayerController
    let size: CGFloat
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("LYRICS")
                    .font(.system(size: 11, weight: .heavy, design: .monospaced))
                    .kerning(2.5)
                    .foregroundStyle(.white.opacity(0.55))
                Button {
                    commands.setSyncedLyricsEnabled(!state.syncedLyricsPreferred)
                } label: {
                    Text("SYNC")
                        .font(.system(size: 8, weight: .heavy, design: .monospaced))
                        .kerning(1.2)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(state.syncedLyricsPreferred
                            ? .white.opacity(0.85) : .white.opacity(0.08)))
                        .foregroundStyle(state.syncedLyricsPreferred
                            ? .black : .white.opacity(0.55))
                }
                .buttonStyle(.plain)
                .help("Time-synced lyrics via LRCLIB (sends title, artist and duration to lrclib.net; one lookup per song)")
                Spacer()
                if !state.lyricsSource.isEmpty {
                    Text(state.lyricsSource)
                        .font(.system(size: 9))
                        .foregroundStyle(.white.opacity(0.3))
                }
            }

            switch state.lyricsStatus {
            case .loaded:
                if state.lyricsLines.isEmpty {
                    ScrollView(showsIndicators: false) {
                        Text(state.lyricsText)
                            .font(.system(size: size * 0.032, weight: .medium, design: .serif))
                            .foregroundStyle(.white.opacity(0.85))
                            .lineSpacing(size * 0.016)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.bottom, 20)
                    }
                } else {
                    karaoke
                }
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

    /// Synced mode: highlighted current line, auto-scrolled to center.
    private var karaoke: some View {
        let position = state.currentPosition(at: now) + 0.25 // slight lead
        let currentIndex = state.lyricsLines.lastIndex { $0.time <= position } ?? -1

        return ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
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
            .onAppear {
                if currentIndex >= 0 { proxy.scrollTo(currentIndex, anchor: .center) }
            }
            .onChange(of: currentIndex) { _, index in
                guard index >= 0 else { return }
                withAnimation(.easeInOut(duration: 0.35)) {
                    proxy.scrollTo(index, anchor: .center)
                }
            }
        }
    }
}

// MARK: - Record

private struct RecordView: View {
    let state: PlayerState
    let angle: Double
    let diameter: CGFloat

    private var labelColor: Color { Color(red: 0.14, green: 0.08, blue: 0.07) }
    private var accent: Color { Color(red: 0.98, green: 0.72, blue: 0.55) }

    var body: some View {
        ZStack {
            // Spinning disc + label (the label text rotates with the record,
            // like the real thing — readable when paused).
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [Color(white: 0.15), Color(white: 0.045)],
                                         center: .center,
                                         startRadius: 0, endRadius: diameter / 2))
                ForEach(0..<10, id: \.self) { i in
                    Circle()
                        .stroke(Color.white.opacity(i % 3 == 0 ? 0.065 : 0.035),
                                lineWidth: 0.8)
                        .frame(width: diameter * (0.40 + 0.058 * CGFloat(i)),
                               height: diameter * (0.40 + 0.058 * CGFloat(i)))
                }
                label
            }
            .rotationEffect(.degrees(angle))

            // Static sheen over the spinning surface
            AngularGradient(
                gradient: Gradient(stops: [
                    .init(color: .clear, location: 0.00),
                    .init(color: .white.opacity(0.09), location: 0.05),
                    .init(color: .clear, location: 0.12),
                    .init(color: .clear, location: 0.49),
                    .init(color: .white.opacity(0.06), location: 0.55),
                    .init(color: .clear, location: 0.62),
                ]),
                center: .center, angle: .degrees(-35))
                .clipShape(Circle())
                .allowsHitTesting(false)

            // Spindle
            Circle()
                .fill(Color.black.opacity(0.9))
                .frame(width: diameter * 0.035, height: diameter * 0.035)
            Circle()
                .fill(LinearGradient(colors: [Color(white: 0.85), Color(white: 0.5)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: diameter * 0.016, height: diameter * 0.016)
        }
        .frame(width: diameter, height: diameter)
        .shadow(color: .black.opacity(0.5), radius: 20, x: 4, y: 12)
    }

    private var label: some View {
        ZStack {
            Circle().fill(labelColor)
            Circle()
                .stroke(accent.opacity(0.5), lineWidth: 1)
                .padding(diameter * 0.006)

            VStack(spacing: diameter * 0.014) {
                Text(state.hasTrack ? state.title : "VINYL 33⅓")
                    .font(.system(size: diameter * 0.045, weight: .bold, design: .serif))
                    .foregroundStyle(accent)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: diameter * 0.30)
                Text(state.hasTrack ? state.artist : "drop a record")
                    .font(.system(size: diameter * 0.028, design: .serif))
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)
                    .frame(maxWidth: diameter * 0.28)
                Text("· YOUTUBE MUSIC ·")
                    .font(.system(size: diameter * 0.016, weight: .semibold))
                    .kerning(1.5)
                    .foregroundStyle(.white.opacity(0.30))
                    .padding(.top, diameter * 0.012)
            }
        }
        .frame(width: diameter * 0.40, height: diameter * 0.40)
    }
}

// MARK: - Tonearm

private struct TonearmView: View {
    let state: PlayerState
    let now: Date
    let discCenter: CGPoint
    let discRadius: CGFloat
    let pivot: CGPoint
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

    private func arm(length: CGFloat) -> some View {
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
                Spacer()
            }
            .padding(.leading, 84) // clear of the traffic lights

            if let onChangeMode {
                // This view only lives in the full window: Deck is current.
                ModeSwitcher(current: .full, labeled: true, onSelect: onChangeMode)
            }
        }
        .padding(.top, 10)
        .padding(.trailing, 20)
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
    /// Flips to the YouTube Music face (used by search to show results).
    let onBrowse: () -> Void
    @State private var searchText = ""

    var body: some View {
        HStack(spacing: 16) {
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
                        Text("Lyrics")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(showLyrics ? .black : .white.opacity(0.8))
                    .padding(.horizontal, 11)
                    .frame(height: 28)
                    .background(Capsule().fill(showLyrics ? .white.opacity(0.85)
                                                         : .white.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .fixedSize()
                .help(showLyrics ? "Hide lyrics (show the album sleeve)"
                                 : "Show lyrics in place of the album sleeve")
            }

            if state.hasTrack {
                Text("\(state.title) — \(state.artist)")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                    .frame(maxWidth: 190, alignment: .leading)
            }

            // Progress
            if state.duration > 0 {
                let fraction = dragFraction
                    ?? min(state.currentPosition(at: now) / state.duration, 1)
                Text(Self.time(fraction * state.duration))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.45))
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.14))
                        Capsule().fill(.white.opacity(0.7))
                            .frame(width: max(geo.size.width * fraction, 2))
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(maxWidth: 200, maxHeight: 3)
                Text(Self.time(state.duration))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.45))
            }

            Rectangle()
                .fill(.white.opacity(0.10))
                .frame(width: 1, height: 40)

            // Search: leaves the deck and shows YTM's results to pick from
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.35))
                TextField("search…", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.9))
                    .onSubmit {
                        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !query.isEmpty else { return }
                        commands.showSearch(query)
                        searchText = ""
                        onBrowse()
                    }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(.white.opacity(0.07)))
            .frame(width: 180)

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
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(history.entries) { entry in
                            CrateSleeve(entry: entry,
                                        isCurrent: entry.id == state.title + "|" + state.artist) {
                                commands.playFromCrate(entry)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .frame(height: 62)
            }
        }
        .padding(.horizontal, 34)
        .padding(.top, 6)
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

private struct CrateSleeve: View {
    let entry: HistoryEntry
    let isCurrent: Bool
    let action: () -> Void

    @State private var image: NSImage?
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 4).fill(Color(white: 0.14))
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "opticaldisc")
                        .font(.system(size: 16))
                        .foregroundStyle(.white.opacity(0.22))
                }
            }
            .frame(width: 52, height: 52)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(isCurrent ? .white.opacity(0.85) : .white.opacity(0.10),
                            lineWidth: isCurrent ? 1.5 : 1)
            )
            .shadow(color: .black.opacity(0.4), radius: 4, y: 3)
            .scaleEffect(hovering ? 1.08 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("\(entry.title) — \(entry.artist)")
        .task(id: entry.artworkURL) {
            if let url = URL(string: entry.artworkURL), !entry.artworkURL.isEmpty {
                image = await ArtworkLoader.shared.image(for: url)
            }
        }
    }
}
