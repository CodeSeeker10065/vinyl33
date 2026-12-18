import SwiftUI

/// Each turntable's own tonearm, drawn in the frame today's arm uses: the
/// pivot at the top middle (it turns about it), the needle at the bottom
/// middle, `length - 10` tall. The parts behind the pivot (counterweights)
/// hang out over the top.
struct TurntableArm: View, Equatable {
    let style: Turntable
    let length: CGFloat

    private var h: CGFloat { max(length - 10, 60) }

    var body: some View {
        ZStack(alignment: .top) {
            Color.clear
            switch style {
            case .silverDJ: silver
            case .whiteSixties: white
            case .walnutSeventies: walnut
            case .suitcase: suitcase
            case .original: EmptyView()
            }
        }
        .frame(width: 30, height: h)
        // One picture (with room for the counterweight over the top and the
        // shadows), drawn once and turned as a whole.
        .padding(Self.margin)
        .drawingGroup()
        .padding(-Self.margin)
    }

    private static let margin: CGFloat = 80

    // MARK: Silver DJ: S-shaped tube, black headshell with finger lift

    private var silver: some View {
        let c: CGFloat = 15
        let tube = Path { p in
            p.move(to: CGPoint(x: c, y: 6))
            p.addLine(to: CGPoint(x: c, y: h * 0.10))
            p.addCurve(to: CGPoint(x: c + 5, y: h * 0.56),
                       control1: CGPoint(x: c + 24, y: h * 0.26), control2: CGPoint(x: c + 24, y: h * 0.44))
            p.addCurve(to: CGPoint(x: c - 17, y: h - 56),
                       control1: CGPoint(x: c - 14, y: h * 0.68), control2: CGPoint(x: c - 18, y: h - 80))
        }
        return ZStack(alignment: .topLeading) {
            // Counterweight behind the pivot.
            counterweight(width: 30, height: 40, body: [Color(white: 0.22), Color(white: 0.04)],
                          band: Color(white: 0.85), stub: 14)
            tube.stroke(Color(white: 0.30), style: StrokeStyle(lineWidth: 7.5, lineCap: .round))
            tube.stroke(LinearGradient(colors: [Color(white: 0.98), Color(white: 0.62)],
                                       startPoint: .leading, endPoint: .trailing),
                        style: StrokeStyle(lineWidth: 5, lineCap: .round))
            tube.stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
                .offset(x: -1.2)
            // Bearing housing.
            bearing(outer: 38, ring: [Color(white: 0.92), Color(white: 0.55)], core: Color(white: 0.12))
                .position(x: c, y: 8)
            // Headshell, angled in, the finger lift sticking out.
            headshell(width: 22, height: 50, fill: [Color(white: 0.20), Color(white: 0.03)],
                      cartridge: Color(white: 0.12), tip: Color(1.0, 0.55, 0.15))
                .rotationEffect(.degrees(-22), anchor: .bottom)
                .position(x: c, y: h - 11 - 25)
            Capsule()
                .fill(LinearGradient(colors: [Color(white: 0.95), Color(white: 0.6)], startPoint: .top, endPoint: .bottom))
                .frame(width: 22, height: 3.5)
                .rotationEffect(.degrees(-22))
                .position(x: c + 11, y: h - 42)
        }
        .frame(width: 30, height: h)
        .shadow(color: .black.opacity(0.5), radius: 6, x: 5, y: 8)
    }

    // MARK: White '60s: one slender straight arm, small black cartridge

    private var white: some View {
        let c: CGFloat = 15
        return ZStack(alignment: .topLeading) {
            counterweight(width: 20, height: 26, body: [Color(white: 0.78), Color(white: 0.55)],
                          band: Color(white: 0.95), stub: 10)
            RoundedRectangle(cornerRadius: 2)
                .fill(LinearGradient(colors: [Color(white: 0.98), Color(white: 0.66)], startPoint: .leading,
                                     endPoint: .trailing))
                .frame(width: 4, height: h - 40)
                .position(x: c, y: (h - 40) / 2 + 6)
            Circle()
                .fill(RadialGradient(colors: [Color(white: 0.98), Color(white: 0.74)], center: UnitPoint(x: 0.35, y: 0.3),
                                     startRadius: 0, endRadius: 14))
                .overlay(Circle().strokeBorder(Color(white: 0.55), lineWidth: 0.8))
                .frame(width: 24, height: 24)
                .position(x: c, y: 8)
            RoundedRectangle(cornerRadius: 2.5)
                .fill(LinearGradient(colors: [Color(white: 0.22), Color(white: 0.06)], startPoint: .top, endPoint: .bottom))
                .frame(width: 12, height: 30)
                .overlay(alignment: .bottom) {
                    Circle().fill(Color(white: 0.92)).frame(width: 4, height: 4).padding(.bottom, 4)
                }
                .position(x: c, y: h - 11 - 11)
            // A tiny lift tab.
            Capsule().fill(Color(white: 0.85)).frame(width: 12, height: 2.5).position(x: c + 11, y: h - 36)
        }
        .frame(width: 30, height: h)
        .shadow(color: .black.opacity(0.35), radius: 4, x: 4, y: 6)
    }

    // MARK: Walnut '70s: straight aluminium tube, gimbal, chunky counterweight

    private var walnut: some View {
        let c: CGFloat = 15
        let tube = Path { p in
            p.move(to: CGPoint(x: c, y: 10))
            p.addLine(to: CGPoint(x: c, y: h * 0.74))
            p.addQuadCurve(to: CGPoint(x: c - 14, y: h - 54), control: CGPoint(x: c, y: h - 70))
        }
        return ZStack(alignment: .topLeading) {
            counterweight(width: 36, height: 34, body: [Color(white: 0.24), Color(white: 0.06)],
                          band: Color(white: 0.9), stub: 18)
            tube.stroke(Color(white: 0.32), style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
            tube.stroke(LinearGradient(colors: [Color(white: 0.97), Color(white: 0.58)], startPoint: .leading,
                                       endPoint: .trailing),
                        style: StrokeStyle(lineWidth: 5.5, lineCap: .round, lineJoin: .round))
            tube.stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: 1.2, lineCap: .round)).offset(x: -1.4)
            // Gimbal: a square housing with its two pivots.
            ZStack {
                RoundedRectangle(cornerRadius: 5)
                    .fill(LinearGradient(colors: [Color(white: 0.96), Color(white: 0.55)], startPoint: .topLeading,
                                         endPoint: .bottomTrailing))
                RoundedRectangle(cornerRadius: 5).strokeBorder(Color(white: 0.35), lineWidth: 1)
                HStack(spacing: 22) {
                    Circle().fill(Color(white: 0.1)).frame(width: 6, height: 6)
                    Circle().fill(Color(white: 0.1)).frame(width: 6, height: 6)
                }
            }
            .frame(width: 40, height: 28)
            .position(x: c, y: 10)
            headshell(width: 20, height: 46, fill: [Color(white: 0.96), Color(white: 0.62)],
                      cartridge: Color(white: 0.10), tip: Color(white: 0.92))
                .rotationEffect(.degrees(-18), anchor: .bottom)
                .position(x: c, y: h - 11 - 23)
            Capsule()
                .fill(Color(white: 0.85))
                .frame(width: 18, height: 3)
                .rotationEffect(.degrees(-18))
                .position(x: c + 11, y: h - 39)
        }
        .frame(width: 30, height: h)
        .shadow(color: .black.opacity(0.5), radius: 6, x: 5, y: 8)
    }

    // MARK: Suitcase: a chunky ivory arm with a flip-over cartridge knob

    private var suitcase: some View {
        let c: CGFloat = 15
        let ivory = [Color(0.99, 0.96, 0.88), Color(0.84, 0.79, 0.68)]
        let arm = Path { p in
            p.move(to: CGPoint(x: c - 11, y: 8))
            p.addLine(to: CGPoint(x: c + 11, y: 8))
            p.addLine(to: CGPoint(x: c + 8, y: h - 52))
            p.addQuadCurve(to: CGPoint(x: c + 12, y: h - 30), control: CGPoint(x: c + 13, y: h - 44))
            p.addLine(to: CGPoint(x: c + 9, y: h - 6))
            p.addQuadCurve(to: CGPoint(x: c - 9, y: h - 6), control: CGPoint(x: c, y: h + 2))
            p.addLine(to: CGPoint(x: c - 12, y: h - 30))
            p.addQuadCurve(to: CGPoint(x: c - 8, y: h - 52), control: CGPoint(x: c - 13, y: h - 44))
            p.closeSubpath()
        }
        return ZStack(alignment: .topLeading) {
            arm.fill(LinearGradient(colors: ivory, startPoint: .leading, endPoint: .trailing))
            arm.stroke(Color(0.55, 0.48, 0.38).opacity(0.7), lineWidth: 0.8)
            // A moulded ridge down the middle.
            Path { p in
                p.move(to: CGPoint(x: c - 2, y: 30))
                p.addLine(to: CGPoint(x: c - 1, y: h - 60))
            }
            .stroke(.white.opacity(0.7), lineWidth: 1.6)
            // Flip-over cartridge knob.
            ZStack {
                Circle().fill(LinearGradient(colors: [Color(0.52, 0.28, 0.16), Color(0.30, 0.14, 0.07)],
                                             startPoint: .top, endPoint: .bottom))
                Capsule().fill(Color(0.95, 0.86, 0.70)).frame(width: 2.5, height: 9)
            }
            .frame(width: 15, height: 15)
            .position(x: c, y: h - 30)
            // Lift tab.
            Capsule().fill(LinearGradient(colors: ivory, startPoint: .top, endPoint: .bottom))
                .overlay(Capsule().stroke(Color(0.55, 0.48, 0.38).opacity(0.6), lineWidth: 0.6))
                .frame(width: 20, height: 6).position(x: c + 18, y: h - 22)
            // The swivel, ivory with a chrome cap.
            ZStack {
                Circle().fill(RadialGradient(colors: ivory, center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0,
                                             endRadius: 24))
                Circle().strokeBorder(Color(0.55, 0.48, 0.38).opacity(0.7), lineWidth: 0.8)
                Circle().fill(RadialGradient(colors: [.white, Color(white: 0.55)], center: UnitPoint(x: 0.35, y: 0.3),
                                             startRadius: 0, endRadius: 10))
                    .frame(width: 16, height: 16)
            }
            .frame(width: 40, height: 40)
            .position(x: c, y: 8)
        }
        .frame(width: 30, height: h)
        .shadow(color: .black.opacity(0.45), radius: 6, x: 5, y: 8)
    }

    // MARK: Parts

    private func counterweight(width: CGFloat, height: CGFloat, body: [Color], band: Color,
                               stub: CGFloat) -> some View {
        ZStack(alignment: .top) {
            // The stub the weight sits on.
            RoundedRectangle(cornerRadius: 2)
                .fill(LinearGradient(colors: [Color(white: 0.95), Color(white: 0.55)], startPoint: .leading,
                                     endPoint: .trailing))
                .frame(width: 7, height: stub + 6)
                .offset(y: height - 2)
            ZStack {
                RoundedRectangle(cornerRadius: 4)
                    .fill(LinearGradient(colors: body + [body[0]], startPoint: .leading, endPoint: .trailing))
                VStack(spacing: 2.5) {
                    ForEach(0..<Int(height / 5), id: \.self) { _ in
                        Rectangle().fill(.white.opacity(0.10)).frame(height: 1)
                    }
                }
                .padding(.vertical, 5)
                Rectangle().fill(band.opacity(0.9)).frame(height: 3).offset(y: height / 2 - 6)
            }
            .frame(width: width, height: height)
        }
        .frame(width: 30)
        .offset(y: -(height + stub) + 4)
    }

    private func bearing(outer: CGFloat, ring: [Color], core: Color) -> some View {
        ZStack {
            Circle().fill(AngularGradient(colors: [ring[0], ring[1], ring[0], ring[1], ring[0]], center: .center))
            Circle().strokeBorder(Color(white: 0.3), lineWidth: 1)
            Circle().fill(core).padding(outer * 0.28)
            Circle().fill(Color(white: 0.85)).padding(outer * 0.40)
        }
        .frame(width: outer, height: outer)
    }

    /// A headshell whose stylus is at its bottom middle.
    private func headshell(width: CGFloat, height: CGFloat, fill: [Color], cartridge: Color,
                           tip: Color) -> some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 3)
                .fill(LinearGradient(colors: fill, startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.white.opacity(0.18), lineWidth: 0.8))
            RoundedRectangle(cornerRadius: 2)
                .fill(cartridge)
                .frame(width: width * 0.72, height: height * 0.46)
                .overlay(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 1).fill(tip).frame(width: width * 0.5, height: 4).padding(.bottom, 2)
                }
                .padding(.bottom, 4)
        }
        .frame(width: width, height: height)
    }
}
