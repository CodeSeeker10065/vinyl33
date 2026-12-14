import SwiftUI

// The song's like / dislike as record-shop marks on the sleeve: a liked song
// gets a round amber hype sticker stamped onto the cover's corner (it peels
// off again when the like is taken back); a disliked one gets a pressing
// plant's REJECT stamp in white ink (it fades away when cleared). The deck's
// own colours: the Keep record's amber, its label's dark brown, white ink.

enum LikeMarkStyle {
    static let amber = Color(red: 0.98, green: 0.72, blue: 0.55)
    static let amberLight = Color(red: 1.0, green: 0.83, blue: 0.69)
    static let amberDeep = Color(red: 0.91, green: 0.61, blue: 0.46)
    static let label = Color(red: 0.14, green: 0.08, blue: 0.07)
    /// Stuck on by hand: never quite straight.
    static let stickerTilt = 9.0
    static let stampTilt = -11.0
}

/// A seal's scalloped edge.
struct ScallopShape: Shape {
    var bumps = 24
    var depth: CGFloat = 0.045

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        var path = Path()
        let steps = bumps * 12
        for step in 0...steps {
            let theta = Double(step) / Double(steps) * 2 * .pi
            let bump = abs(cos(Double(bumps) * theta / 2))
            let r = radius * (1 - depth * (1 - CGFloat(bump)))
            let point = CGPoint(x: center.x + r * CGFloat(cos(theta)),
                                y: center.y + r * CGFloat(sin(theta)))
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}

/// The like sticker: amber seal, a fine inner ring, a thumb and (when big
/// enough to read) LIKED. `outline` draws just its shape in grey — the
/// control's unlit face.
struct HypeSticker: View {
    let diameter: CGFloat
    var outline = false
    var tint: Double = 0.55

    var body: some View {
        let d = diameter
        let worded = d >= 40
        ZStack {
            if outline {
                ScallopShape().stroke(.white.opacity(tint), lineWidth: 1)
            } else {
                ScallopShape().fill(LinearGradient(
                    colors: [LikeMarkStyle.amberLight, LikeMarkStyle.amber, LikeMarkStyle.amberDeep],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
                Circle()
                    .strokeBorder(LikeMarkStyle.label.opacity(0.28), lineWidth: max(d * 0.014, 0.5))
                    .padding(d * 0.12)
            }
            VStack(spacing: d * 0.015) {
                Image(systemName: outline ? "hand.thumbsup" : "hand.thumbsup.fill")
                    .font(.system(size: d * (worded ? 0.27 : 0.44), weight: .bold))
                if worded {
                    Text("LIKED")
                        .font(.system(size: d * 0.115, weight: .heavy, design: .monospaced))
                        .kerning(d * 0.018)
                }
            }
            .foregroundStyle(outline ? Color.white.opacity(tint) : LikeMarkStyle.label)
            .offset(y: worded ? d * 0.02 : 0)
            if !outline {
                // The sticker's sheen, as the record catches the light.
                ScallopShape().fill(LinearGradient(
                    stops: [.init(color: .white.opacity(0.38), location: 0),
                            .init(color: .clear, location: 0.45)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
            }
        }
        .frame(width: d, height: d)
    }
}

/// The dislike stamp: a rubber QC stamp in white ink, worn in places.
/// REJECT when big enough to read, a thumb otherwise.
struct RejectStamp: View {
    let width: CGFloat
    var outline = false
    var tint: Double = 0.55

    var body: some View {
        let w = width
        let h = w * 0.42
        let worded = w >= 48
        let ink = Color.white.opacity(outline ? tint : 0.86)
        ZStack {
            RoundedRectangle(cornerRadius: h * 0.2)
                .strokeBorder(ink, lineWidth: max(h * (worded ? 0.085 : 0.075), 1))
            if worded {
                RoundedRectangle(cornerRadius: h * 0.12)
                    .strokeBorder(ink, lineWidth: max(h * 0.03, 0.5))
                    .padding(h * 0.16)
                Text("REJECT")
                    .font(.system(size: h * 0.40, weight: .heavy, design: .monospaced))
                    .kerning(h * 0.07)
                    .foregroundStyle(ink)
            } else {
                Image(systemName: outline ? "hand.thumbsdown" : "hand.thumbsdown.fill")
                    .font(.system(size: h * 0.62, weight: .bold))
                    .foregroundStyle(ink)
            }
        }
        .frame(width: w, height: h)
        .mask { if outline { Rectangle() } else { InkWear(seed: 33) } }
    }
}

/// Where a rubber stamp didn't quite take: a fixed scatter of tiny gaps.
private struct InkWear: View {
    let seed: UInt64

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
            context.blendMode = .destinationOut
            var rng = seed
            func next() -> CGFloat {
                rng = rng &* 6364136223846793005 &+ 1442695040888963407
                return CGFloat(rng >> 33) / CGFloat(UInt32.max >> 1)
            }
            // Sparse, soft gaps: the ink thins in places rather than
            // leaving holes.
            let count = Int(size.width * size.height / 120)
            let scale = max(size.height / 40, 0.4)
            for _ in 0..<count {
                let r = (0.4 + next() * 1.1) * scale
                let rect = CGRect(x: next() * size.width - r, y: next() * size.height - r,
                                  width: r * 2, height: r * 2)
                context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.25 + next() * 0.45)))
            }
        }
    }
}

// MARK: - On the sleeve

/// The mark on a sleeve's front cover, top-right corner, sized to the
/// sleeve. Stamps on / peels off when the listener clicks (the change comes
/// in an animation); a new song's mark is simply there.
struct SleeveLikeMark: View {
    let status: PlayerState.LikeStatus
    let sleeveSize: CGFloat

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if status == .like {
                Self.sticker(sleeveSize)
                    .transition(.asymmetric(
                        insertion: .modifier(active: StickOn(t: 0), identity: StickOn(t: 1)),
                        removal: .modifier(active: PeelOff(t: 1, size: sleeveSize),
                                           identity: PeelOff(t: 0, size: sleeveSize))))
            }
            if status == .dislike {
                Self.stamp(sleeveSize)
                    .transition(.asymmetric(
                        insertion: .modifier(active: StampDown(t: 0), identity: StampDown(t: 1)),
                        removal: .modifier(active: InkFade(t: 1), identity: InkFade(t: 0))))
            }
        }
        .frame(width: sleeveSize, height: sleeveSize, alignment: .topTrailing)
        .allowsHitTesting(false)
    }

    static func sticker(_ sleeve: CGFloat) -> some View {
        let d = sleeve * 0.155
        return HypeSticker(diameter: d)
            .rotationEffect(.degrees(LikeMarkStyle.stickerTilt))
            .shadow(color: .black.opacity(0.35), radius: max(d * 0.04, 1), y: max(d * 0.03, 0.5))
            .padding(.top, sleeve * 0.05)
            .padding(.trailing, sleeve * 0.05)
    }

    static func stamp(_ sleeve: CGFloat) -> some View {
        RejectStamp(width: sleeve * 0.30)
            .shadow(color: .black.opacity(0.25), radius: 0.6, y: 0.4)
            .rotationEffect(.degrees(LikeMarkStyle.stampTilt))
            .padding(.top, sleeve * 0.08)
            .padding(.trailing, sleeve * 0.05)
    }
}

/// How a 0…1 animation runs through its own ease.
private func smooth(_ x: Double) -> Double {
    let t = min(max(x, 0), 1)
    return t * t * (3 - 2 * t)
}

/// Like: the sticker comes down from just above the cover, presses past
/// flat (a touch under size) as it's rubbed on, then sits. t: 0 → 1.
struct StickOn: ViewModifier, @preconcurrency Animatable {
    var t: Double
    var animatableData: Double { get { t } set { t = newValue } }

    func body(content: Content) -> some View {
        let fall = smooth(t / 0.7)
        let lift = 1 - fall
        let scale = t < 0.7 ? 1.45 - 0.55 * fall : 0.9 + 0.1 * smooth((t - 0.7) / 0.3)
        return content
            .scaleEffect(scale)
            .rotationEffect(.degrees(-12 * lift))
            .shadow(color: .black.opacity(0.35 * lift), radius: 12 * lift, y: 10 * lift)
            .opacity(min(1, t * 3))
    }
}

/// Unlike: peeled off from its top-right edge, toward you, and gone.
/// t: 0 (stuck) → 1 (off).
struct PeelOff: ViewModifier, @preconcurrency Animatable {
    var t: Double
    let size: CGFloat
    var animatableData: Double { get { t } set { t = newValue } }

    func body(content: Content) -> some View {
        let e = smooth(t)
        return content
            .rotation3DEffect(.degrees(-78 * e), axis: (x: 1, y: 1, z: 0),
                              anchor: .bottomLeading, perspective: 0.6)
            .offset(x: size * 0.03 * e, y: -size * 0.08 * e)
            .shadow(color: .black.opacity(0.3 * sin(.pi * min(t * 1.4, 1))),
                    radius: 10 * e, y: 8 * e)
            .opacity(t < 0.45 ? 1 : 1 - smooth((t - 0.45) / 0.4))
    }
}

/// Dislike: the stamp thumps down — it falls in quickly, the ink lands, a
/// tiny give as it's pressed. t: 0 → 1.
struct StampDown: ViewModifier, @preconcurrency Animatable {
    var t: Double
    var animatableData: Double { get { t } set { t = newValue } }

    func body(content: Content) -> some View {
        let fall = min(t / 0.75, 1)
        let scale = t < 0.75 ? 1.3 - 0.33 * fall * fall : 0.97 + 0.03 * smooth((t - 0.75) / 0.25)
        let ink = t < 0.75 ? 0.12 + 0.6 * fall * fall : 1
        return content
            .scaleEffect(scale)
            .opacity(ink)
    }
}

/// The REJECT stamp cleared: its ink fades off the cover. t: 0 → 1.
struct InkFade: ViewModifier, @preconcurrency Animatable {
    var t: Double
    var animatableData: Double { get { t } set { t = newValue } }

    func body(content: Content) -> some View {
        content
            .blur(radius: 2.5 * t)
            .scaleEffect(1 + 0.03 * t)
            .opacity(1 - smooth(t))
    }
}
