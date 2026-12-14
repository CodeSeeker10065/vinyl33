import SwiftUI

/// Like / dislike for the song playing, right beside its name: a tiny hype
/// sticker and a tiny REJECT stamp (see LikeMarks). Unlit they're outlines
/// in the text's own grey; lit, the real thing — amber sticker, inked stamp
/// — and the same mark lands on the sleeve. They drive YouTube Music's own
/// like / dislike, and follow it (a like made in the web player shows here
/// too). Hidden while there's nothing to drive (signed out): the name keeps
/// the room.
struct LikeButtons: View {
    let state: PlayerState
    let commands: PlayerController
    /// The sticker's diameter (the stamp is sized from it).
    var sticker: CGFloat = 15
    /// Each control's hit area.
    var width: CGFloat = 20
    var height: CGFloat = 28
    /// Unlit controls: the opacity of the text beside them.
    var dim: Double = 0.55

    var body: some View {
        if state.hasTrack, state.likeStatus != .unavailable {
            let liked = state.likeStatus == .like
            let disliked = state.likeStatus == .dislike
            HStack(spacing: 0) {
                MarkButton(lit: liked, width: width, height: height,
                           help: liked ? "Liked — click to peel the sticker off (takes the like back)"
                                       : "Like this song on YouTube Music") {
                    // Sticker on (or off): the sleeve's mark animates with it.
                    withAnimation(.linear(duration: 0.5)) { commands.toggleLike(.like) }
                } label: {
                    HypeSticker(diameter: sticker, outline: !liked, tint: dim)
                        .rotationEffect(.degrees(LikeMarkStyle.stickerTilt))
                }
                MarkButton(lit: disliked, width: width, height: height,
                           help: disliked ? "Rejected — click to take the dislike back"
                                          : "Dislike this song on YouTube Music (it plays less like it)") {
                    withAnimation(.linear(duration: 0.36)) { commands.toggleLike(.dislike) }
                } label: {
                    RejectStamp(width: sticker * 1.25, outline: !disliked, tint: dim)
                        .rotationEffect(.degrees(LikeMarkStyle.stampTilt))
                }
            }
            .fixedSize()
            .transition(.opacity)
        }
    }
}

/// One mark control: lifts a touch under the pointer (like the Keep
/// record) and gives a small press when it lights up, as if stamped.
private struct MarkButton<Label: View>: View {
    let lit: Bool
    let width: CGFloat
    let height: CGFloat
    let help: String
    let action: () -> Void
    @ViewBuilder let label: Label

    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            label
                .brightness(!lit && hovered ? 0.25 : 0)
                .scaleEffect(hovered ? 1.08 : 1)
                .phaseAnimator([1.0, 0.8, 1.0], trigger: lit) { view, press in
                    view.scaleEffect(lit ? press : 1)
                } animation: { _ in .spring(response: 0.18, dampingFraction: 0.6) }
                .frame(width: width, height: height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(help)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: hovered)
    }
}
