import SwiftUI

// The parcel a record comes in, orange like its sleeve, whoever it's for
// written right across it, in the pieces it opens into: the front, the flap
// above the tear strip, the strip and its red tab, and the back. All are
// drawn once, into pictures (`MailerView`).

struct MailerCard: View {
    enum Piece {
        /// Everything under the strip, with who it's for and from.
        case front
        /// What's above the strip: it comes away.
        case flap
        /// The strip that's torn off between them.
        case strip
        /// The inside of the back, seen once it's open.
        case back
    }

    let piece: Piece
    let card: GiftCard

    nonisolated static let side: CGFloat = 496
    nonisolated static let strip: (top: CGFloat, height: CGFloat) = (44, 30)
    nonisolated static let tabSize = CGSize(width: 62, height: 42)
    /// The tab's middle, sticking out over the right edge: it's pulled to the left.
    nonisolated static let tabCentre = CGPoint(x: 485, y: 59)

    var body: some View {
        let side = Self.side
        let paper = RoundedRectangle(cornerRadius: 4)
        Group {
            switch piece {
            case .back:
                // White inside, darker up under the edge it opens at.
                Color.white
                    .overlay {
                        LinearGradient(stops: [.init(color: .black.opacity(0.2), location: 0.07), .init(color: .black.opacity(0.03), location: 0.13),
                                               .init(color: .clear, location: 0.2)], startPoint: .top, endPoint: .bottom)
                    }
                    .clipShape(paper)
            case .strip:
                GiftInk.orange
                    .overlay(Color.black.opacity(0.07))
                    .overlay(alignment: .top) { perforation.offset(y: Self.strip.top) }
                    .overlay(alignment: .top) { perforation.offset(y: Self.strip.top + Self.strip.height - 2) }
                    .mask(alignment: .top) {
                        Rectangle().frame(height: Self.strip.height + 6).offset(y: Self.strip.top - 3)
                    }
            case .flap:
                GiftInk.orange.clipShape(paper).clipShape(TornEdge(at: Self.strip.top + 3, keepsTop: true))
            case .front:
                GiftInk.orange
                    .overlay(alignment: .topLeading) { printed }
                    .clipShape(paper)
                    .clipShape(TornEdge(at: Self.strip.top + Self.strip.height - 3, keepsTop: false))
            }
        }
        .frame(width: side, height: side)
    }

    private var perforation: some View {
        Line().stroke(GiftInk.black, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
            .frame(height: 2)
    }

    private var printed: some View {
        let side = Self.side, inset: CGFloat = 16
        let from = card.from.isEmpty ? "" : "from " + card.from
        return ZStack(alignment: .topLeading) {
            HStack(alignment: .firstTextBaseline) {
                Text(from).font(.gift(GiftFaces.shared.size(from, 800, fitting: 290, upTo: 24), 800))
                Spacer()
                Text("Do not bend").font(.gift(24, 800))
            }
            .lineLimit(1)
            .frame(width: side - inset * 2)
            .offset(x: inset, y: 90)
            BigWordsView(card.to.isEmpty ? "You" : card.to, width: side - inset * 2, height: side - 130, most: 2, crop: 0.03, breaks: false)
                .offset(x: inset, y: 130)
        }
        .foregroundStyle(GiftInk.black)
        .frame(width: side, height: side, alignment: .topLeading)
    }

    /// "‹ Pull", the way it goes.
    struct Tab: View {
        var body: some View {
            HStack(spacing: 4) {
                Image(systemName: "chevron.left").font(.system(size: 11, weight: .heavy))
                Text("Pull").font(.gift(15, 800))
            }
            .foregroundStyle(.white)
            .frame(width: MailerCard.tabSize.width, height: MailerCard.tabSize.height)
            .background(RoundedRectangle(cornerRadius: 3).fill(GiftInk.red))
            .shadow(color: .black.opacity(0.35), radius: 5, y: 4)
        }
    }
}

/// The whole mailer, not opened yet, as small as it's wanted: how a sealed
/// one stands on the shelf.
struct SealedMailer: View {
    let card: GiftCard
    let side: CGFloat

    var body: some View {
        let full = MailerCard.side
        ZStack {
            MailerCard(piece: .front, card: card)
            MailerCard(piece: .flap, card: card)
            MailerCard(piece: .strip, card: card)
            MailerCard.Tab().position(MailerCard.tabCentre)
        }
        .frame(width: full, height: full)
        .scaleEffect(side / full)
        .frame(width: side, height: side)
    }
}

/// The strip's other side, as it's seen once it's torn off and doubles back
/// over itself behind the tab: pale, turning away from the light where
/// it folds (at its right), its edges ragged.
struct LooseStrip: View {
    static let size = CGSize(width: 110, height: 36)

    var body: some View {
        LinearGradient(stops: [.init(color: Color(red: 0.93, green: 0.75, blue: 0.6), location: 0),
                               .init(color: Color(red: 1, green: 0.835, blue: 0.69), location: 0.35),
                               .init(color: Color(red: 1, green: 0.88, blue: 0.77), location: 0.74),
                               .init(color: Color(red: 0.9, green: 0.68, blue: 0.5), location: 0.91),
                               .init(color: Color(red: 0.66, green: 0.4, blue: 0.2), location: 1)],
                       startPoint: .leading, endPoint: .trailing)
            .clipShape(Ragged())
            .frame(width: Self.size.width, height: Self.size.height)
    }

    private struct Ragged: Shape {
        func path(in rect: CGRect) -> Path {
            var rough = Roughness(seed: 31)
            return Path { path in
                path.move(to: CGPoint(x: rect.minX, y: rect.minY + 2))
                for x in stride(from: rect.minX + 6, to: rect.maxX - 7, by: 6) { path.addLine(to: CGPoint(x: x, y: rect.minY + 2 + rough.next() * 0.6)) }
                path.addLine(to: CGPoint(x: rect.maxX - 6, y: rect.minY + 2))
                // Round the fold.
                path.addCurve(to: CGPoint(x: rect.maxX - 6, y: rect.maxY - 2),
                              control1: CGPoint(x: rect.maxX + 2, y: rect.minY + 5), control2: CGPoint(x: rect.maxX + 2, y: rect.maxY - 5))
                for x in stride(from: rect.maxX - 12, to: rect.minX, by: -6) { path.addLine(to: CGPoint(x: x, y: rect.maxY - 2 + rough.next() * 0.6)) }
                path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - 2))
                path.closeSubpath()
            }
        }
    }
}

/// Uneven, the same every time: between -2.5 and 2.5.
private struct Roughness {
    var seed: UInt32

    mutating func next() -> CGFloat {
        seed = seed &* 1_103_515_245 &+ 12_345
        return CGFloat((seed >> 16) % 100) / 100 * 5 - 2.5
    }
}

private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        Path { $0.move(to: CGPoint(x: rect.minX, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) }
    }
}

/// What's left along the strip once it's torn out: a little uneven, the same
/// every time.
private struct TornEdge: Shape {
    let y: CGFloat
    let keepsTop: Bool

    init(at y: CGFloat, keepsTop: Bool) { (self.y, self.keepsTop) = (y, keepsTop) }

    func path(in rect: CGRect) -> Path {
        var rough = Roughness(seed: keepsTop ? 7 : 19)
        let far = keepsTop ? rect.minY : rect.maxY
        return Path { path in
            path.move(to: CGPoint(x: rect.minX, y: far))
            path.addLine(to: CGPoint(x: rect.minX, y: y + rough.next()))
            var x = rect.minX
            while x < rect.maxX {
                x = min(x + 5 + rough.next(), rect.maxX)
                path.addLine(to: CGPoint(x: x, y: y + rough.next()))
            }
            path.addLine(to: CGPoint(x: rect.maxX, y: far))
            path.closeSubpath()
        }
    }
}

/// A 33⅓ stamp: a little record on red, its edge perforated.
struct PostageStamp: View {
    /// (Tiny, on the shelf's "Send to a Friend".)
    let width: CGFloat

    var body: some View {
        let s = width / 104
        ZStack {
            Perforated(teeth: 8, bite: 4.2 * s).fill(Color(red: 0.973, green: 0.945, blue: 0.875))
            ZStack {
                Color(red: 0.56, green: 0.176, blue: 0.114)
                ZStack {
                    Circle().fill(Color(red: 0.10, green: 0.047, blue: 0.039)).frame(width: 68 * s)
                    Circle().fill(Color(red: 0.949, green: 0.757, blue: 0.306)).frame(width: 25 * s)
                    Circle().fill(Color(red: 0.56, green: 0.176, blue: 0.114)).frame(width: 7 * s)
                }
                .offset(y: -8 * s)
                Text("33⅓")
                    .font(.system(size: 17 * s, weight: .heavy, design: .serif))
                    .foregroundStyle(Color(red: 0.973, green: 0.914, blue: 0.812))
                    .offset(y: 41 * s)
            }
            .padding(8 * s)
        }
        .frame(width: width, height: width * 124 / 104)
    }

    /// Half circles bitten out of every side, evenly.
    private struct Perforated: Shape {
        let teeth: Int
        let bite: CGFloat

        func path(in rect: CGRect) -> Path {
            var bites = Path()
            let step = rect.width / CGFloat(teeth), rows = max(Int((rect.height / step).rounded()), 1)
            func bitten(_ x: CGFloat, _ y: CGFloat) {
                bites.addEllipse(in: CGRect(x: x - bite, y: y - bite, width: bite * 2, height: bite * 2))
            }
            for i in 0...teeth {
                for y in [rect.minY, rect.maxY] { bitten(rect.minX + CGFloat(i) * step, y) }
            }
            for i in 1..<rows {
                for x in [rect.minX, rect.maxX] { bitten(x, rect.minY + CGFloat(i) * rect.height / CGFloat(rows)) }
            }
            return Path(rect).subtracting(bites)
        }
    }
}

/// The note in with the record: a white card, whoever sent it along the foot.
struct GiftNotePaper: View {
    let card: GiftCard

    static let size = CGSize(width: 350, height: 306)

    var body: some View {
        let words = card.note.isEmpty ? "For " + (card.to.isEmpty ? "you" : card.to) : card.note
        let box = CGSize(width: 306, height: card.from.isEmpty ? 262 : 178)
        let size = GiftFaces.shared.size(words, 600, fitting: box, upTo: 24, least: 10, spacing: 0.13)
        ZStack(alignment: .topLeading) {
            Color.white
            if card.note.isEmpty, card.from.isEmpty {
                // Nothing else to say: that, as big as it goes.
                BigWordsView(words, width: Self.size.width - 28, height: Self.size.height - 20, most: 2, breaks: false)
                    .offset(x: 14, y: 20)
            } else {
                Text(words)
                    .font(.gift(size, 600))
                    .lineSpacing(size * 0.13)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: box.width, height: box.height, alignment: .topLeading)
                    .offset(x: 22, y: 20)
            }
            if !card.from.isEmpty {
                BigWordsView(card.from, width: Self.size.width - 28, height: 92, most: 1, crop: 0.06, breaks: false)
                    .offset(x: 14, y: Self.size.height - 92)
            }
        }
        .foregroundStyle(GiftInk.black)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .clipped()
        .compositingGroup()
        .shadow(color: .black.opacity(0.5), radius: 15, y: 14)
    }
}
