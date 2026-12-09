import SwiftUI

struct NotchView: View {
    let state: PlayerState
    let model: NotchIslandModel
    let metrics: NotchMetrics
    let commands: PlayerController
    let onSwitch: (DisplayMode) -> Void

    /// Synced lines exist for this track (SYNC on + LRCLIB hit): show the
    /// lyric strip under the collapsed island.
    private var showsLyric: Bool { !state.currentSyncedLines.isEmpty }

    private var islandSize: CGSize {
        metrics.islandSize(expanded: model.isExpanded, hasTrack: state.hasTrack,
                           showsLyric: showsLyric)
    }

    private var islandShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(cornerRadii: RectangleCornerRadii(
            topLeading: 0,
            bottomLeading: model.isExpanded ? 18 : showsLyric ? 13 : 10,
            bottomTrailing: model.isExpanded ? 18 : showsLyric ? 13 : 10,
            topTrailing: 0))
    }

    var body: some View {
        Group {
            if model.isExpanded {
                NotchExpandedView(state: state, metrics: metrics, commands: commands,
                                  onSwitch: onSwitch)
            } else if state.hasTrack {
                NotchCollapsedView(state: state, metrics: metrics, showsLyric: showsLyric)
            } else {
                Color.clear
            }
        }
        .frame(width: islandSize.width, height: islandSize.height)
        .background(islandShape.fill(Color.black))
        .clipShape(islandShape)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: model.isExpanded)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: state.hasTrack)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: showsLyric)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .preferredColorScheme(.dark)
    }
}

/// Collapsed while a track is loaded: a tiny spinning record on the left and
/// audio bars on the right, peeking out either side of the notch — plus,
/// with synced lyrics, the line being sung in a strip under the notch.
private struct NotchCollapsedView: View {
    let state: PlayerState
    let metrics: NotchMetrics
    let showsLyric: Bool
    @State private var spin = SpinModel()

    var body: some View {
        VStack(spacing: 0) {
            topRow
                .frame(height: metrics.notchHeight)
            if showsLyric {
                NotchLyricStrip(state: state, scale: metrics.scale)
                    .frame(height: metrics.lyricStripHeight)
                    .transition(.opacity)
            }
        }
    }

    private var topRow: some View {
        HStack {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !state.isPlaying)) { context in
                MiniRecord(artwork: state.artwork, angle: spin.angle, diameter: 20,
                           title: state.title)
                    .onChange(of: context.date) { _, now in
                        spin.tick(now, playing: state.isPlaying)
                    }
            }
            .frame(width: 20, height: 20)
            Spacer(minLength: 0)
            AudioBarsView(playing: state.isPlaying)
        }
        .padding(.horizontal, 9)
    }
}

/// One karaoke line under the notch: the synced line being sung, rolling
/// up as the song moves on (same feel as the dock pill).
private struct NotchLyricStrip: View {
    let state: PlayerState
    let scale: CGFloat

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            let index = state.currentLyricIndex(at: context.date)
            let text = index.map { state.currentSyncedLines[$0].text } ?? ""
            ZStack {
                Text(text.isEmpty ? "♪" : text)
                    .font(.system(size: 15 * scale, weight: .semibold, design: .serif))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .truncationMode(.tail)
                    .id(index ?? -1)
                    .transition(.asymmetric(
                        insertion: .move(edge: .bottom).combined(with: .opacity),
                        removal: .move(edge: .top).combined(with: .opacity)))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .animation(.easeOut(duration: 0.3), value: index)
        }
        .padding(.horizontal, 14 * scale)
        .padding(.bottom, 4 * scale)
    }
}

private struct NotchExpandedView: View {
    let state: PlayerState
    let metrics: NotchMetrics
    let commands: PlayerController
    let onSwitch: (DisplayMode) -> Void

    var body: some View {
        // Laid out at the default size, then scaled to the picked size.
        let base = metrics.expandedContentBaseSize
        return VStack(spacing: 0) {
            Color.clear.frame(height: metrics.expandedTopInset)
            content
                .padding(.horizontal, 16)
                .padding(.top, metrics.hasNotch ? 4 : 10)
                .padding(.bottom, 10)
                .frame(width: base.width, height: base.height)
                .scaleEffect(metrics.scale, anchor: .topLeading)
                .frame(width: base.width * metrics.scale, height: base.height * metrics.scale,
                       alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var content: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    artwork
                    VStack(alignment: .leading, spacing: 2) {
                        MarqueeText(text: state.hasTrack ? state.title : "Nothing playing")
                        subtitle(now: context.date)
                    }
                    Spacer(minLength: 8)
                    controls
                }
                progress(now: context.date)
            }
        }
    }

    /// The synced lyric line being sung, when there is one; else the artist.
    @ViewBuilder private func subtitle(now: Date) -> some View {
        if let index = state.currentLyricIndex(at: now) {
            let text = state.currentSyncedLines[index].text
            Text(text.isEmpty ? "♪" : text)
                .font(.system(size: 13, weight: .semibold, design: .serif))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(1)
                .id(index)
                .transition(.opacity)
                .animation(.easeOut(duration: 0.25), value: index)
        } else {
            Text(state.hasTrack ? state.artist : "open Vinyl 33⅓ to drop a record")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.65))
                .lineLimit(1)
        }
    }

    private var artwork: some View {
        Group {
            if let artwork = state.artwork {
                Image(nsImage: artwork).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.white.opacity(0.1)
                    Image(systemName: "music.note").foregroundStyle(.white.opacity(0.5))
                }
            }
        }
        .frame(width: 46, height: 46)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .animation(.easeIn(duration: 0.2), value: state.artworkURL)
    }

    private var controls: some View {
        HStack(spacing: 15) {
            Button(action: commands.previous) {
                Image(systemName: "backward.fill").font(.system(size: 13))
            }
            Button(action: commands.playPause) {
                Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 19))
                    .frame(width: 22)
            }
            Button(action: commands.next) {
                Image(systemName: "forward.fill").font(.system(size: 13))
            }
            ModeSwitcher(current: .notch, diameter: 22, onSelect: onSwitch)
                .padding(.leading, 3)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
    }

    private func progress(now: Date) -> some View {
        let position = state.currentPosition(at: now)
        let fraction = state.duration > 0 ? min(position / state.duration, 1) : 0
        return HStack(spacing: 8) {
            Text(clockString(position))
            SeekBar(fraction: fraction) { commands.seek(to: $0 * state.duration) }
            Text("-" + clockString(max(state.duration - position, 0)))
        }
        .font(.system(size: 9))
        .monospacedDigit()
        .foregroundStyle(.white.opacity(0.6))
        .opacity(state.duration > 0 ? 1 : 0.3)
    }
}

struct AudioBarsView: View {
    var playing: Bool
    @State private var pulse = false
    private let peaks: [CGFloat] = [9, 14, 7]

    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(0..<3, id: \.self) { index in
                Capsule()
                    .fill(.white)
                    .frame(width: 2.5, height: playing ? (pulse ? peaks[index] : 4) : 3.5)
            }
        }
        .frame(width: 18, height: 14)
        .opacity(playing ? 1 : 0.5)
        .animation(playing ? .easeInOut(duration: 0.45).repeatForever(autoreverses: true)
                           : .default,
                   value: pulse)
        .onAppear { pulse = true }
    }
}

/// Single-line text that scrolls horizontally when it overflows.
struct MarqueeText: View {
    let text: String
    var font: Font = .system(size: 13, weight: .semibold)

    @State private var textWidth: CGFloat = 0
    @State private var containerWidth: CGFloat = 0
    @State private var offset: CGFloat = 0

    private let gap: CGFloat = 30
    private var shouldScroll: Bool { textWidth > containerWidth + 1 }

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: gap) {
                label
                if shouldScroll { label }
            }
            .offset(x: offset)
            .onAppear {
                containerWidth = geo.size.width
                restart()
            }
            .onChange(of: geo.size.width) { _, width in
                containerWidth = width
                restart()
            }
            .onChange(of: text) { restart() }
            .onChange(of: textWidth) { restart() }
        }
        .frame(height: 16)
        .clipped()
    }

    private var label: some View {
        Text(text)
            .font(font)
            .foregroundStyle(.white)
            .lineLimit(1)
            .fixedSize()
            .background(GeometryReader { geo in
                Color.clear
                    .onAppear { textWidth = geo.size.width }
                    .onChange(of: geo.size.width) { _, width in textWidth = width }
            })
    }

    private func restart() {
        withAnimation(.linear(duration: 0)) { offset = 0 }
        guard shouldScroll else { return }
        let distance = textWidth + gap
        withAnimation(.linear(duration: Double(distance) / 30).delay(1.5)
            .repeatForever(autoreverses: false)) {
            offset = -distance
        }
    }
}
