import SwiftUI

// The silver paint pen itself: the shapes it draws and the stroke it
// leaves, drawn the way a hand would: one continuous line, a blob of ink
// where the nib lands, the line swelling and thinning a little as it goes,
// and the pen in hand at the line's end while it's being drawn.
// Pure SwiftUI, no app state.

/// A heart drawn in one go: from the dip at the top, round the right lobe,
/// down to the point, up the left lobe and a little past where it began, a
/// touch uneven, as by hand.
struct PenHeartShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let steps = 160
        let start = 0.0, end = 2 * Double.pi + 0.22
        for i in 0...steps {
            let theta = start + (end - start) * Double(i) / Double(steps)
            let wobble = 1 + 0.035 * sin(5 * theta + 1.2) + 0.02 * sin(9 * theta)
            let x = 16 * pow(sin(theta), 3) * wobble
            let y = -(13 * cos(theta) - 5 * cos(2 * theta) - 2 * cos(3 * theta) - cos(4 * theta)) * wobble
            // The curve spans about -17…17 across and -12…17 down.
            let point = CGPoint(x: rect.midX + CGFloat(x) / 34 * rect.width,
                                y: rect.midY + CGFloat(y - 2.5) / 30 * rect.height)
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}

/// A quick tick, as beside a favourite on a tracklist.
struct PenTickShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY + rect.height * 0.05))
        path.addQuadCurve(to: CGPoint(x: rect.minX + rect.width * 0.36, y: rect.maxY),
                          control: CGPoint(x: rect.minX + rect.width * 0.2, y: rect.maxY - rect.height * 0.1))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                          control: CGPoint(x: rect.minX + rect.width * 0.55, y: rect.midY - rect.height * 0.2))
        return path
    }
}

/// How a pen mark is drawn over time: the line in about 0.9 s (a touch
/// slower at the start and the end, as a hand is), then the pen lifts off.
enum PenTiming {
    static let draw = 0.9
    static let lift = 0.3
    static var total: Double { draw + lift }

    /// How far along the line the nib is, `t` seconds in.
    static func progress(_ t: Double) -> Double {
        let x = min(max(t / draw, 0), 1)
        return 0.3 * x + 0.7 * (0.5 - 0.5 * cos(.pi * x))
    }

    /// How far the pen has lifted away (0 = on the paper), `t` seconds in.
    static func penLift(_ t: Double) -> Double {
        min(max((t - draw) / lift, 0), 1)
    }
}

/// The mark in silver paint pen, drawn as far as `progress`, with the pen
/// at the end of the line when `pen` is set (0 = nib on the paper, 1 = lifted
/// away and gone). The view is the shape's frame; the pen reaches outside it.
struct PenStroke<S: Shape>: View {
    let shape: S
    /// The ink's line width.
    let width: CGFloat
    var progress: Double = 1
    var pen: Double? = nil

    private static var samples: Int { 150 }

    var body: some View {
        let margin = width * 11 // room for the pen beyond the shape
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: margin, dy: margin)
            guard rect.width > 0, rect.height > 0 else { return }
            let points = Self.points(of: shape.path(in: rect), width: width)
            let drawn = min(max(progress, 0), 1)
            let tip = Self.point(in: points, at: drawn)
            if drawn > 0 { ink(in: context, rect: rect, points: points, upTo: drawn, tip: tip) }
            if let lift = pen, lift < 1 { penInHand(in: context, at: tip, lift: lift) }
        }
        .padding(-margin)
        .allowsHitTesting(false)
    }

    /// The line, a short segment at a time so its thickness can vary.
    private func ink(in context: GraphicsContext, rect: CGRect, points: [CGPoint],
                     upTo drawn: Double, tip: CGPoint) {
        var context = context
        context.addFilter(.shadow(color: .black.opacity(0.35), radius: width * 0.3, x: 0, y: width * 0.15))
        let n = points.count - 1
        let whole = Int(Double(n) * drawn)
        var segments: [(CGPoint, CGPoint, Double)] = (0..<whole).map {
            (points[$0], points[$0 + 1], Double($0) / Double(n))
        }
        if whole < n { segments.append((points[whole], tip, Double(whole) / Double(n))) }
        let silver = GraphicsContext.Shading.linearGradient(
            Gradient(colors: [.white, Color(white: 0.78), .white.opacity(0.92)]),
            startPoint: CGPoint(x: rect.minX, y: rect.minY), endPoint: CGPoint(x: rect.maxX, y: rect.maxY))
        context.drawLayer { layer in
            for (a, b, f) in segments {
                var line = Path()
                line.move(to: a)
                line.addLine(to: b)
                layer.stroke(line, with: silver,
                             style: StrokeStyle(lineWidth: width * Self.thickness(f), lineCap: .round))
            }
            // The wet paint's highlight.
            layer.translateBy(x: -width * 0.15, y: -width * 0.15)
            for (a, b, f) in segments {
                var line = Path()
                line.move(to: a)
                line.addLine(to: b)
                layer.stroke(line, with: .color(.white.opacity(0.35)),
                             style: StrokeStyle(lineWidth: width * 0.35 * Self.thickness(f), lineCap: .round))
            }
        }
    }

    /// A paint marker held at the line's end, barrel up to the right as in
    /// a right hand; lifting, it rises off the paper and fades.
    private func penInHand(in context: GraphicsContext, at tip: CGPoint, lift: Double) {
        let w = width
        let angle = Angle.degrees(-42 + 6 * sin(progress * .pi * 2))
        let away = CGPoint(x: cos(angle.radians), y: sin(angle.radians))
        let rise = CGFloat(lift)
        var pen = context
        pen.opacity = 1 - lift
        pen.translateBy(x: tip.x + away.x * w * 4 * rise, y: tip.y + away.y * w * 4 * rise - w * 1.5 * rise)
        pen.scaleBy(x: 1 + 0.2 * rise, y: 1 + 0.2 * rise)
        pen.rotate(by: angle)
        // Its shadow on the sleeve, further off as it lifts.
        pen.addFilter(.shadow(color: .black.opacity(0.45 - 0.2 * lift), radius: w * (0.7 + 1.2 * rise),
                              x: -w * (0.5 + rise), y: w * (0.9 + 1.5 * rise)))
        pen.drawLayer { layer in
            // Barrel.
            layer.fill(Path(roundedRect: CGRect(x: w * 2.6, y: -w * 0.95, width: w * 7.5, height: w * 1.9),
                            cornerRadius: w * 0.5),
                       with: .color(Color(white: 0.12)))
            layer.fill(Path(roundedRect: CGRect(x: w * 2.9, y: -w * 0.7, width: w * 6.8, height: w * 0.3),
                            cornerRadius: w * 0.15),
                       with: .color(.white.opacity(0.22)))
            // Metal collar.
            layer.fill(Path(CGRect(x: w * 2.0, y: -w * 0.85, width: w * 0.65, height: w * 1.7)),
                       with: .linearGradient(Gradient(colors: [Color(white: 0.92), Color(white: 0.55)]),
                                             startPoint: CGPoint(x: 0, y: -w), endPoint: CGPoint(x: 0, y: w)))
            // Cone down to the nib.
            var cone = Path()
            cone.move(to: CGPoint(x: w * 0.35, y: -w * 0.32))
            cone.addLine(to: CGPoint(x: w * 2.05, y: -w * 0.78))
            cone.addLine(to: CGPoint(x: w * 2.05, y: w * 0.78))
            cone.addLine(to: CGPoint(x: w * 0.35, y: w * 0.32))
            cone.closeSubpath()
            layer.fill(cone, with: .linearGradient(Gradient(colors: [Color(white: 0.8), Color(white: 0.42)]),
                                                   startPoint: CGPoint(x: 0, y: -w), endPoint: CGPoint(x: 0, y: w)))
            // The silver nib, wet with paint.
            layer.fill(Path(ellipseIn: CGRect(x: -w * 0.5, y: -w * 0.45, width: w * 1.1, height: w * 0.9)),
                       with: .color(Color(white: 0.9)))
        }
    }

    /// Ink thickness along the line: a blob where the nib lands, a gentle
    /// swell and thinning as the hand's pressure changes, easing off at the
    /// end.
    private static func thickness(_ f: Double) -> Double {
        let blob = 1 + 0.25 * exp(-f * 30)
        let pressure = 0.9 + 0.09 * sin(f * 9 + 0.4) + 0.05 * sin(f * 27 + 1.3)
        let taper = f > 0.94 ? 1 - (f - 0.94) * 2.5 : 1
        return blob * pressure * taper
    }

    /// Evenly spaced points along the path (by length), nudged sideways a
    /// hair so the line isn't machine-smooth.
    private static func points(of path: Path, width: CGFloat) -> [CGPoint] {
        let n = samples
        let raw: [CGPoint] = (0...n).map { i in
            path.trimmedPath(from: 0, to: max(Double(i) / Double(n), 0.0005)).currentPoint ?? .zero
        }
        // The waver follows distance along the line, not its share of it, so
        // a short tick isn't more wobbly than a heart.
        var along: CGFloat = 0
        return raw.indices.map { i in
            if i > 0 { along += hypot(raw[i].x - raw[i - 1].x, raw[i].y - raw[i - 1].y) }
            let a = raw[max(i - 1, 0)], b = raw[min(i + 1, n)]
            let dx = b.x - a.x, dy = b.y - a.y
            let length = max(sqrt(dx * dx + dy * dy), 0.0001)
            let s = Double(along / max(width, 0.5))
            let jitter = width * 0.12 * CGFloat(sin(s / 2.6 + 0.7) + 0.5 * sin(s / 1.1))
            return CGPoint(x: raw[i].x - dy / length * jitter, y: raw[i].y + dx / length * jitter)
        }
    }

    private static func point(in points: [CGPoint], at f: Double) -> CGPoint {
        let n = points.count - 1
        let x = f * Double(n)
        let i = min(Int(x), n - 1)
        let r = CGFloat(x - Double(i))
        let a = points[i], b = points[i + 1]
        return CGPoint(x: a.x + (b.x - a.x) * r, y: a.y + (b.y - a.y) * r)
    }
}
