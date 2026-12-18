import SwiftUI

/// The turntable the record sits on. `.original` is the deck as it has
/// always been (the record and arm straight on the blurred cover, no
/// plinth); the others put a plinth, a platter, their own arm and controls
/// round the very same record, sleeve and everything else.
enum Turntable: String, CaseIterable, Identifiable, Sendable {
    case original, silverDJ, whiteSixties, walnutSeventies, suitcase

    var id: String { rawValue }

    var name: String {
        switch self {
        case .original: "Today's deck"
        case .silverDJ: "Silver DJ"
        case .whiteSixties: "White ’60s"
        case .walnutSeventies: "Walnut ’70s"
        case .suitcase: "Suitcase"
        }
    }

    /// The next deck, for the turntable button: one click each, round to
    /// today's deck again.
    var next: Turntable {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }

    /// One line, for the renders.
    var blurb: String {
        switch self {
        case .original: "The record on its own, as always"
        case .silverDJ: "Direct drive, strobe dots, S-shaped arm, pitch slider"
        case .whiteSixties: "Clean white plinth, light wood sides, clear lid"
        case .walnutSeventies: "Warm walnut, brushed aluminium, belt drive"
        case .suitcase: "A small case in turquoise tolex, lid open behind"
        }
    }

    /// The dust cover is clear on the white deck, smoked on the rest.
    var clearLid: Bool { self == .whiteSixties }
}

/// Where a turntable's parts go on the stage, worked out from the record's
/// own spot so the record and sleeve never move.
struct TurntableLayout: Equatable {
    let stage: CGSize
    let discCenter: CGPoint
    let discDiameter: CGFloat
    /// The tonearm's pivot on today's deck.
    let originalPivot: CGPoint

    private var d: CGFloat { discDiameter }

    /// The parts' size against the usual window (1280 × 720: 1).
    var scale: CGFloat { d / 516 }

    /// The plinth (and the dust cover over it). Its top runs off the window,
    /// so the deck reads as a close-up of a real one.
    func plinth(_ t: Turntable) -> CGRect {
        let left = discCenter.x - d * 0.60
        let right = min(discCenter.x + d * 0.87, stage.width - 12)
        let top = t == .suitcase ? discCenter.y - d * 0.58 : discCenter.y - d * 0.75
        let bottom = min(discCenter.y + d * 0.555, stage.height - 4)
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    /// The strip of plinth right of the platter, for the arm and controls.
    func column(_ t: Turntable) -> CGRect {
        let r = plinth(t)
        let left = discCenter.x + platterDiameter(t) / 2 + 8 * scale
        return CGRect(x: left, y: r.minY, width: max(r.maxX - 10 * scale - left, 1), height: r.height)
    }

    /// Too narrow a strip for every control (the smallest windows): the
    /// lesser ones are left off.
    func isCompact(_ t: Turntable) -> Bool { column(t).width < 120 * scale }

    /// The dust cover: over the plinth; on today's deck, over the record
    /// and the arm.
    func lid(_ t: Turntable) -> CGRect {
        guard t == .original else { return plinth(t) }
        let left = discCenter.x - d * 0.54
        let right = min(originalPivot.x + 64, stage.width - 12)
        let top = discCenter.y - d * 0.75
        let bottom = min(discCenter.y + d * 0.545, stage.height - 6)
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    /// The platter, under the record.
    func platterDiameter(_ t: Turntable) -> CGFloat {
        switch t {
        case .original, .suitcase: d
        case .silverDJ: d * 1.072
        case .whiteSixties: d * 1.058
        case .walnutSeventies: d * 1.056
        }
    }

    func pivot(_ t: Turntable) -> CGPoint {
        guard t != .original else { return originalPivot }
        let right = plinth(t).maxX - (t == .whiteSixties ? Self.whiteCheek(d) : 0) - 44 * scale
        return CGPoint(x: min(discCenter.x + d * 0.635, right), y: max(discCenter.y - d * 0.49, 60))
    }

    /// The white deck's light wood ends.
    static func whiteCheek(_ d: CGFloat) -> CGFloat { max(d * 0.07, 22) }

    /// The arm's angle (degrees, as `rotationEffect` turns it, from hanging
    /// straight down) with the needle `needleRadius` from the record's
    /// centre: the same geometry the tonearm itself uses.
    static func armAngle(pivot: CGPoint, discCenter: CGPoint, discRadius: CGFloat,
                         needleRadius: CGFloat) -> (angle: Double, length: CGFloat) {
        let toCenter = CGPoint(x: discCenter.x - pivot.x, y: discCenter.y - pivot.y)
        let pivotDistance = max(hypot(toCenter.x, toCenter.y), 1)
        let armLength = max(pivotDistance - discRadius * 0.22, 60)
        let r = min(max(needleRadius, pivotDistance - armLength + 0.5), pivotDistance + armLength - 0.5)
        let cosAlpha = (pivotDistance * pivotDistance + armLength * armLength - r * r)
            / (2 * pivotDistance * armLength)
        let alpha = acos(min(max(cosAlpha, -1), 1)) * 180 / .pi
        let centerAngle = atan2(-toCenter.x, toCenter.y) * 180 / .pi
        return (centerAngle - alpha, armLength)
    }

    /// A point `distance` along the arm at rest (just off the record).
    func alongRestingArm(_ t: Turntable, _ fraction: CGFloat) -> CGPoint {
        let p = pivot(t)
        let (angle, length) = Self.armAngle(pivot: p, discCenter: discCenter, discRadius: d / 2,
                                            needleRadius: d / 2 * 1.08)
        let a = angle * .pi / 180
        let distance = length * fraction
        return CGPoint(x: p.x - distance * sin(a), y: p.y + distance * cos(a))
    }
}

// MARK: - Small shared pieces

/// The same "random" every time, so a texture never shimmers between draws.
struct DeckRandom: RandomNumberGenerator {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> CGFloat { CGFloat(Double(next() >> 11) / Double(1 << 53)) }
    mutating func range(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * unit() }
}

extension Color {
    init(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) {
        self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
    }
}

/// Fine straight scratches, as on brushed aluminium.
struct BrushedTexture: View {
    var seed: UInt64 = 7
    var vertical = false
    var strength: Double = 1

    var body: some View {
        Canvas { context, size in
            var rng = DeckRandom(seed)
            let across = vertical ? size.width : size.height
            let along = vertical ? size.height : size.width
            let count = Int(across * 1.6)
            for _ in 0..<count {
                let pos = rng.range(0, across)
                let start = rng.range(-along * 0.2, along * 0.6)
                let length = rng.range(along * 0.3, along * 1.1)
                let light = rng.unit() > 0.5
                let alpha = rng.range(0.02, 0.09) * strength
                var path = Path()
                if vertical {
                    path.move(to: CGPoint(x: pos, y: start))
                    path.addLine(to: CGPoint(x: pos, y: start + length))
                } else {
                    path.move(to: CGPoint(x: start, y: pos))
                    path.addLine(to: CGPoint(x: start + length, y: pos))
                }
                context.stroke(path, with: .color(light ? .white.opacity(alpha) : .black.opacity(alpha * 0.8)),
                               lineWidth: rng.range(0.4, 1.1))
            }
        }
        .allowsHitTesting(false)
    }
}

/// Wood grain: long wavy fibres, a few darker figure lines.
struct WoodGrain: View {
    var seed: UInt64 = 3
    var base: Color
    var dark: Color
    var light: Color
    var vertical = false
    var figure: CGFloat = 1

    var body: some View {
        Canvas { context, size in
            var rng = DeckRandom(seed)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(base))
            let across = vertical ? size.width : size.height
            let along = vertical ? size.height : size.width
            // Broad bands of colour first.
            for _ in 0..<Int(across / 14) {
                let pos = rng.range(-10, across + 10)
                let width = rng.range(6, 30)
                let tone = rng.unit() > 0.5 ? dark : light
                let rect = vertical ? CGRect(x: pos, y: 0, width: width, height: along)
                                    : CGRect(x: 0, y: pos, width: along, height: width)
                context.fill(Path(rect), with: .color(tone.opacity(rng.range(0.10, 0.28))))
            }
            // Then the fibres.
            let lines = Int(across * 0.9)
            for _ in 0..<lines {
                let pos = rng.range(0, across)
                let amp = rng.range(0.5, 6) * figure
                let wave = rng.range(80, 420)
                let phase = rng.range(0, 6.28)
                let tone = rng.unit() > 0.35 ? dark : light
                var path = Path()
                var t: CGFloat = -10
                var first = true
                while t <= along + 10 {
                    let offset = pos + amp * sin(t / wave * 6.28 + phase)
                        + amp * 0.4 * sin(t / (wave * 0.37) + phase * 1.7)
                    let p = vertical ? CGPoint(x: offset, y: t) : CGPoint(x: t, y: offset)
                    if first { path.move(to: p); first = false } else { path.addLine(to: p) }
                    t += 8
                }
                context.stroke(path, with: .color(tone.opacity(rng.range(0.10, 0.45))),
                               lineWidth: rng.range(0.4, 1.6))
            }
            // A few pores.
            for _ in 0..<Int(across * along / 260) {
                let p = CGPoint(x: rng.range(0, size.width), y: rng.range(0, size.height))
                let l = rng.range(1.5, 5)
                let r = vertical ? CGRect(x: p.x, y: p.y, width: 0.8, height: l)
                                 : CGRect(x: p.x, y: p.y, width: l, height: 0.8)
                context.fill(Path(r), with: .color(dark.opacity(0.35)))
            }
        }
        .allowsHitTesting(false)
    }
}

/// A round knob seen from above: knurled edge, a cap that catches the light.
struct MetalKnob: View {
    var diameter: CGFloat
    var cap: [Color] = [Color(white: 0.95), Color(white: 0.62)]
    var edge = Color(white: 0.35)
    var ridges = 48
    var pointer: Color = Color(white: 0.15)
    var pointerAngle: Double = -40

    var body: some View {
        ZStack {
            Circle().fill(edge)
            Canvas { context, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                let r = size.width / 2
                for i in 0..<ridges {
                    let a = Double(i) / Double(ridges) * 2 * .pi
                    var p = Path()
                    p.move(to: CGPoint(x: c.x + cos(a) * r * 0.80, y: c.y + sin(a) * r * 0.80))
                    p.addLine(to: CGPoint(x: c.x + cos(a) * r * 0.99, y: c.y + sin(a) * r * 0.99))
                    context.stroke(p, with: .color(.white.opacity(i % 2 == 0 ? 0.30 : 0.0)), lineWidth: 1)
                    context.stroke(p, with: .color(.black.opacity(i % 2 == 1 ? 0.30 : 0.0)), lineWidth: 1)
                }
            }
            Circle()
                .fill(AngularGradient(colors: [cap[0], cap[1], cap[0], cap[1], cap[0]], center: .center,
                                      angle: .degrees(-30)))
                .padding(diameter * 0.12)
            Circle()
                .fill(RadialGradient(colors: [.white.opacity(0.45), .clear], center: UnitPoint(x: 0.35, y: 0.3),
                                     startRadius: 0, endRadius: diameter * 0.4))
                .padding(diameter * 0.12)
            Capsule()
                .fill(pointer)
                .frame(width: max(diameter * 0.06, 1.5), height: diameter * 0.28)
                .offset(y: -diameter * 0.22)
                .rotationEffect(.degrees(pointerAngle))
        }
        .frame(width: diameter, height: diameter)
        .shadow(color: .black.opacity(0.45), radius: diameter * 0.08, x: diameter * 0.04, y: diameter * 0.07)
    }
}

/// Small printed lettering on a deck.
struct DeckLabel: View {
    let text: String
    var size: CGFloat = 8
    var color: Color = Color(white: 0.2)
    var weight: Font.Weight = .semibold
    var kerning: CGFloat = 1.2

    init(_ text: String, size: CGFloat = 8, color: Color = Color(white: 0.2),
         weight: Font.Weight = .semibold, kerning: CGFloat = 1.2) {
        (self.text, self.size, self.color, self.weight, self.kerning) = (text, size, color, weight, kerning)
    }

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: weight, design: .default))
            .kerning(kerning)
            .foregroundStyle(color)
            .fixedSize()
    }
}
