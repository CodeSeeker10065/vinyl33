import SwiftUI

/// The deck's sleeve, turned over with a click: front cover, then the back
/// of the sleeve, spun around its vertical axis like a real LP in hand.
struct FlippingSleeve<Front: View, Back: View>: View {
    @Binding var flipped: Bool
    @ViewBuilder var front: Front
    @ViewBuilder var back: Back

    var body: some View {
        SleeveTurn(angle: flipped ? 180 : 0, front: front, back: back)
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.spring(response: 0.6, dampingFraction: 0.82)) { flipped.toggle() }
            }
            .help("Click to flip the sleeve")
    }
}

/// One frame of the turn. Animatable, so the face shown follows the angle
/// as it animates: the back takes over once the sleeve is past edge-on.
private struct SleeveTurn<Front: View, Back: View>: View, @preconcurrency Animatable {
    var angle: Double
    let front: Front
    let back: Back

    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    var body: some View {
        let backUp = angle > 90
        // At rest the back is drawn flat (no 3D layer): clicks on its tracks
        // land where they look, and snapshots draw it correctly.
        let atRest = abs(angle - 180) < 0.01
        return ZStack {
            front
                .opacity(backUp ? 0 : 1)
                .allowsHitTesting(!backUp)
            back
                .opacity(backUp ? 1 : 0)
                .allowsHitTesting(backUp)
        }
        // Turned around, the back would read mirrored: pre-mirror it.
        .scaleEffect(x: backUp && !atRest ? -1 : 1, y: 1)
        .rotation3DEffect(.degrees(atRest ? 0 : angle), axis: (x: 0, y: 1, z: 0),
                          perspective: 0.35)
    }
}
