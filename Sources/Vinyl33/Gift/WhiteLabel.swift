import AppKit
import SwiftUI

// A one-off pressing: the white label written on by hand, its plain white
// sleeve with the hole in the middle, and the stamp on it. Drawn the same on
// the pressing screen, out of the mailer, on the turntable and on the shelf.

/// Written with a pen.
enum Handwriting {
    static let ink = Color(red: 0.114, green: 0.165, blue: 0.322)

    static func font(_ size: CGFloat) -> Font { Font(nsFont(size)) }

    /// Bradley Hand comes with macOS but knows no Chinese: the handwritten
    /// Chinese fonts stand in where they're installed.
    static func nsFont(_ size: CGFloat) -> NSFont {
        guard !installed(["BradleyHandITCTT-Bold"]).isEmpty, let hand = NSFont(name: "BradleyHandITCTT-Bold", size: size) else { return .systemFont(ofSize: size, weight: .semibold) }
        guard !standIns.isEmpty else { return hand }
        let descriptor = hand.fontDescriptor.addingAttributes(
            [.cascadeList: standIns.map { NSFontDescriptor(name: $0, size: size) }])
        return NSFont(descriptor: descriptor, size: size) ?? hand
    }

    /// The size to write one line at so it fits: smaller when there's more.
    static func size(_ words: String, fitting width: CGFloat, upTo most: CGFloat) -> CGFloat {
        let needed = (words as NSString).size(withAttributes: [.font: nsFont(most)]).width
        return needed > width ? most * width / needed : most
    }

    private static let standIns = installed(["HanziPenSC-W5", "HanziPenTC-W5", "HannotateSC-W5"])
    private static let fonts = Set(CTFontManagerCopyAvailablePostScriptNames() as? [String] ?? [])

    /// Those of the fonts this Mac has. Looked up in its list, never by
    /// asking for the font: macOS offers to download one of its own that's
    /// missing (the Chinese ones are), and the app stands still meanwhile.
    static func installed(_ names: [String], among fonts: Set<String> = fonts) -> [String] {
        names.filter(fonts.contains)
    }
}

/// The white paper label in the middle of the record: its name and who it's
/// for. (Compared, not redrawn, as the deck turns it 30 times a second.)
struct WhiteLabel: View, @preconcurrency Equatable {
    let card: GiftCard
    let diameter: CGFloat

    var body: some View {
        let d = diameter
        ZStack {
            Circle().fill(RadialGradient(colors: [Color(red: 0.980, green: 0.973, blue: 0.949),
                                                  Color(red: 0.922, green: 0.906, blue: 0.863)],
                                         center: .center, startRadius: 0, endRadius: d / 2))
            Circle().strokeBorder(.black.opacity(0.14), lineWidth: max(d * 0.007, 0.5))

            Text(card.label)
                .font(Handwriting.font(d * 0.15))
                .lineSpacing(-d * 0.035)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.5)
                .frame(width: d * 0.76, height: d * 0.35, alignment: .bottom)
                .rotationEffect(.degrees(-3))
                .offset(y: -d * 0.235)
            if !card.to.isEmpty {
                Text("for " + card.to)
                    .font(Handwriting.font(d * 0.105))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(width: d * 0.72)
                    .rotationEffect(.degrees(-2))
                    .offset(y: d * 0.16)
            }
        }
        .foregroundStyle(Handwriting.ink)
        .frame(width: d, height: d)
    }
}

/// The plain white sleeve: a hole in the middle to read the label through,
/// stamped for whoever it's for.
struct WhiteSleeve: View, @preconcurrency Equatable {
    let card: GiftCard
    let size: CGFloat
    /// What shows through the hole, and behind the sleeve's mouth.
    var inside = true

    static let hole: CGFloat = 0.205

    var body: some View {
        ZStack {
            if inside { WhiteSleeveInside(size: size) }
            front
        }
        .frame(width: size, height: size)
    }

    private var front: some View {
        ZStack {
            Color(red: 0.902, green: 0.882, blue: 0.835)
            RadialGradient(colors: [Color(red: 0.722, green: 0.671, blue: 0.557).opacity(0.24), .clear],
                           center: UnitPoint(x: 0.8, y: 0.9), startRadius: 0, endRadius: size * 0.6)
            LinearGradient(stops: [.init(color: .white.opacity(0.34), location: 0), .init(color: .clear, location: 0.3),
                                   .init(color: .clear, location: 0.7), .init(color: .black.opacity(0.07), location: 1)],
                           startPoint: UnitPoint(x: 0.03, y: 0.27), endPoint: UnitPoint(x: 0.97, y: 0.73))
            // The hole's edge, pressed into the card by the record behind it.
            Circle()
                .strokeBorder(LinearGradient(colors: [.black.opacity(0.17), .black.opacity(0.04)],
                                             startPoint: .top, endPoint: .bottom), lineWidth: size * 0.034)
                .blur(radius: size * 0.006)
                .frame(width: size * 0.478, height: size * 0.478)
            Circle()
                .strokeBorder(.black.opacity(0.13), lineWidth: max(size * 0.0025, 0.5))
                .frame(width: size * 0.478, height: size * 0.478)
            stamp
                .frame(width: size, height: size, alignment: .bottomLeading)
        }
        .frame(width: size, height: size)
        .mask {
            Rectangle().overlay {
                Circle().frame(width: size * Self.hole * 2, height: size * Self.hole * 2).blendMode(.destinationOut)
            }
            .compositingGroup()
        }
        .clipShape(RoundedRectangle(cornerRadius: size * 0.01))
    }

    private var stamp: some View {
        let s = size / 410
        return RubberStamp(text: "PRESSED FOR \(card.to.isEmpty ? "YOU" : card.to.uppercased()) · 1 OF 1",
                           size: 14.5 * s, most: 350 * s)
            .rotationEffect(.degrees(-4))
            .padding(.leading, 26 * s)
            .padding(.bottom, 26 * s)
    }
}

/// The card inside the sleeve, behind the record.
struct WhiteSleeveInside: View {
    let size: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.008)
            .fill(LinearGradient(colors: [Color(red: 0.40, green: 0.385, blue: 0.355), Color(red: 0.50, green: 0.48, blue: 0.445)],
                                 startPoint: .top, endPoint: .bottom))
            .padding(size * 0.007)
            .frame(width: size, height: size)
    }
}

/// Red ink from a rubber stamp, boxed.
struct RubberStamp: View {
    let text: String
    let size: CGFloat
    /// It gets smaller rather than wider than this.
    var most: CGFloat = .infinity

    var body: some View {
        let letters = Text(text)
            .font(.system(size: size, weight: .heavy, design: .monospaced))
            .kerning(size * 0.1)
            .multilineTextAlignment(.leading)
        return ViewThatFits(in: .horizontal) {
            letters.fixedSize()
            letters.lineLimit(1).minimumScaleFactor(0.5)
        }
        .foregroundStyle(Color(red: 0.70, green: 0.216, blue: 0.17))
        .padding(.horizontal, size * 0.68)
        .padding(.vertical, size * 0.36)
        .overlay(RoundedRectangle(cornerRadius: size * 0.27)
            .strokeBorder(Color(red: 0.70, green: 0.216, blue: 0.17), lineWidth: size * 0.165))
        .frame(maxWidth: most, alignment: .leading)
        .opacity(0.8)
    }
}
