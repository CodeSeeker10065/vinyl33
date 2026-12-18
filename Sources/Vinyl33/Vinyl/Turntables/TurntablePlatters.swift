import SwiftUI

/// The platter under the record: what shows of it round the record's edge
/// (and all of it while a record is on its way on or off). Drawn once: only
/// the silver deck's strobe dots turn, by the same rotation as the record,
/// and the light on them stays where the lamp is.
struct TurntablePlatter: View {
    let turntable: Turntable
    let discDiameter: CGFloat
    let platterDiameter: CGFloat
    let angle: Double

    var body: some View {
        ZStack {
            PlatterBody(turntable: turntable, disc: discDiameter, platter: platterDiameter).equatable()
            if turntable == .silverDJ {
                StrobeRing(inner: discDiameter * 1.012, outer: platterDiameter, lit: false).equatable()
                    .rotationEffect(.degrees(angle))
                // The lamp's red-orange light, on the dots near it only: a
                // small patch round the lamp, masked by the turning dots (the
                // mask's offscreen pass covers that patch, not the platter).
                let glow = platterDiameter * 0.17
                let lamp = CGPoint(x: StrobeRing.lampPoint.x * platterDiameter,
                                   y: StrobeRing.lampPoint.y * platterDiameter)
                RadialGradient(colors: [Color(1.0, 0.50, 0.14), Color(1.0, 0.36, 0.10, 0)],
                               center: .center, startRadius: 0, endRadius: glow)
                    .frame(width: glow * 2, height: glow * 2)
                    .mask {
                        StrobeRing(inner: discDiameter * 1.012, outer: platterDiameter, lit: true).equatable()
                            .rotationEffect(.degrees(angle))
                            .frame(width: platterDiameter, height: platterDiameter)
                            .offset(x: platterDiameter / 2 - lamp.x, y: platterDiameter / 2 - lamp.y)
                            .frame(width: glow * 2, height: glow * 2)
                    }
                    .offset(x: lamp.x - platterDiameter / 2, y: lamp.y - platterDiameter / 2)
                    .allowsHitTesting(false)
            }
        }
    }
}

private struct PlatterBody: View, Equatable {
    let turntable: Turntable
    let disc: CGFloat
    let platter: CGFloat

    var body: some View {
        // One picture (with room for its shadow), drawn once.
        Group {
            switch turntable {
            case .original: EmptyView()
            case .silverDJ: SilverPlatter(disc: disc, platter: platter)
            case .whiteSixties: WhitePlatter(disc: disc, platter: platter)
            case .walnutSeventies: WalnutPlatter(disc: disc, platter: platter)
            case .suitcase: SuitcasePlatter(disc: disc)
            }
        }
        .frame(width: platter, height: platter)
        .padding(24)
        .drawingGroup()
        .padding(-24)
    }
}

/// The spindle in the middle (seen only with no record on).
private struct Spindle: View {
    var size: CGFloat
    var body: some View {
        Circle()
            .fill(RadialGradient(colors: [.white, Color(white: 0.55)], center: UnitPoint(x: 0.35, y: 0.3),
                                 startRadius: 0, endRadius: size * 0.6))
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.5), radius: 1, x: 0.5, y: 1)
    }
}

// MARK: - Silver DJ: black mat, silver rim with four rows of strobe dots

private struct SilverPlatter: View {
    let disc: CGFloat
    let platter: CGFloat

    var body: some View {
        ZStack {
            // Rim: polished, lit from the top left.
            Circle()
                .fill(AngularGradient(colors: [Color(white: 0.97), Color(white: 0.66), Color(white: 0.90),
                                               Color(white: 0.58), Color(white: 0.96), Color(white: 0.70),
                                               Color(white: 0.97)],
                                      center: .center, angle: .degrees(-20)))
            Circle().strokeBorder(Color(white: 0.22), lineWidth: 1.4)
            Circle().strokeBorder(.white.opacity(0.85), lineWidth: 0.9).padding(1.4)
            // The lamp's warm wash on the rim.
            Circle()
                .fill(RadialGradient(colors: [Color(1.0, 0.36, 0.10, 0.45), .clear],
                                     center: StrobeRing.lampPoint, startRadius: 0, endRadius: platter * 0.22))
                .blendMode(.plusLighter)
                .mask(Circle().strokeBorder(lineWidth: (platter - disc * 1.012) / 2 + 1))
            // Mat: black rubber, a sliver of it round the record.
            Circle()
                .fill(Color(white: 0.055))
                .frame(width: disc * 1.014, height: disc * 1.014)
            ForEach(0..<6, id: \.self) { i in
                Circle()
                    .stroke(Color(white: 0.11), lineWidth: 0.8)
                    .frame(width: disc * (0.96 - 0.09 * CGFloat(i)), height: disc * (0.96 - 0.09 * CGFloat(i)))
            }
            Circle()
                .strokeBorder(Color(white: 0.16), lineWidth: 1)
                .frame(width: disc * 1.014, height: disc * 1.014)
            Spindle(size: max(disc * 0.022, 6))
        }
        .frame(width: platter, height: platter)
        .shadow(color: .black.opacity(0.55), radius: 7, x: 2, y: 5)
    }
}

/// Four rows of dots, each row a different count, as on a 50/60 Hz strobe.
/// Lit: just the dots in white, as the mask for the lamp's light.
private struct StrobeRing: View, Equatable {
    let inner: CGFloat
    let outer: CGFloat
    let lit: Bool

    /// Where the strobe lamp shines from: 35° below 3 o'clock.
    static let lampAngle: Double = 35
    static var lampPoint: UnitPoint {
        UnitPoint(x: 0.5 + 0.5 * cos(lampAngle * .pi / 180), y: 0.5 + 0.5 * sin(lampAngle * .pi / 180))
    }

    var body: some View {
        Canvas { context, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let r0 = inner / 2 + 1.2
            let r1 = outer / 2 - 2.2
            let rows = [183, 180, 166, 162]
            let step = (r1 - r0) / CGFloat(rows.count)
            for (row, count) in rows.enumerated() {
                let r = r0 + step * (CGFloat(row) + 0.5)
                let dot = min(step * 0.78, 3.6)
                for i in 0..<count {
                    let a = Double(i) / Double(count) * 2 * .pi
                    let p = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
                    let rect = CGRect(x: p.x - dot / 2, y: p.y - dot / 2, width: dot, height: dot)
                    let shape = Path(roundedRect: rect, cornerRadius: dot * 0.3)
                        .applying(CGAffineTransform(translationX: -p.x, y: -p.y)
                            .concatenating(CGAffineTransform(rotationAngle: a))
                            .concatenating(CGAffineTransform(translationX: p.x, y: p.y)))
                    if lit {
                        context.fill(shape, with: .color(.white))
                    } else {
                        // Each dot a little raised bump: dark, its top edge catching light.
                        context.fill(shape, with: .color(Color(white: 0.12)))
                        context.fill(Path(ellipseIn: rect.insetBy(dx: dot * 0.28, dy: dot * 0.28)
                            .offsetBy(dx: -dot * 0.1, dy: -dot * 0.14)),
                                     with: .color(.white.opacity(0.30)))
                    }
                }
            }
        }
        .frame(width: outer, height: outer)
        .allowsHitTesting(false)
    }
}

// MARK: - White '60s: pale grey mat with fine rings, a thin aluminium edge

private struct WhitePlatter: View {
    let disc: CGFloat
    let platter: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .fill(AngularGradient(colors: [Color(white: 0.92), Color(white: 0.70), Color(white: 0.88),
                                               Color(white: 0.66), Color(white: 0.92)],
                                      center: .center, angle: .degrees(-35)))
            Circle()
                .fill(Color(0.74, 0.74, 0.72))
                .padding(platter * 0.007)
            ForEach(0..<7, id: \.self) { i in
                Circle()
                    .stroke(i % 2 == 0 ? Color.black.opacity(0.10) : Color.white.opacity(0.35), lineWidth: 0.8)
                    .frame(width: platter * (0.985 - 0.006 * CGFloat(i)),
                           height: platter * (0.985 - 0.006 * CGFloat(i)))
            }
            Circle().strokeBorder(Color(white: 0.45), lineWidth: 0.8)
            Spindle(size: max(disc * 0.022, 6))
        }
        .frame(width: platter, height: platter)
        .shadow(color: .black.opacity(0.28), radius: 5, x: 1, y: 3)
    }
}

// MARK: - Walnut '70s: machined aluminium rim, ribbed rubber mat, the belt

private struct WalnutPlatter: View {
    let disc: CGFloat
    let platter: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .fill(AngularGradient(colors: [Color(white: 0.95), Color(white: 0.58), Color(white: 0.86),
                                               Color(white: 0.50), Color(white: 0.92), Color(white: 0.64),
                                               Color(white: 0.95)],
                                      center: .center, angle: .degrees(-10)))
            // Fine turning marks on the rim.
            ForEach(0..<6, id: \.self) { i in
                Circle()
                    .stroke(i % 2 == 0 ? Color.black.opacity(0.14) : Color.white.opacity(0.4), lineWidth: 0.6)
                    .frame(width: platter * (0.996 - 0.0035 * CGFloat(i)),
                           height: platter * (0.996 - 0.0035 * CGFloat(i)))
            }
            // Ribbed mat.
            Circle().fill(Color(white: 0.09)).frame(width: disc * 1.034, height: disc * 1.034)
            ForEach(0..<5, id: \.self) { i in
                Circle()
                    .stroke(Color(white: 0.22), lineWidth: 0.9)
                    .frame(width: disc * (1.030 - 0.006 * CGFloat(i)), height: disc * (1.030 - 0.006 * CGFloat(i)))
            }
            // The belt round the rim.
            Circle().strokeBorder(Color(white: 0.05).opacity(0.9), lineWidth: 2.4)
            Spindle(size: max(disc * 0.022, 6))
        }
        .frame(width: platter, height: platter)
        .shadow(color: .black.opacity(0.5), radius: 6, x: 2, y: 4)
    }
}

// MARK: - Suitcase: a small rubber-topped platter, the record well over its edge

private struct SuitcasePlatter: View {
    let disc: CGFloat

    var body: some View {
        let small = disc * 0.62
        ZStack {
            Circle().fill(LinearGradient(colors: [Color(white: 0.85), Color(white: 0.45)], startPoint: .topLeading,
                                         endPoint: .bottomTrailing))
            Circle().fill(Color(0.18, 0.12, 0.10)).padding(small * 0.02)
            ForEach(0..<8, id: \.self) { i in
                Circle()
                    .stroke(Color(0.32, 0.22, 0.18), lineWidth: 1.2)
                    .frame(width: small * (0.90 - 0.1 * CGFloat(i)), height: small * (0.90 - 0.1 * CGFloat(i)))
            }
            Spindle(size: max(disc * 0.022, 6))
        }
        .frame(width: small, height: small)
        .shadow(color: .black.opacity(0.35), radius: 4, x: 1, y: 3)
    }
}
