import SwiftUI

/// Mini player: a small floating window — sleeve with the record sliding out,
/// title, seekable progress and transport, plus an optional lyrics drawer
/// (karaoke when synced lines exist, scrolling text otherwise).
struct MiniPlayerView: View {
    let state: PlayerState
    let commands: PlayerController
    let modes: DisplayModeController

    @State private var spin = SpinModel()

    static let cornerRadius: CGFloat = 18

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
            content(now: context.date)
                .onChange(of: context.date) { _, now in
                    spin.tick(now, playing: state.isPlaying)
                }
        }
        .preferredColorScheme(.dark)
    }

    private func content(now: Date) -> some View {
        VStack(spacing: 0) {
            header(now: now)
                .frame(height: DisplayModeController.miniCompactHeight)
            if modes.miniShowsLyrics {
                Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
                    .padding(.horizontal, 16)
                MiniLyrics(state: state, modes: modes, now: now)
                    .frame(maxHeight: .infinity)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius))
    }

    private func header(now: Date) -> some View {
        let fraction = state.duration > 0
            ? min(max(state.currentPosition(at: now) / state.duration, 0), 1) : 0

        return VStack(spacing: 12) {
            HStack(spacing: 12) {
                SleeveWithRecord(artwork: state.artwork, angle: spin.angle, size: 84,
                                 title: state.title, like: state.likeStatus)
                    .allowsHitTesting(false)
                VStack(alignment: .leading, spacing: 3) {
                    Text(state.hasTrack ? state.title : "Vinyl 33⅓")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .allowsHitTesting(false)
                    // The thumbs at the end of the artist's line, in its grey;
                    // the line keeps its height.
                    HStack(spacing: 4) {
                        Text(state.hasTrack ? state.artist : "nothing on the platter")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.55))
                            .lineLimit(1)
                            .allowsHitTesting(false)
                        Spacer(minLength: 0)
                        LikeButtons(state: state, commands: commands, sticker: 13,
                                    width: 20, height: 15)
                            .padding(.trailing, -2) // stamp flush with the bar's end
                    }
                    Spacer(minLength: 4)
                    if state.duration > 0 {
                        SeekBar(fraction: fraction) { commands.seek(to: $0 * state.duration) }
                        HStack {
                            Text(clockString(fraction * state.duration))
                            Spacer()
                            Text(clockString(state.duration))
                        }
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.45))
                        .allowsHitTesting(false)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 84)

            HStack(spacing: 8) {
                IconButton(symbol: "backward.fill", size: 10, diameter: 28) { commands.previous() }
                IconButton(symbol: state.isPlaying ? "pause.fill" : "play.fill",
                           size: 13, diameter: 34, prominent: true) { commands.playPause() }
                IconButton(symbol: "forward.fill", size: 10, diameter: 28) { commands.next() }
                Spacer(minLength: 4)
                IconButton(symbol: "text.quote", size: 10, diameter: 26,
                           active: modes.miniShowsLyrics,
                           help: modes.miniShowsLyrics ? "Hide lyrics" : "Show lyrics") {
                    modes.setMiniLyrics(!modes.miniShowsLyrics)
                }
                ModeSwitcher(current: .mini, diameter: 24) { modes.switchTo($0) }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 14)
    }
}

private struct MiniLyrics: View {
    let state: PlayerState
    let modes: DisplayModeController
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("LYRICS")
                    .font(.system(size: 9, weight: .heavy, design: .monospaced))
                    .kerning(2)
                    .foregroundStyle(.white.opacity(0.5))
                Button {
                    modes.setSyncedLyrics(!state.syncedLyricsPreferred)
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
                        .lineLimit(1)
                }
            }
            .padding(.top, 10)

            lyricsBody(for: state.lyricsStatus)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    @ViewBuilder private func lyricsBody(for status: PlayerState.LyricsStatus) -> some View {
        switch status {
        case .loaded where !state.currentSyncedLines.isEmpty:
            karaoke
        case .loaded:
            ScrollView(showsIndicators: false) {
                Text(state.lyricsText)
                    .font(.system(size: 13, weight: .medium, design: .serif))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineSpacing(5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 12)
            }
            .mask(fade)
        case .loading:
            message("reading the liner notes…", spinner: true)
        case .unavailable:
            message("No lyrics for this record.")
        case .idle:
            message(state.hasTrack ? "Waiting for the music…" : "Drop a record first.")
        }
    }

    private var karaoke: some View {
        let lines = state.currentSyncedLines
        let current = state.currentLyricIndex(at: now) ?? -1

        return ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                        Text(line.text.isEmpty ? "♪" : line.text)
                            .font(.system(size: index == current ? 16 : 13.5,
                                          weight: index == current ? .bold : .medium,
                                          design: .serif))
                            .foregroundStyle(index == current ? .white : .white.opacity(0.35))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(index)
                    }
                }
                .padding(.vertical, 110) // room to centre the first/last lines
            }
            .mask(fade)
            .onAppear {
                if current >= 0 { proxy.scrollTo(current, anchor: .center) }
            }
            .onChange(of: current) { _, index in
                guard index >= 0 else { return }
                withAnimation(.easeInOut(duration: 0.35)) {
                    proxy.scrollTo(index, anchor: .center)
                }
            }
        }
    }

    private var fade: some View {
        LinearGradient(stops: [.init(color: .clear, location: 0),
                               .init(color: .black, location: 0.12),
                               .init(color: .black, location: 0.88),
                               .init(color: .clear, location: 1)],
                       startPoint: .top, endPoint: .bottom)
    }

    private func message(_ text: String, spinner: Bool = false) -> some View {
        VStack(spacing: 8) {
            if spinner { ProgressView().controlSize(.small) }
            Text(text)
                .font(.system(size: 12, design: .serif))
                .foregroundStyle(.white.opacity(0.4))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
    }
}
