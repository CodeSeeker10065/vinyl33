import SwiftUI

/// Shuffle and repeat for the Up next crate's header, hung just left of
/// Close crate (an overlay on it, so nothing in the header moves). They drive YouTube Music's own buttons and follow them (a change made in
/// the web player shows here too). Unlit they're the deck's small round
/// transport buttons; lit they invert, as Lyrics and Up next do when on.
/// Hidden while the player bar has no such button to drive.
struct QueueModeButtons: View {
    let state: PlayerState
    let commands: PlayerController

    var body: some View {
        HStack(spacing: 12) {
            if state.shuffleMode != .unavailable {
                let on = state.shuffleMode == .on
                ModeButton(symbol: "shuffle", lit: on,
                           help: on ? "Shuffle is on — click to play the queue in order"
                                    : "Shuffle what's up next (as YouTube Music's own shuffle)") {
                    commands.toggleShuffle()
                }
            }
            if state.repeatMode != .unavailable {
                ModeButton(symbol: state.repeatMode == .one ? "repeat.1" : "repeat",
                           lit: state.repeatMode != .off, help: repeatHelp) {
                    commands.cycleRepeat()
                }
            }
        }
    }

    private var repeatHelp: String {
        switch state.repeatMode {
        case .all: "Repeating the queue — click to repeat this song only"
        case .one: "Repeating this song — click to turn repeat off"
        default: "Repeat off — click to repeat the queue"
        }
    }
}

/// The deck's small round button (28 pt, 0.08 white, bold glyph), inverted
/// when lit.
private struct ModeButton: View {
    let symbol: String
    let lit: Bool
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(lit ? .black : .white.opacity(0.75))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 28, height: 28)
                .background(Circle().fill(lit ? .white.opacity(0.85) : .white.opacity(0.08)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .animation(.easeInOut(duration: 0.2), value: lit)
        .animation(.easeInOut(duration: 0.2), value: symbol)
    }
}
