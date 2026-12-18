import SwiftUI

/// The dust cover: a smoked (or clear) acrylic lid hinged along the deck's
/// back edge. `lowered` 0 is standing open (edge on, out of sight), 1 is
/// shut. Seen from above, a lid partway down shows foreshortened, its front
/// edge nearer the eye (so a little wider), its front wall a band under that
/// edge and its shadow on the deck below it.
///
/// It depends only on `lowered`: animate that (2.5 s down, 1.2 s up) and
/// SwiftUI redraws it only while it moves; standing still it costs nothing.
///
/// It sits over the deck only: where the sleeve (or the lyrics in its
/// place) shows beside the record, the lid is cut away, so the sleeve stays
/// in front of it.
struct DustCover: View, Equatable, @preconcurrency Animatable {
    let rect: CGRect
    var lowered: Double
    /// How much of it shows (Reduce Motion: shut where it lies, faded in and out).
    var fade: Double = 1
    var clear = false
    /// The sleeve's spot, kept clear of the lid (but not where the record
    /// lies over the sleeve).
    var sleeve: SleeveSpot?

    struct SleeveSpot: Equatable {
        let center: CGPoint
        let size: CGFloat
        let discCenter: CGPoint
        let discDiameter: CGFloat
    }

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(lowered, fade) }
        set { (lowered, fade) = (newValue.first, newValue.second) }
    }

    var body: some View {
        // Open (standing edge-on, out of sight) or faded out: nothing at all.
        if lowered > 0.001, fade > 0.001 {
            cover
                .opacity(fade)
                .mask { mask }
                .allowsHitTesting(false)
        }
    }

    /// Everything, less the sleeve, plus the record again.
    private var mask: some View {
        ZStack(alignment: .topLeading) {
            Rectangle()
            if let sleeve {
                RoundedRectangle(cornerRadius: 6)
                    .frame(width: sleeve.size + 2, height: sleeve.size + 2)
                    .rotationEffect(.degrees(-3.5))
                    .position(sleeve.center)
                    .blendMode(.destinationOut)
                Circle()
                    .frame(width: sleeve.discDiameter, height: sleeve.discDiameter)
                    .position(sleeve.discCenter)
            }
        }
        .compositingGroup()
    }

    @ViewBuilder private var cover: some View {
        let theta = (1 - min(max(lowered, 0), 1)) * .pi / 2 // 0 shut, π/2 open
        let depth = rect.height * cos(theta) // projected depth of the top
        let lift = rect.height * sin(theta) // how high the front edge stands
        let grow = 1 + 0.06 * sin(theta) // nearer the eye, a little wider
        let wall = min(rect.height * 0.07, 46) * sin(theta) + 3
        let front = rect.minY + depth
        let halfTop = rect.width / 2
        let halfFront = rect.width / 2 * grow
        let tint: Color = clear ? Color(0.85, 0.92, 0.98) : Color(0.06, 0.05, 0.05)
        let body = clear ? 0.10 + 0.10 * sin(theta) : 0.42 + 0.14 * sin(theta)
        let top = Path { p in
            p.move(to: CGPoint(x: rect.midX - halfTop, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.midX + halfTop, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.midX + halfFront, y: front))
            p.addLine(to: CGPoint(x: rect.midX - halfFront, y: front))
            p.closeSubpath()
        }
        let frontWall = Path(CGRect(x: rect.midX - halfFront, y: front, width: halfFront * 2, height: wall))
        // The side walls: thin wedges, nothing at the hinge, a wall's height at the front.
        let sides = Path { p in
            for sign in [-1.0, 1.0] {
                p.move(to: CGPoint(x: rect.midX + sign * halfTop, y: rect.minY))
                p.addLine(to: CGPoint(x: rect.midX + sign * halfFront, y: front))
                p.addLine(to: CGPoint(x: rect.midX + sign * halfFront, y: front + wall))
                p.addLine(to: CGPoint(x: rect.midX + sign * (halfFront - 2), y: front + wall))
                p.closeSubpath()
            }
        }
        let shut = lowered >= 0.999

        ZStack(alignment: .topLeading) {
            if lowered > 0.001 {
                if shut {
                    shutLid(tint: tint, body: body)
                } else {
                    // Its shadow on the deck, cast ahead of the raised front edge.
                    Path(CGRect(x: rect.midX - halfTop + 10, y: front + wall - 6, width: halfTop * 2 - 20,
                                height: max(lift * 0.16, 8)))
                        .fill(.black.opacity(0.30 * sin(theta) + 0.05))
                        .blur(radius: 14)
                    top.fill(tint.opacity(body))
                    // Steeper near the hinge, so it mirrors more there; grazing light along the front.
                    top.fill(LinearGradient(stops: [.init(color: .white.opacity(0.14), location: 0),
                                                    .init(color: .white.opacity(0.03), location: 0.55),
                                                    .init(color: .white.opacity(0.12), location: 0.92),
                                                    .init(color: .white.opacity(0.22), location: 1)],
                                            startPoint: .top, endPoint: .bottom))
                    glare.mask(top)
                    sides.fill(tint.opacity(min(body + 0.25, 0.9)))
                    sides.stroke(.white.opacity(0.35), lineWidth: 0.8)
                    frontWall.fill(tint.opacity(min(body + 0.22, 0.92)))
                    frontWall.fill(LinearGradient(colors: [.white.opacity(0.30), .white.opacity(0.06), .white.opacity(0.14)],
                                                  startPoint: .top, endPoint: .bottom))
                    // Its edges catch the light.
                    Path { p in
                        p.move(to: CGPoint(x: rect.midX - halfFront, y: front))
                        p.addLine(to: CGPoint(x: rect.midX + halfFront, y: front))
                    }
                    .stroke(.white.opacity(0.8), lineWidth: 1.4)
                    Path { p in
                        p.move(to: CGPoint(x: rect.midX - halfFront, y: front + wall))
                        p.addLine(to: CGPoint(x: rect.midX + halfFront, y: front + wall))
                    }
                    .stroke(.white.opacity(0.45), lineWidth: 1)
                    top.stroke(.white.opacity(0.25), lineWidth: 1)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Shut: a smoked box over the whole deck, its walls a lighter rim.
    private func shutLid(tint: Color, body: Double) -> some View {
        let lid = rect.insetBy(dx: -6, dy: -6)
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return ZStack {
            shape.fill(tint.opacity(body + 0.06))
            // Walls seen edge-on round the rim.
            shape.strokeBorder(tint.opacity(0.55), lineWidth: 14)
            shape.inset(by: 14).stroke(.white.opacity(0.20), lineWidth: 1)
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.70), .white.opacity(0.12), .white.opacity(0.4)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.4)
            glare.clipShape(shape)
        }
        .frame(width: lid.width, height: lid.height)
        .shadow(color: .black.opacity(0.35), radius: 16, x: 4, y: 10)
        .position(x: lid.midX, y: lid.midY)
    }

    /// Two soft diagonal streaks of reflected light.
    private var glare: some View {
        ZStack {
            LinearGradient(stops: [.init(color: .clear, location: 0.20), .init(color: .white.opacity(0.20), location: 0.30),
                                   .init(color: .white.opacity(0.07), location: 0.36), .init(color: .clear, location: 0.42),
                                   .init(color: .clear, location: 0.55), .init(color: .white.opacity(0.12), location: 0.60),
                                   .init(color: .clear, location: 0.66)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .frame(width: rect.width + 40, height: rect.height + 40)
        .position(x: rect.midX, y: rect.midY)
    }
}
