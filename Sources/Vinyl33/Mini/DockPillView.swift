import SwiftUI

/// Dock pill: a long capsule that floats over everything. A spinning record
/// (album art on the label, progress ring around it), the title, and — when
/// the lyrics are timed — the line being sung right now, karaoke-style.
struct DockPillView: View {
    let state: PlayerState
    let commands: PlayerController
    let modes: DisplayModeController

    @State private var spin = SpinModel()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
            pill(now: context.date)
                .onChange(of: context.date) { _, now in
                    spin.tick(now, playing: state.isPlaying)
                }
        }
        .preferredColorScheme(.dark)
    }

    private func pill(now: Date) -> some View {
        HStack(spacing: 12) {
            disc(now: now)
            // From the song's name to its first line, and back, with a fade.
            ZStack(alignment: .leading) { info(now: now) }
                .animation(.easeInOut(duration: 0.6), value: state.currentLyricIndex(at: now) == nil)
                .allowsHitTesting(false)
            Spacer(minLength: 4)
            HStack(spacing: 6) {
                IconButton(symbol: "backward.fill", size: 9, diameter: 24) { commands.previous() }
                IconButton(symbol: state.isPlaying ? "pause.fill" : "play.fill",
                           size: 12, diameter: 32, prominent: true) { commands.playPause() }
                IconButton(symbol: "forward.fill", size: 9, diameter: 24) { commands.next() }
                Rectangle().fill(.white.opacity(0.12)).frame(width: 1, height: 22)
                    .padding(.horizontal, 2)
                ModeSwitcher(current: .pill, diameter: 22) { modes.switchTo($0) }
            }
        }
        .padding(.leading, 7)
        .padding(.trailing, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(Capsule())
    }

    private func disc(now: Date) -> some View {
        let fraction = state.duration > 0
            ? min(max(state.currentPosition(at: now) / state.duration, 0), 1) : 0
        return ZStack {
            Circle().stroke(.white.opacity(0.12), lineWidth: 2)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
            MiniRecord(artwork: state.artwork, angle: spin.angle, diameter: 38,
                       title: state.title)
        }
        .frame(width: 46, height: 46)
        .allowsHitTesting(false)
    }

    @ViewBuilder private func info(now: Date) -> some View {
        let lines = state.currentSyncedLines
        let index = state.currentLyricIndex(at: now)

        if !state.hasTrack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Vinyl 33⅓")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                Text("nothing on the platter")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.5))
            }
            .transition(.inTurn(0.6))
        } else if let index {
            // Karaoke: track name small on top, the current line under it.
            let text = lines[index].text
            VStack(alignment: .leading, spacing: 2) {
                Text("\(state.title) · \(state.artist)")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
                ZStack(alignment: .leading) {
                    Text(text.isEmpty ? "♪" : text)
                        .font(.system(size: 14, weight: .semibold, design: .serif))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .id(index)
                        .transition(.asymmetric(
                            insertion: .move(edge: .bottom).combined(with: .opacity),
                            removal: .move(edge: .top).combined(with: .opacity)))
                }
                .frame(height: 19, alignment: .leading)
                .clipped()
                .animation(.easeOut(duration: 0.3), value: index)
            }
            .transition(.inTurn(0.6))
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text(state.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(state.artist)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
            .transition(.inTurn(0.6))
        }
    }
}
