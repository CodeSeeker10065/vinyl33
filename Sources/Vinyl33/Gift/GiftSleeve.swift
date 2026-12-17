import SwiftUI

// A one-off pressing: its sleeve and its label, black on orange, its name as
// big as the sleeve. Drawn the same on the pressing screen, out of the
// parcel, on the turntable and on the shelf.

/// The sleeve: who it's from and for along the top, and its name over all
/// the rest. (Compared, not redrawn, where the deck turns beside it.)
struct GiftSleeve: View, @preconcurrency Equatable {
    let face: GiftFace
    let size: CGFloat
    /// The top line begins this far in: clear of the window's own buttons.
    var clear: CGFloat = 0

    /// How far down its name begins.
    static let top = 0.085

    var body: some View {
        ZStack(alignment: .topLeading) {
            GiftInk.orange
            printed
                .padding(.leading, max(size * 0.03, clear))
                .padding(.trailing, size * 0.03)
                .frame(width: size, height: size * 0.033)
                .offset(y: size * 0.031)
            BigWordsView(face.title, width: size, height: size * (1 - Self.top))
                .offset(y: size * Self.top)
        }
        .foregroundStyle(GiftInk.black)
        .frame(width: size, height: size, alignment: .topLeading)
        .clipped()
        .compositingGroup() // (a shadow is the whole sleeve's, not each letter's)
    }

    private var printed: some View {
        let words = size * 0.033
        let room = size * 0.97 - max(size * 0.03, clear) - words * 8
        let names = GiftFaces.shared.size(face.names, 700, fitting: room, upTo: words)
        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(face.names).font(.gift(names, 700))
            Spacer(minLength: 0)
            Text(face.count).font(.gift(words, 700))
            Spacer(minLength: 0)
            Text("33⅓").font(.gift(words, 700))
        }
        .lineLimit(1)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The label in the middle of the record: what it's called, who it's for and
/// how much is on it. (Compared, not redrawn, as the deck turns it 30 times a
/// second.)
struct GiftLabel: View, @preconcurrency Equatable {
    let face: GiftFace
    let diameter: CGFloat

    var body: some View {
        let d = diameter, title = d * 0.14
        let box = CGSize(width: d * 0.72, height: d * 0.31)
        let size = GiftFaces.shared.size(face.title, 900, fitting: box, upTo: title, spacing: -0.17)
        let small = d * 0.085
        ZStack {
            Circle().fill(GiftInk.orange)
            Text(face.title)
                .font(.gift(size, 900))
                .lineSpacing(-size * 0.17)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: box.width, height: box.height, alignment: .bottom)
                .offset(y: d * (0.12 + 0.155 - 0.5))
            VStack(spacing: 0) {
                if !face.card.to.isEmpty {
                    let to = "for " + face.card.to
                    Text(to).font(.gift(GiftFaces.shared.size(to, 600, fitting: d * 0.66, upTo: small), 600))
                }
                Text(face.count).font(.gift(small, 600))
            }
            .lineLimit(1)
            .frame(width: d * 0.74, height: d * 0.24, alignment: .top)
            .offset(y: d * (0.6 + 0.12 - 0.5))
        }
        .foregroundStyle(GiftInk.black)
        .frame(width: d, height: d)
    }
}

/// The one button of a friend's record: a plain block of colour.
struct GiftButton: View {
    let title: String
    let width: CGFloat?
    let height: CGFloat
    var look = Look.orange
    let action: () -> Void

    enum Look { case orange, white, black }

    @State private var hovered = false
    @FocusState private var focused: Bool

    var body: some View {
        let words = height * 0.43
        let size = width.map { GiftFaces.shared.size(title, 900, fitting: $0 * 0.92, upTo: words) } ?? words
        Button(action: action) {
            Text(title)
                .font(.gift(size, 900))
                .foregroundStyle(look == .black ? .white : GiftInk.black)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, width == nil ? height * 0.6 : 0)
                .frame(width: width, height: height)
                .background(look == .orange ? GiftInk.orange : look == .white ? .white : GiftInk.black)
                .brightness(hovered ? 0.06 : 0)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .focused($focused)
        .overlay {
            // The keyboard's here.
            if focused { Rectangle().strokeBorder(look == .black ? GiftInk.black : .white, lineWidth: 3).padding(-6) }
        }
        .onHover { hovered = $0 }
    }
}
