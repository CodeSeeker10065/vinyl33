import SwiftUI

// Shuffle and repeat live in the Up next crate as two record-shop dividers:
// kraft cards standing at the back of the bin, behind the records, leaning
// the way they do, with a tab poking up above them. The tab carries a paper
// label (the front wall's paper and ink) naming the divider and its state.
// Click a tab to press YouTube Music's own shuffle or repeat.

enum CrateDivider: CaseIterable {
    case shuffle, repeatMode

    /// Standing behind the deepest record drawn (depth 6 sits at -0.30,
    /// the packed spacing is 0.05), shuffle in front, repeat behind it.
    /// A little taller than a record, so only the tab clears the stack.
    func pose(lift: Double, fit: Fit) -> RecordPose {
        RecordPose(y: lift - fit.sink, z: self == .shuffle ? -0.355 : -0.40,
                   tilt: CrateDivider.lean, scale: CrateDivider.height)
    }

    static let lean = 12.0     // the packed records' lean
    static let height = 1.10   // in record sizes, tab included

    /// How the dividers fit this crate: the tab's height (a fraction of the
    /// card: about 18–26 pt, whatever the crate's size), and how far they
    /// sink into the bin so no tab rises into the deck's controls above.
    struct Fit {
        var tabHeight: CGFloat = 0.088
        var sink: Double = 0
    }

    /// The highest a tab may reach on screen (the deck's mode switcher
    /// ends above it).
    static let topLimit: CGFloat = 44

    static func fit(camera: CrateCamera) -> Fit {
        let card = camera.size * CGFloat(height)
        var fit = Fit(tabHeight: min(max(0.088, 18 / card), 26 / card))
        // The highest tab corner on screen (the view leans, so check both).
        func top(_ sink: Double) -> CGFloat {
            var trial = fit
            trial.sink = sink
            return allCases.flatMap { $0.tabQuad(camera: camera, lift: 0, fit: trial) }
                .map(\.y).min() ?? 0
        }
        let atRest = top(0)
        if atRest < topLimit {
            let perUnit = top(0.1) - atRest // points lower per 0.1 sunk
            if perUnit > 0 { fit.sink = min(0.1 * Double((topLimit - atRest) / perUnit), 0.2) }
        }
        return fit
    }

    /// The tab, as fractions of the card (u across, v down from the top):
    /// shuffle's on the left, repeat's on the right, as dividers stagger.
    var tabSpan: (CGFloat, CGFloat) {
        self == .shuffle ? (0.06, 0.50) : (0.50, 0.94)
    }

    var title: String { self == .shuffle ? "SHUFFLE" : "REPEAT" }

    var symbol: String { self == .shuffle ? "shuffle" : "repeat" }

    /// The tab's outline on screen (for clicks), at this pose.
    func tabQuad(camera: CrateCamera, lift: Double, fit: Fit) -> [CGPoint] {
        let s = camera.size, pose = pose(lift: lift, fit: fit)
        let (u0, u1) = tabSpan
        let h = s * fit.tabHeight
        return [camera.project(pose, u: s * u0, v: 0), camera.project(pose, u: s * u1, v: 0),
                camera.project(pose, u: s * u1, v: h), camera.project(pose, u: s * u0, v: h)]
    }
}

/// What a divider's tab says about its state.
struct DividerStatus: Equatable {
    var text: String
    var lit: Bool
    var color: Color

    static let green = Color(red: 0.22, green: 0.48, blue: 0.30)
    static let red = Color(red: 0.80, green: 0.25, blue: 0.18)
    static let grey = Color(white: 0.45)

    @MainActor
    static func of(_ divider: CrateDivider, state: PlayerState) -> DividerStatus? {
        switch divider {
        case .shuffle:
            switch state.shuffleMode {
            case .unavailable: nil
            case .on: DividerStatus(text: "ON", lit: true, color: green)
            case .off: DividerStatus(text: "OFF", lit: false, color: grey)
            }
        case .repeatMode:
            switch state.repeatMode {
            case .unavailable: nil
            case .all: DividerStatus(text: "ALL", lit: true, color: green)
            // The red of NOW SPINNING: it's that record that comes round.
            case .one: DividerStatus(text: "ONE", lit: true, color: red)
            case .off: DividerStatus(text: "OFF", lit: false, color: grey)
            }
        }
    }
}

/// The card itself, drawn flat in a record-sized square (the tab at the
/// top, the card's foot at the bottom), for the camera to stand in the bin.
struct DividerFace: View {
    let divider: CrateDivider
    let status: DividerStatus
    let size: CGFloat
    let tabHeight: CGFloat

    var body: some View {
        KraftCard(tab: divider.tabSpan, tabHeight: tabHeight, size: size) {
            label(height: size * tabHeight)
        }
    }

    /// The paper label on the tab: symbol, name, and a badge for the state.
    private func label(height tabH: CGFloat) -> some View {
        // Everything on the label in proportion to the tab.
        let s = tabH / 0.088
        return HStack(spacing: s * 0.014) {
            Image(systemName: divider.symbol)
                .font(.system(size: s * 0.03, weight: .heavy))
            Text(divider.title)
                .font(.system(size: s * 0.03, weight: .heavy, design: .monospaced))
                .kerning(s * 0.005)
                .fixedSize()
            Text(status.text)
                .font(.system(size: s * 0.024, weight: .heavy, design: .monospaced))
                .kerning(s * 0.003)
                .foregroundStyle(.white)
                .padding(.horizontal, s * 0.012)
                .padding(.vertical, s * 0.003)
                .background(Capsule().fill(status.color))
                .fixedSize()
                .id(status.text)
                .transition(.asymmetric(insertion: .scale(scale: 0.6).combined(with: .opacity),
                                        removal: .opacity))
                .overlay {
                    if divider == .repeatMode {
                        // Repeat all on: a loop arrow drawn round the stamp in
                        // silver paint pen; rubbed out when repeat all goes off.
                        LoopPenMark(marked: status.text == "ALL", width: max(s * 0.006, 1.1))
                            .frame(width: s * 0.112, height: s * 0.07)
                            .rotationEffect(.degrees(-5))
                    }
                }
        }
        .tabPaper(height: tabH)
        .rotationEffect(.degrees(divider == .shuffle ? -0.8 : 0.6))
    }
}

/// The kraft card itself, its tab carrying `label`, flat in a record-sized
/// square (What's New's divider is cut from the same card).
struct KraftCard<Label: View>: View {
    /// The tab's ends, as fractions of the card's width.
    let tab: (CGFloat, CGFloat)
    /// A fraction of the card's height.
    let tabHeight: CGFloat
    let size: CGFloat
    @ViewBuilder let label: Label

    private let kraft = Color(red: 0.56, green: 0.44, blue: 0.30)
    private let kraftShade = Color(red: 0.30, green: 0.22, blue: 0.14)

    var body: some View {
        let s = size
        let tabH = s * tabHeight
        ZStack(alignment: .topLeading) {
            DividerShape(tab: tab, tabHeight: tabHeight)
                .fill(LinearGradient(colors: [kraft, kraftShade], startPoint: .top, endPoint: .bottom))
            DividerShape(tab: tab, tabHeight: tabHeight)
                .stroke(.black.opacity(0.35), lineWidth: max(s * 0.003, 0.8))
            label
                .frame(width: s * (tab.1 - tab.0), height: tabH)
                .offset(x: s * tab.0, y: tabH * 0.04)
        }
        .frame(width: s, height: s, alignment: .topLeading)
    }
}

extension View {
    /// Printed on the paper label of a divider's tab, `tabH` high.
    func tabPaper(height tabH: CGFloat) -> some View {
        let s = tabH / 0.088 // as `DividerFace.label`
        return foregroundStyle(CrateInk.ink)
            .padding(.horizontal, s * 0.016)
            .frame(height: tabH * 0.7)
            .background(
                RoundedRectangle(cornerRadius: s * 0.006)
                    .fill(CrateInk.paper)
                    .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
            )
            .fixedSize()
    }
}

// MARK: - Repeat all: a loop drawn on the tab

/// Repeat all's mark: a loop arrow (↻) drawn on the REPEAT tab with a
/// silver paint pen, the way the like heart is drawn on a sleeve; it's
/// traced in one stroke behind a small pen tip and rubbed out when repeat
/// all goes off.
@MainActor
enum LoopPen {
    static let drawTime = 0.8
    static let rubTime = 0.55
    /// Snapshot hook: the mark held at one point (drawn, rubbed out).
    static var debugPose: (drawn: Double, rub: Double)?
}

/// A loop arrow drawn in one go: round clockwise (an oval filling the
/// frame) from the top right to just short of where it began, then the
/// arrowhead flicked on (out to one barb, back, out to the other), a touch
/// uneven, as by hand.
struct LoopPenShape: Shape {
    static func points(in rect: CGRect) -> [CGPoint] {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let rx = Double(rect.width) * 0.45, ry = Double(rect.height) * 0.42
        let a0 = -Double.pi * 0.3, a1 = a0 + Double.pi * 1.72
        var points: [CGPoint] = []
        let steps = 96
        for i in 0...steps {
            let a = a0 + (a1 - a0) * Double(i) / Double(steps)
            let wobble = 1 + 0.035 * sin(3 * a + 0.7) + 0.015 * sin(7 * a)
            points.append(CGPoint(x: c.x + rx * wobble * cos(a), y: c.y + ry * wobble * sin(a)))
        }
        // The arrowhead: barbs back along the way it came, either side.
        let end = points[points.count - 1], before = points[points.count - 4]
        let run = max(hypot(before.x - end.x, before.y - end.y), 0.0001)
        let back = (x: Double(before.x - end.x) / run, y: Double(before.y - end.y) / run)
        let r = min(rx, ry) * 1.15
        func barb(_ turn: Double, _ length: Double) -> CGPoint {
            let c: Double = cos(turn), s: Double = sin(turn)
            let dx = Double(back.x) * c - Double(back.y) * s
            let dy = Double(back.x) * s + Double(back.y) * c
            return CGPoint(x: Double(end.x) + length * dx, y: Double(end.y) + length * dy)
        }
        let outer = barb(0.62, r * 0.62), inner = barb(-0.58, r * 0.56)
        func line(_ from: CGPoint, _ to: CGPoint) {
            for i in 1...10 {
                let t = Double(i) / 10
                points.append(CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t))
            }
        }
        line(end, outer)
        line(outer, end)
        line(end, inner)
        return points
    }

    /// Where the pen is when `fraction` of the stroke is drawn.
    static func point(at fraction: Double, in rect: CGRect) -> CGPoint {
        let points = points(in: rect)
        var lengths = [0.0]
        for (a, b) in zip(points, points.dropFirst()) {
            lengths.append(lengths[lengths.count - 1] + hypot(b.x - a.x, b.y - a.y))
        }
        let target = lengths[lengths.count - 1] * min(max(fraction, 0), 1)
        guard let i = lengths.firstIndex(where: { $0 >= target }), i > 0 else { return points[0] }
        let t = (target - lengths[i - 1]) / max(lengths[i] - lengths[i - 1], 0.0001)
        return CGPoint(x: points[i - 1].x + (points[i].x - points[i - 1].x) * t,
                       y: points[i - 1].y + (points[i].y - points[i - 1].y) * t)
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addLines(Self.points(in: rect))
        return path
    }
}

/// Silver paint pen (the like heart's look): bright, slightly metallic, a
/// hair of shadow. `drawn` runs the pen along the loop, its tip showing
/// while it goes; `rub` smears it sideways, thins it, and it's gone.
struct LoopPenInk: View {
    let drawn: Double
    let width: CGFloat
    var rub: Double = 0

    var body: some View {
        let shape = LoopPenShape()
        ZStack {
            shape.trim(from: 0, to: drawn)
                .stroke(LinearGradient(colors: [.white, Color(white: 0.78), .white.opacity(0.92)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            // The paint's wet highlight.
            shape.trim(from: 0, to: drawn)
                .stroke(.white.opacity(0.35), style: StrokeStyle(lineWidth: width * 0.35, lineCap: .round))
                .offset(x: -width * 0.15, y: -width * 0.15)
        }
        .shadow(color: .black.opacity(0.35), radius: width * 0.3, y: width * 0.15)
        .overlay {
            if drawn > 0, drawn < 1 {
                GeometryReader { geo in
                    PenTip(width: width)
                        .position(LoopPenShape.point(at: drawn, in: CGRect(origin: .zero, size: geo.size)))
                        .opacity(min(drawn * 12, (1 - drawn) * 12, 1))
                }
            }
        }
        .blur(radius: width * 0.9 * rub)
        .scaleEffect(x: 1 + 0.12 * rub, y: 1 - 0.04 * rub)
        .offset(x: width * 2 * sin(rub * .pi * 3) * rub)
        .opacity(1 - rub)
    }
}

/// The paint pen's tip at the stroke's end: a silver nib, the dark barrel
/// leaning off up to the right.
private struct PenTip: View {
    let width: CGFloat

    var body: some View {
        ZStack {
            Capsule()
                .fill(Color(white: 0.1))
                .frame(width: width * 2.2, height: width * 9)
                .overlay(Capsule().stroke(.white.opacity(0.25), lineWidth: max(width * 0.2, 0.5)))
                .offset(y: -width * 4.8)
                .rotationEffect(.degrees(38))
            Circle()
                .fill(Color(white: 0.88))
                .frame(width: width * 1.3, height: width * 1.3)
        }
        .shadow(color: .black.opacity(0.4), radius: width * 0.5, y: width * 0.3)
    }
}

/// One pose of the loop, for its transitions: drawn on when it appears,
/// rubbed out when it goes.
private struct LoopPenPose: ViewModifier, @preconcurrency Animatable {
    let width: CGFloat
    var drawn: Double
    var rub: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(drawn, rub) }
        set { drawn = newValue.first; rub = newValue.second }
    }

    func body(content: Content) -> some View {
        content.overlay { LoopPenInk(drawn: drawn, width: width, rub: rub) }
    }
}

/// The loop, there while `marked`: drawn on when it turns on (in the pen's
/// own time), rubbed out when it turns off; there from the start, it's
/// simply drawn.
struct LoopPenMark: View {
    let marked: Bool
    let width: CGFloat

    var body: some View {
        ZStack {
            if let pose = LoopPen.debugPose {
                Color.clear.modifier(LoopPenPose(width: width, drawn: pose.drawn, rub: pose.rub))
            } else if marked {
                Color.clear
                    .modifier(LoopPenPose(width: width, drawn: 1, rub: 0))
                    .transition(.asymmetric(
                        insertion: .modifier(active: LoopPenPose(width: width, drawn: 0, rub: 0),
                                             identity: LoopPenPose(width: width, drawn: 1, rub: 0)),
                        removal: .modifier(active: LoopPenPose(width: width, drawn: 1, rub: 1),
                                           identity: LoopPenPose(width: width, drawn: 1, rub: 0))))
            }
        }
        .animation(marked ? .easeInOut(duration: LoopPen.drawTime) : .easeOut(duration: LoopPen.rubTime),
                   value: marked)
        .allowsHitTesting(false)
    }
}

/// A divider card: the body, with a tab with slanted sides on its top edge.
private struct DividerShape: Shape {
    let tab: (CGFloat, CGFloat)
    let tabHeight: CGFloat

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        let top = h * tabHeight
        let x0 = w * tab.0, x1 = w * tab.1
        let slant = top * 0.6, r = top * 0.3
        var p = Path()
        p.move(to: CGPoint(x: 0, y: top))
        p.addLine(to: CGPoint(x: x0, y: top))
        p.addLine(to: CGPoint(x: x0 + slant - r * 0.4, y: r * 0.6))
        p.addQuadCurve(to: CGPoint(x: x0 + slant + r, y: 0), control: CGPoint(x: x0 + slant, y: 0))
        p.addLine(to: CGPoint(x: x1 - slant - r, y: 0))
        p.addQuadCurve(to: CGPoint(x: x1 - slant + r * 0.4, y: r * 0.6), control: CGPoint(x: x1 - slant, y: 0))
        p.addLine(to: CGPoint(x: x1, y: top))
        p.addLine(to: CGPoint(x: w, y: top))
        p.addLine(to: CGPoint(x: w, y: h))
        p.addLine(to: CGPoint(x: 0, y: h))
        p.closeSubpath()
        return p
    }
}

/// A divider placed by the camera, like the records (animatable, so a
/// hover lift is projected frame by frame).
struct ProjectedDivider: View, @preconcurrency Animatable {
    var pose: RecordPose
    let camera: CrateCamera
    let divider: CrateDivider
    let status: DividerStatus
    let tabHeight: CGFloat

    var animatableData: RecordPose {
        get { pose }
        set { pose = newValue }
    }

    var body: some View {
        DividerFace(divider: divider, status: status, size: camera.size, tabHeight: tabHeight)
            .stood(at: pose, by: camera)
    }
}

/// Repeat one: a wooden clothes peg clipped on the top edge of the record
/// spinning now: hold this one. Its two jaws open about the spring.
struct RepeatPeg: View {
    let size: CGFloat
    /// Jaws apart (0 shut, 1 wide open).
    var open: Double = 0

    var body: some View {
        let w = size * 0.05, h = size * 0.2
        let wood = LinearGradient(colors: [Color(red: 0.86, green: 0.70, blue: 0.48),
                                           Color(red: 0.66, green: 0.48, blue: 0.30)],
                                  startPoint: .leading, endPoint: .trailing)
        // Squeezing the top opens the jaws at the bottom (on the sleeve).
        let angle = 9 * open
        let pivot = UnitPoint(x: 0.5, y: 0.47)
        ZStack {
            HStack(spacing: w * 0.08) {
                UnevenRoundedRectangle(topLeadingRadius: w * 0.3, bottomLeadingRadius: w * 0.3)
                    .fill(wood)
                    .frame(width: w * 0.46, height: h)
                    .rotationEffect(.degrees(angle), anchor: UnitPoint(x: 1, y: pivot.y))
                UnevenRoundedRectangle(bottomTrailingRadius: w * 0.3, topTrailingRadius: w * 0.3)
                    .fill(wood)
                    .brightness(-0.06)
                    .frame(width: w * 0.46, height: h)
                    .rotationEffect(.degrees(-angle), anchor: UnitPoint(x: 0, y: pivot.y))
            }
            Capsule()
                .fill(LinearGradient(colors: [Color(white: 0.85), Color(white: 0.5)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: w * 1.25, height: h * 0.09)
                .offset(y: h * 0.02)
        }
        .frame(width: w * 1.3, height: h)
        .shadow(color: .black.opacity(0.5), radius: size * 0.01, y: size * 0.006)
    }
}

/// The peg where it is on the record (in the sleeve's own coordinates),
/// with the snap's little burst as it shuts.
struct PlacedPeg: View {
    let peg: PegPose
    let size: CGFloat

    var body: some View {
        ZStack {
            if let snap = peg.snap {
                // Three short strokes flicking out from the jaws.
                ForEach(0..<3, id: \.self) { i in
                    Capsule()
                        .fill(Color(red: 1, green: 0.93, blue: 0.78))
                        .frame(width: size * 0.008, height: size * 0.035 * (1 - snap * 0.5))
                        .offset(y: -size * (0.055 + 0.05 * snap))
                        .rotationEffect(.degrees(Double(i - 1) * 38))
                        .offset(y: size * 0.04)
                        .opacity(1 - snap)
                }
            }
            RepeatPeg(size: size, open: peg.open)
                .rotationEffect(.degrees(peg.angle))
        }
        .opacity(peg.opacity)
        .position(x: size * (0.74 + peg.dx), y: size * (0.02 + peg.dy))
    }
}

/// A screen-space outline, for a tab's click and hover area.
struct QuadShape: Shape {
    let points: [CGPoint]

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addLines(points)
        p.closeSubpath()
        return p
    }
}

extension RecordPose {
    /// This pose as a change, `t` of the way (a jolt's swing, a blend).
    func scaled(_ t: Double) -> RecordPose {
        var pose = self
        pose.scale(by: t)
        return pose
    }
}

/// A repeatable shuffle (SplitMix64): the same seed shuffles the same way
/// at every stage of one shuffle.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
