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
    /// The symbol turning (repeat all going round), degrees.
    var symbolTurn: Double = 0

    private static let kraft = Color(red: 0.56, green: 0.44, blue: 0.30)
    private static let kraftShade = Color(red: 0.30, green: 0.22, blue: 0.14)
    private static let paper = Color(red: 0.93, green: 0.89, blue: 0.80)
    private static let ink = Color(red: 0.16, green: 0.10, blue: 0.06)

    var body: some View {
        let s = size
        let (u0, u1) = divider.tabSpan
        let tabH = s * tabHeight
        ZStack(alignment: .topLeading) {
            DividerShape(tab: (u0, u1), tabHeight: tabHeight)
                .fill(LinearGradient(colors: [Self.kraft, Self.kraftShade],
                                     startPoint: .top, endPoint: .bottom))
            DividerShape(tab: (u0, u1), tabHeight: tabHeight)
                .stroke(.black.opacity(0.35), lineWidth: max(s * 0.003, 0.8))
            label(height: tabH)
                .frame(width: s * (u1 - u0), height: tabH)
                .offset(x: s * u0, y: tabH * 0.04)
            if divider == .repeatMode {
                // Repeat all on: a loop sticker on the tab's corner, put on
                // as the last record comes round, peeled off when it's off.
                let on = status.text == "ALL"
                LoopSticker(size: tabH * 0.62)
                    .scaleEffect(on ? 1 : 0.4)
                    .opacity(on ? 1 : 0)
                    .animation(on ? .spring(response: 0.32, dampingFraction: 0.5).delay(0.8)
                                  : .easeOut(duration: 0.25), value: on)
                    .position(x: s * u1 - tabH * 0.62, y: tabH * 0.4)
            }
        }
        .frame(width: s, height: s, alignment: .topLeading)
    }

    /// The paper label on the tab: symbol, name, and a badge for the state.
    private func label(height tabH: CGFloat) -> some View {
        // Everything on the label in proportion to the tab.
        let s = tabH / 0.088
        return HStack(spacing: s * 0.014) {
            Image(systemName: divider.symbol)
                .font(.system(size: s * 0.03, weight: .heavy))
                .rotationEffect(.degrees(symbolTurn))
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
        }
        .foregroundStyle(Self.ink)
        .padding(.horizontal, s * 0.016)
        .frame(height: tabH * 0.7)
        .background(
            RoundedRectangle(cornerRadius: s * 0.006)
                .fill(Self.paper)
                .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
        )
        .fixedSize()
        .rotationEffect(.degrees(divider == .shuffle ? -0.8 : 0.6))
    }
}

/// A small round sticker with a loop arrow (repeat all): the queue goes round.
struct LoopSticker: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(Color(red: 0.93, green: 0.89, blue: 0.80))
            Circle().fill(DividerStatus.green).padding(size * 0.08)
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: size * 0.46, weight: .heavy))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .rotationEffect(.degrees(-14))
        .shadow(color: .black.opacity(0.35), radius: size * 0.04, y: size * 0.03)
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
    var symbolTurn: Double = 0

    var animatableData: RecordPose {
        get { pose }
        set { pose = newValue }
    }

    var body: some View {
        DividerFace(divider: divider, status: status, size: camera.size, tabHeight: tabHeight,
                    symbolTurn: symbolTurn)
            .frame(width: camera.size, height: camera.size)
            .projectionEffect(camera.transform(pose))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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

/// A repeatable shuffle (SplitMix64): the same seed riffles the same way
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
