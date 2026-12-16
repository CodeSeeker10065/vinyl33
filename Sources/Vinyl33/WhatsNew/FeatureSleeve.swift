import SwiftUI

/// A feature as a record: a coloured sleeve with its picture set in it (or
/// a printed cover), VINYL 33⅓ and its name.
struct FeatureSleeve: View {
    let feature: WhatsNewFeature
    let picture: NSImage?
    let size: CGFloat

    var body: some View {
        // Drawn on a 320-unit square.
        let u = size / 320
        let colors = SleevePalette.of(feature.number)
        ZStack(alignment: .topLeading) {
            colors.sleeve
            if let picture {
                Image(nsImage: picture)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: 290 * u, height: 218 * u)
                    .clipShape(RoundedRectangle(cornerRadius: 2 * u))
                    .offset(x: 15 * u, y: 15 * u)
            } else {
                PrintedCover(design: feature.coverNumber, colors: colors)
            }
            VStack(alignment: .leading, spacing: 5 * u) {
                Text("VINYL 33⅓")
                    .font(.system(size: 10 * u, weight: .bold, design: .monospaced))
                    .kerning(1.4 * u)
                    .opacity(0.7)
                Text(feature.title)
                    .font(.system(size: 31 * u, weight: .heavy, design: .serif))
                    .kerning(-0.6 * u)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .foregroundStyle(colors.ink)
            .frame(width: 290 * u, height: 290 * u, alignment: .bottomLeading)
            .offset(x: 16 * u, y: 17 * u)
            // Light falling across the card.
            LinearGradient(stops: [.init(color: .white.opacity(0.14), location: 0),
                                   .init(color: .clear, location: 0.35),
                                   .init(color: .black.opacity(0.2), location: 1)],
                           startPoint: UnitPoint(x: 0.37, y: 0), endPoint: UnitPoint(x: 0.63, y: 1))
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 3 * u))
        .overlay(RoundedRectangle(cornerRadius: 3 * u).strokeBorder(.white.opacity(0.15), lineWidth: 1))
        .compositingGroup() // one shadow, the sleeve's
        .shadow(color: .black.opacity(0.6), radius: 6 * u, y: -2 * u)
    }
}

/// A sleeve's colours, the next ones for each feature.
struct SleevePalette {
    let sleeve: Color
    /// What's printed on it.
    let ink: Color
    /// The printed cover's shapes: a large one, and one to set it off.
    let paper: Color
    let accent: Color

    private static let cream = CrateInk.paper

    static let all: [SleevePalette] = [
        SleevePalette(sleeve: hex(0x156A64), ink: cream, paper: cream, accent: hex(0xE9A94B)),
        SleevePalette(sleeve: hex(0xE9A94B), ink: CrateInk.ink, paper: cream, accent: hex(0xB8432F)),
        SleevePalette(sleeve: hex(0x1B2A4A), ink: cream, paper: cream, accent: hex(0xC9543A)),
        SleevePalette(sleeve: hex(0xB8432F), ink: cream, paper: hex(0xF0C9A0), accent: hex(0x2B1B33)),
        SleevePalette(sleeve: hex(0x3F5B3E), ink: cream, paper: cream, accent: hex(0xD98B4A)),
        SleevePalette(sleeve: hex(0x8FB3C2), ink: hex(0x14222E), paper: hex(0x1D3A52), accent: hex(0xF2E6CC)),
        SleevePalette(sleeve: hex(0x5B2E4B), ink: cream, paper: hex(0xEBA79C), accent: hex(0xF3DDB3)),
    ]

    static func of(_ number: Int) -> SleevePalette { all[number % all.count] }

    private static func hex(_ rgb: Int) -> Color {
        Color(red: Double(rgb >> 16 & 0xFF) / 255, green: Double(rgb >> 8 & 0xFF) / 255, blue: Double(rgb & 0xFF) / 255)
    }
}

/// A cover for a feature with no picture: bold flat shapes, a different
/// print for each, above where the title goes.
struct PrintedCover: View {
    let design: Int
    let colors: SleevePalette

    nonisolated static let designs = 6

    var body: some View {
        Canvas { context, size in
            var context = context
            context.scaleBy(x: size.width / 320, y: size.height / 320)
            let paper = GraphicsContext.Shading.color(colors.paper)
            let accent = GraphicsContext.Shading.color(colors.accent)
            let sleeve = GraphicsContext.Shading.color(colors.sleeve)
            func disc(_ x: Double, _ y: Double, _ r: Double) -> Path {
                Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            }
            switch design % Self.designs {
            case 0: // a record, off the edge
                context.fill(disc(222, 112, 150), with: paper)
                for r in [128.0, 106, 84, 62] { context.stroke(disc(222, 112, r), with: accent, lineWidth: 3) }
                context.fill(disc(222, 112, 40), with: sleeve)
                context.fill(disc(222, 112, 5), with: paper)
            case 1: // sun over water
                context.fill(disc(160, 128, 98), with: accent)
                context.fill(Path(CGRect(x: 0, y: 132, width: 320, height: 16)), with: paper)
                for (index, y) in [166.0, 190, 214].enumerated() {
                    let inset = Double(index) * 22 + 18
                    context.fill(Path(CGRect(x: inset, y: y, width: 320 - inset * 2, height: 10 - Double(index) * 2)), with: paper)
                }
            case 2: // an arch
                for (index, r) in [112.0, 80, 48].enumerated() {
                    let arch = Path(UnevenRoundedRectangle(topLeadingRadius: r, topTrailingRadius: r)
                        .path(in: CGRect(x: 196 - r, y: 134 - r, width: r * 2, height: 106 + r)).cgPath)
                    context.fill(arch, with: [paper, accent, sleeve][index])
                }
                context.fill(disc(52, 60, 22), with: paper)
            case 3: // bands on the slant
                context.drawLayer { layer in
                    layer.clip(to: Path(CGRect(x: 0, y: 0, width: 320, height: 240)))
                    for (x, width, shade) in [(40.0, 62.0, paper), (118, 26, accent), (160, 62, paper)] {
                        var band = Path()
                        band.addLines([CGPoint(x: x - 60, y: 240), CGPoint(x: x - 60 + width, y: 240),
                                       CGPoint(x: x + 100 + width, y: 0), CGPoint(x: x + 100, y: 0)])
                        band.closeSubpath()
                        layer.fill(band, with: shade)
                    }
                }
                context.fill(disc(54, 58, 26), with: accent)
            case 4: // dots in rows, one out of line
                for row in 0..<5 {
                    for column in 0..<7 {
                        let odd = row == 3 && column == 4
                        context.fill(disc(34 + Double(column) * 42, 36 + Double(row) * 44, odd ? 19 : 11),
                                     with: odd ? accent : paper)
                    }
                }
            default: // quarter records, set like tiles
                let tile = 108.0
                for row in 0..<2 {
                    for column in 0..<3 {
                        let x = Double(column) * tile - 2, y = Double(row) * tile + 14
                        // The corner each quarter is drawn round, turning as they go.
                        let turn = (row * 2 + column) % 4
                        let corner = CGPoint(x: turn == 1 || turn == 2 ? x + tile : x, y: turn >= 2 ? y + tile : y)
                        var quarter = Path()
                        quarter.move(to: corner)
                        quarter.addArc(center: corner, radius: tile - 6, startAngle: .degrees(Double(turn) * 90),
                                       endAngle: .degrees(Double(turn) * 90 + 90), clockwise: false)
                        quarter.closeSubpath()
                        context.fill(quarter, with: (row + column) % 2 == 0 ? paper : accent)
                    }
                }
            }
        }
    }
}

/// A ring drawn round something in one go, by hand: from the top right,
/// over and round anticlockwise, past where it began.
struct PenRingShape: Shape {
    func path(in rect: CGRect) -> Path {
        // Drawn in an 86 × 45 box.
        func p(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: rect.minX + (x - 148) / 86 * rect.width, y: rect.minY + (y - 3) / 43 * rect.height)
        }
        var path = Path()
        path.move(to: p(222, 13))
        path.addCurve(to: p(149, 18), control1: p(206, 2), control2: p(160, 3))
        path.addCurve(to: p(192, 45), control1: p(138, 35), control2: p(162, 46))
        path.addCurve(to: p(232, 19), control1: p(222, 44), control2: p(240, 32))
        path.addCurve(to: p(202, 10), control1: p(228, 11), control2: p(214, 8))
        return path
    }
}
