import SwiftUI

// The cardboard mailer a record comes in, in the pieces it opens into: the
// front, the flap above the tear strip, the strip and its red tab, and the
// back. All are drawn once, into pictures (`MailerView`).

struct MailerCard: View {
    enum Piece {
        /// Everything under the strip, with the address, stamp and postmark.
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
        Group {
            switch piece {
            case .back:
                Cardboard(inside: true)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            case .strip:
                Cardboard(tone: 0.82)
                    .overlay(alignment: .top) { perforation.offset(y: Self.strip.top) }
                    .overlay(alignment: .top) { perforation.offset(y: Self.strip.top + Self.strip.height - 2) }
                    .mask(alignment: .top) {
                        Rectangle().frame(height: Self.strip.height + 6).offset(y: Self.strip.top - 3)
                    }
            case .flap:
                whole.clipShape(TornEdge(at: Self.strip.top + 3, keepsTop: true))
            case .front:
                whole
                    .overlay(alignment: .topLeading) { printed }
                    .clipShape(TornEdge(at: Self.strip.top + Self.strip.height - 3, keepsTop: false))
            }
        }
        .frame(width: side, height: side)
    }

    private var whole: some View {
        Cardboard()
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.white.opacity(0.13), lineWidth: 1.5))
            .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private var perforation: some View {
        Line().stroke(Color(red: 0.486, green: 0.325, blue: 0.153), style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
            .frame(height: 2)
    }

    private var printed: some View {
        ZStack(alignment: .topLeading) {
            RubberStamp(text: "DO NOT\nBEND", size: 19)
                .rotationEffect(.degrees(-7))
                .offset(x: 44, y: 118)
            PostageStamp(width: 104)
                .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
                .offset(x: Self.side - 34 - 104, y: 104)
            Postmark()
                .stroke(Color(red: 0.165, green: 0.102, blue: 0.063).opacity(0.62),
                        style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .frame(width: 190, height: 90)
                .offset(x: Self.side - 96 - 190, y: 120)
            address
                .rotationEffect(.degrees(-1.5))
                .offset(x: 44, y: 268)
        }
        .frame(width: Self.side, height: Self.side, alignment: .topLeading)
    }

    private var address: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(card.to.isEmpty ? "You" : card.to)
                .font(Handwriting.font(38))
                .minimumScaleFactor(0.5)
            if !card.from.isEmpty {
                Text("from " + card.from)
                    .font(Handwriting.font(23))
                    .minimumScaleFactor(0.6)
                    .opacity(0.86)
            }
        }
        .lineLimit(1)
        .foregroundStyle(Handwriting.ink)
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .frame(width: 300, height: 160, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 4).fill(Color(red: 0.984, green: 0.973, blue: 0.937))
            .shadow(color: .black.opacity(0.27), radius: 2.5, y: 2))
    }

    /// "‹ Pull", the way it goes.
    struct Tab: View {
        var body: some View {
            HStack(spacing: 4) {
                Image(systemName: "chevron.left").font(.system(size: 11, weight: .heavy))
                Text("Pull").font(.system(size: 15, weight: .bold))
            }
                .foregroundStyle(.white)
                .frame(width: MailerCard.tabSize.width, height: MailerCard.tabSize.height)
                .background(RoundedRectangle(cornerRadius: 5)
                    .fill(LinearGradient(colors: [Color(red: 0.83, green: 0.29, blue: 0.21), Color(red: 0.745, green: 0.22, blue: 0.16)],
                                         startPoint: .top, endPoint: .bottom)))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.white.opacity(0.14), lineWidth: 1))
                .shadow(color: .black.opacity(0.4), radius: 5, y: 4)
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
/// over itself behind the tab: plain card, turning away from the light where
/// it folds (at its right), its edges ragged.
struct LooseStrip: View {
    static let size = CGSize(width: 110, height: 36)

    var body: some View {
        LinearGradient(stops: [.init(color: Color(red: 0.70, green: 0.545, blue: 0.36), location: 0),
                               .init(color: Color(red: 0.80, green: 0.65, blue: 0.455), location: 0.35),
                               .init(color: Color(red: 0.90, green: 0.765, blue: 0.575), location: 0.74),
                               .init(color: Color(red: 0.72, green: 0.555, blue: 0.365), location: 0.91),
                               .init(color: Color(red: 0.40, green: 0.275, blue: 0.15), location: 1)],
                       startPoint: .leading, endPoint: .trailing)
            .overlay {
                Canvas { context, size in
                    var flutes = Path()
                    for x in stride(from: 3, to: size.width, by: 5) { flutes.addRect(CGRect(x: x, y: 0, width: 1, height: size.height)) }
                    context.fill(flutes, with: .color(.black.opacity(0.05)))
                }
            }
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

/// Corrugated card: its flutes just showing through.
private struct Cardboard: View {
    var tone = 1.0
    var inside = false

    var body: some View {
        ZStack {
            LinearGradient(stops: [.init(color: Color(red: 0.79, green: 0.62, blue: 0.416), location: 0),
                                   .init(color: Color(red: 0.725, green: 0.545, blue: 0.337), location: 0.6),
                                   .init(color: Color(red: 0.678, green: 0.498, blue: 0.294), location: 1)],
                           startPoint: UnitPoint(x: 0.07, y: 0.25), endPoint: UnitPoint(x: 0.93, y: 0.75))
            Canvas { context, size in
                var flutes = Path()
                for x in stride(from: 6, to: size.width, by: 7) { flutes.addRect(CGRect(x: x, y: 0, width: 1, height: size.height)) }
                context.fill(flutes, with: .color(.black.opacity(0.045)))
            }
            if inside {
                Color.black.opacity(0.42)
                LinearGradient(colors: [.black.opacity(0.35), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.25))
            }
            Color.black.opacity((1 - tone) * 0.9)
        }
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
    /// 104 on the mailer; tiny on the shelf's "Send to a Friend".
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

/// Cancelled: two rings and three wavy lines.
private struct Postmark: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            for r in [36.0, 25] { path.addEllipse(in: CGRect(x: 44 - r, y: 44 - r, width: r * 2, height: r * 2)) }
            for (x, y) in [(84.0, 22.0), (86, 44), (84, 66)] {
                path.move(to: CGPoint(x: x, y: y))
                for i in 0..<4 {
                    let from = x + Double(i) * 26
                    path.addQuadCurve(to: CGPoint(x: from + 26, y: y), control: CGPoint(x: from + 13, y: y + (i % 2 == 0 ? -10 : 10)))
                }
            }
        }
    }
}

/// The note in with the record, by hand on a piece of paper.
struct GiftNotePaper: View {
    let card: GiftCard

    static let size = CGSize(width: 350, height: 270)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !card.note.isEmpty {
                Text(card.note)
                    .font(Handwriting.font(27))
                    .lineSpacing(3)
                    .minimumScaleFactor(0.45)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text("For " + (card.to.isEmpty ? "you" : card.to))
                    .font(Handwriting.font(27))
            }
            if !card.from.isEmpty {
                Text(card.from)
                    .font(Handwriting.font(27))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .layoutPriority(1)
            }
        }
        .foregroundStyle(Handwriting.ink)
        .padding(EdgeInsets(top: 34, leading: 34, bottom: 24, trailing: 34))
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 2)
            .fill(LinearGradient(colors: [Color(red: 1, green: 0.992, blue: 0.957), Color(red: 0.965, green: 0.937, blue: 0.859)],
                                 startPoint: UnitPoint(x: 0.4, y: 0), endPoint: UnitPoint(x: 0.6, y: 1)))
            .shadow(color: .black.opacity(0.5), radius: 15, y: 12))
    }
}
