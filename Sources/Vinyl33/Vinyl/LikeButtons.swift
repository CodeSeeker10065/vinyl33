import SwiftUI

/// Thumbs up / down for the song playing, right beside its name: plain
/// glyphs in the text's own grey, filled and bright when lit. They drive
/// YouTube Music's own like / dislike, and follow it (a like made in the web
/// player shows here too). Hidden while there's nothing to drive (signed
/// out): the name keeps the room.
struct LikeButtons: View {
    let state: PlayerState
    let commands: PlayerController
    /// Glyph size (the text beside it sets it).
    var size: CGFloat = 11
    /// Each thumb's hit area.
    var width: CGFloat = 20
    var height: CGFloat = 28
    /// Unlit thumbs: the opacity of the text beside them.
    var dim: Double = 0.55

    var body: some View {
        if state.hasTrack, state.likeStatus != .unavailable {
            HStack(spacing: 0) {
                Thumb(symbol: "hand.thumbsup", lit: state.likeStatus == .like,
                      size: size, width: width, height: height, dim: dim,
                      help: state.likeStatus == .like ? "Liked — click to take the like back"
                          : "Like this song on YouTube Music") {
                    commands.toggleLike(.like)
                }
                Thumb(symbol: "hand.thumbsdown", lit: state.likeStatus == .dislike,
                      size: size, width: width, height: height, dim: dim,
                      help: state.likeStatus == .dislike ? "Disliked — click to take it back"
                          : "Dislike this song on YouTube Music (it plays less like it)") {
                    commands.toggleLike(.dislike)
                }
            }
            .fixedSize()
            .transition(.opacity)
        }
    }
}

private struct Thumb: View {
    let symbol: String
    let lit: Bool
    let size: CGFloat
    let width: CGFloat
    let height: CGFloat
    let dim: Double
    let help: String
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: lit ? symbol + ".fill" : symbol)
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(.white.opacity(lit ? 0.9 : hovered ? 0.8 : dim))
                .contentTransition(.symbolEffect(.replace))
                .scaleEffect(hovered ? 1.08 : 1)
                .frame(width: width, height: height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(help)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: hovered)
        .animation(.easeInOut(duration: 0.2), value: lit)
    }
}
