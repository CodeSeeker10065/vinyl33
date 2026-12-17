import SwiftUI

// A one-off pressing: its sleeve, plain brown card written on by hand, and
// its label. Drawn the same on the pressing screen, out of the parcel, on the
// turntable and on the shelf.

/// The sleeve: what it's called in marker, and under it in pen who it's for,
/// the note and who it's from. (Compared, not redrawn, where the deck turns
/// beside it.)
struct GiftSleeve: View, @preconcurrency Equatable {
    let words: Handwriting.Words
    let shade: Int
    let size: CGFloat
    /// What VoiceOver says of it.
    let spoken: String

    @Environment(\.displayScale) private var scale

    init(face: GiftFace, size: CGFloat) {
        (words, shade, spoken, self.size) = (face.words, face.shade, face.spoken, size)
    }

    /// One that only says something: no record's.
    init(saying title: String, size: CGFloat) {
        (words, shade, spoken, self.size) = (.init(title: title, bare: true), 1, title, size)
    }

    static func == (a: GiftSleeve, b: GiftSleeve) -> Bool { a.words == b.words && a.shade == b.shade && a.size == b.size && a.spoken == b.spoken }

    var body: some View {
        ZStack(alignment: .topLeading) {
            GiftCardStock(shade: shade).frame(width: size, height: size)
            InkView(.sleeve(words), side: size, pixels: size * scale)
        }
        .frame(width: size, height: size, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: size * Self.corner))
        .compositingGroup() // (a shadow is the whole sleeve's)
        .accessibilityElement()
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isStaticText)
    }

    static let corner = 0.0045
}

/// The card it's made of: one picture, in this record's shade.
struct GiftCardStock: View {
    let shade: Int

    var body: some View {
        let shade = Handwriting.shades[shade % Handwriting.shades.count]
        let tint = Color(red: shade.red, green: shade.green, blue: shade.blue)
        if let card = GiftPictures.card {
            Image(decorative: card, scale: 1).resizable().interpolation(.high).colorMultiply(tint)
        } else {
            Color(red: 0.78, green: 0.63, blue: 0.47).colorMultiply(tint)
        }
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
        let size = GiftFaces.shared.size(face.title, 900, fitting: box, upTo: title, spacing: -0.17,
                                          whole: face.title.unicodeScalars.count > Handwriting.Title.long)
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
                    if face.card.to.unicodeScalars.count > Handwriting.Names.short {
                        // (On a few lines, not small on one.)
                        Text(to)
                            .font(.gift(GiftFaces.shared.size(to, 600, fitting: CGSize(width: d * 0.66, height: d * 0.145), upTo: small, least: small * 0.3, whole: true), 600))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(width: d * 0.68)
                    } else {
                        Text(to).font(.gift(GiftFaces.shared.size(to, 600, fitting: d * 0.66, upTo: small), 600)).lineLimit(1)
                    }
                }
                Text(face.count).font(.gift(small, 600)).lineLimit(1)
            }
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
