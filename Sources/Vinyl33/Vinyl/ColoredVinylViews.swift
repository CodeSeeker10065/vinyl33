import AppKit
import SwiftUI

/// Hands its content the record's pressing (nil: classic black), worked
/// out from the cover in a task, never in the body (the deck runs it 30
/// times a second). Until a new cover is analysed, the last pressing stays,
/// so a record doesn't flash black between songs.
struct PressingReader<Content: View>: View {
    enum Source {
        /// The deck's cover, already loaded.
        case image(NSImage?)
        /// A queue song's artwork URL string.
        case artwork(String)
    }

    let source: Source
    let title: String
    @ViewBuilder let content: (VinylPressing?) -> Content

    @AppStorage(Settings.coloredVinylKey) private var colored = true
    @AppStorage(Settings.vinylLooksKey) private var looksChoice = ""
    @AppStorage(Settings.vinylRareStayRareKey) private var rareStayRare = true
    @AppStorage(Settings.vinylLookModeKey) private var lookMode = VinylLookMode.mix.rawValue
    @AppStorage(Settings.vinylOneLookKey) private var oneLook = VinylLookChoice.defaultOne.rawValue
    @State private var shown: VinylPressing?

    var body: some View {
        let pressing = colored ? (known ?? shown) : nil
        content(pressing)
            .animation(.easeInOut(duration: 0.6), value: pressing)
            .task(id: taskID) { await prepare() }
    }

    /// The ticked mix, or the one look every record is pressed in.
    private var mix: Set<VinylLook> {
        VinylLookChoice(mode: lookMode, ticked: looksChoice, one: oneLook).looks
    }

    private var picture: NSImage? {
        switch source {
        case .image(let image): image
        case .artwork(let artwork): VinylPalette.shared.image(forArtwork: artwork)
        }
    }

    /// nil: not analysed yet; .some(nil): pressed black.
    private var known: VinylPressing?? {
        let palette = VinylPalette.shared
        let colors: CoverColors? = switch source {
        case .image(let image): image.flatMap { palette.colors(for: $0) }
        case .artwork(let artwork): palette.colors(forArtwork: artwork)
        }
        guard let colors else { return hasCover ? nil : .some(nil) }
        return .some(VinylPressing.make(colors: colors, title: title, mix: mix, weighted: rareStayRare,
                                              picture: picture))
    }

    private var hasCover: Bool {
        switch source {
        case .image(let image): image != nil
        case .artwork(let artwork): !artwork.isEmpty
        }
    }

    private var taskID: String {
        let cover = switch source {
        case .image(let image): image.map { "\(UInt(bitPattern: ObjectIdentifier($0)))" } ?? "-"
        case .artwork(let artwork): artwork
        }
        return "\(colored)|\(lookMode)|\(oneLook)|\(looksChoice)|\(rareStayRare)|\(cover)|\(title)"
    }

    private func prepare() async {
        guard colored else { return }
        let palette = VinylPalette.shared
        let colors: CoverColors? = switch source {
        case .image(let image): image.map { palette.analyze($0) }
        case .artwork(let artwork): await palette.analyze(artwork: artwork)
        }
        let pressing = colors.flatMap {
            VinylPressing.make(colors: $0, title: title, mix: mix, weighted: rareStayRare,
                               picture: picture)
        }
        if let pressing { await palette.prepareTexture(for: pressing) }
        shown = pressing
    }
}

// MARK: - The disc

/// The pressed vinyl under the label: its fill or pattern, the depth of
/// the rim, and the grooves. Turns with the record.
struct PressedVinylBody: View {
    let pressing: VinylPressing
    let diameter: CGFloat

    private var small: Bool { diameter < 160 }

    var body: some View {
        ZStack {
            fill
            // Thickness: light travels through more vinyl at the rim.
            if look.depth > 0 {
                Circle().fill(RadialGradient(stops: [
                    .init(color: .clear, location: 0.5),
                    .init(color: .black.opacity(look.depth * 0.3), location: 0.86),
                    .init(color: .black.opacity(look.depth), location: 1.0),
                ], center: .center, startRadius: 0, endRadius: diameter / 2))
            }
            if diameter > 90 {
                GrooveRings(count: Int(min(diameter / 5, 90)), inner: 0.215, outer: 0.475)
                    .stroke(.black.opacity(look.darkGrooves), lineWidth: 0.6)
                GrooveRings(count: Int(min(diameter / 10, 45)), inner: 0.218, outer: 0.472)
                    .stroke(.white.opacity(look.lightGrooves), lineWidth: 0.5)
            }
            // The rim's edge catches the light.
            Circle()
                .strokeBorder(.white.opacity(look.rim), lineWidth: max(0.5, diameter * 0.0025))
        }
        .frame(width: diameter, height: diameter)
        .background {
            if pressing.look == .glow {
                // Glow in the dark: a soft luminous halo round the disc.
                Circle()
                    .fill(RadialGradient(stops: [
                        .init(color: glowGreen.opacity(0.45), location: 0.80),
                        .init(color: glowGreen.opacity(0.0), location: 1.0),
                    ], center: .center, startRadius: 0, endRadius: diameter * 0.6))
                    .frame(width: diameter * 1.2, height: diameter * 1.2)
            }
        }
    }

    private var look: LookFinish { LookFinish(pressing.look) }
    private var glowGreen: Color { Color(hue: 0.29, saturation: 0.45, brightness: 1) }
    private var r: CGFloat { diameter / 2 }

    @ViewBuilder private var fill: some View {
        let base = pressing.base
        switch pressing.look {
        case .black:
            Circle().fill(Color(white: 0.06))
        case .translucent:
            // Tinted and see-through: lighter where light comes through.
            Circle().fill(RadialGradient(stops: [
                .init(color: base.color(saturation: 0.9, brightness: 1.2).opacity(0.80), location: 0.38),
                .init(color: base.color(brightness: 1.0).opacity(0.84), location: 0.72),
                .init(color: base.color(saturation: 1.1, brightness: 0.62).opacity(0.92), location: 1.0),
            ], center: .center, startRadius: 0, endRadius: r))
        case .opaque:
            // Matte pastel: the cover's colour, chalky and solid.
            let pastel = VinylTone(hue: base.hue, saturation: min(base.saturation * 0.42, 0.42),
                                   brightness: 0.94)
            Circle().fill(RadialGradient(colors: [pastel.color(brightness: 1.02),
                                                  pastel.color(brightness: 0.92)],
                                         center: .center, startRadius: r * 0.4, endRadius: r))
        case .clear:
            Circle().fill(RadialGradient(stops: [
                .init(color: .white.opacity(0.10), location: 0.4),
                .init(color: .white.opacity(0.16), location: 0.85),
                .init(color: .white.opacity(0.30), location: 1.0),
            ], center: .center, startRadius: 0, endRadius: r))
        case .iridescent:
            // A clear-silver base; the rainbow is light (PressedVinylLight).
            Circle().fill(RadialGradient(stops: [
                .init(color: Color(white: 0.85).opacity(0.38), location: 0.4),
                .init(color: Color(white: 0.75).opacity(0.46), location: 1.0),
            ], center: .center, startRadius: 0, endRadius: r))
        case .glow:
            let green = VinylTone(hue: 0.29, saturation: 0.36, brightness: 0.96)
            Circle().fill(RadialGradient(colors: [green.color(brightness: 1.04),
                                                  green.color(saturation: 1.15, brightness: 0.9)],
                                         center: .center, startRadius: r * 0.4, endRadius: r))
        case .halfHalf:
            let (a, b) = halves
            Circle().fill(AngularGradient(stops: [
                .init(color: a, location: 0), .init(color: a, location: 0.499),
                .init(color: b, location: 0.501), .init(color: b, location: 1),
            ], center: .center, angle: .degrees(Double(pressing.seed % 180))))
        case .triColor:
            Circle().fill(AngularGradient(stops: wedgeStops, center: .center,
                                          angle: .degrees(Double(pressing.seed % 360))))
        case .halo:
            haloFill
        case .picture:
            if let picture = pressing.picture {
                Image(nsImage: picture)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: diameter, height: diameter)
                    .clipShape(Circle())
            }
        default:
            // Patterned looks: their texture, or the plain colour meanwhile.
            if let texture = VinylPalette.shared.texture(for: pressing) {
                Image(decorative: small ? texture.small : texture.large, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: diameter, height: diameter)
            } else {
                Circle().fill(base.color.opacity(0.85))
            }
        }
    }

    /// Black and cream, the cover's colour and cream, or its two colours.
    private var halves: (Color, Color) {
        let cream = VinylTone.cream.color
        if pressing.base.saturation < 0.1 { return (Color(white: 0.06), cream) }
        return switch pressing.seed % 3 {
        case 0: (Color(white: 0.06), cream)
        case 1: (pressing.base.color, cream)
        default: (pressing.base.color, pressing.second.color)
        }
    }

    /// Three or four wedges in the cover's colours (and cream).
    private var wedgeStops: [Gradient.Stop] {
        let colors: [Color] = pressing.bit(5)
            ? [pressing.base.color, VinylTone.cream.color, pressing.second.color,
               pressing.third.color]
            : [pressing.base.color, pressing.second.color, VinylTone.cream.color]
        let n = Double(colors.count)
        return colors.enumerated().flatMap { i, color in
            [Gradient.Stop(color: color, location: Double(i) / n + 0.001),
             Gradient.Stop(color: color, location: Double(i + 1) / n - 0.001)]
        }
    }

    /// A light band through black, or a colour core inside another colour.
    private var haloFill: some View {
        let core: Color, band: Color, outer: Color
        if pressing.bit(6), pressing.base.saturation >= 0.1 {
            core = pressing.base.color; band = pressing.base.color; outer = pressing.second.color(brightness: 0.8)
        } else {
            core = Color(white: 0.06)
            band = pressing.base.color(saturation: 0.15, brightness: 1.25)
            outer = Color(white: 0.06)
        }
        return Circle().fill(RadialGradient(stops: [
            .init(color: core, location: 0.40),
            .init(color: core, location: 0.52),
            .init(color: band, location: 0.66),
            .init(color: band, location: 0.72),
            .init(color: outer, location: 0.88),
            .init(color: outer, location: 1.0),
        ], center: .center, startRadius: 0, endRadius: r))
    }
}

/// How each look takes the light: rim depth, groove contrast, edge shine.
private struct LookFinish {
    var depth = 0.3
    var darkGrooves = 0.12
    var lightGrooves = 0.05
    var rim = 0.10

    init(_ look: VinylLook) {
        switch look {
        case .translucent: depth = 0.42; darkGrooves = 0.13
        case .opaque: depth = 0.12; darkGrooves = 0.07; lightGrooves = 0.08
        case .clear, .iridescent: depth = 0; darkGrooves = 0.03; lightGrooves = 0.10; rim = 0.35
        case .splatter, .multiSplatter, .starburst, .marbleMixed: depth = 0.14; darkGrooves = 0.08
        case .glow: depth = 0.06; darkGrooves = 0.06; lightGrooves = 0.10
        case .glitter, .black: depth = 0.3; darkGrooves = 0.25; lightGrooves = 0.05
        case .picture: depth = 0.28; darkGrooves = 0.10; lightGrooves = 0.06
        default: break
        }
    }
}

// MARK: - Light

/// Light on the record that doesn't turn with it: colour glowing through a
/// translucent pressing, the rainbow band on an iridescent one, glitter
/// flakes flashing as they pass through the sheen.
struct PressedVinylLight: View {
    let pressing: VinylPressing
    let diameter: CGFloat
    /// The record's turn, degrees (glitter flashes as it turns).
    let angle: Double

    var body: some View {
        ZStack {
            switch pressing.look {
            case .translucent, .marble, .smoke:
                band(pressing.base.color(saturation: 0.75, brightness: 1.5), strength: 0.55)
            case .clear:
                band(.white, strength: 0.4)
            case .iridescent:
                rainbow
            case .glitter where diameter > 120:
                twinkles
            default:
                EmptyView()
            }
        }
        .frame(width: diameter, height: diameter)
        .allowsHitTesting(false)
    }

    /// The sheen's two highlights, in the record's own colour.
    private func band(_ glow: Color, strength: Double) -> some View {
        AngularGradient(
            gradient: Gradient(stops: [
                .init(color: .clear, location: 0.00),
                .init(color: glow.opacity(0.5), location: 0.06),
                .init(color: .clear, location: 0.17),
                .init(color: .clear, location: 0.46),
                .init(color: glow.opacity(0.35), location: 0.56),
                .init(color: .clear, location: 0.67),
            ]),
            center: .center, angle: .degrees(-35))
            .mask(ringMask)
            .blendMode(.plusLighter)
            .opacity(strength)
            .clipShape(Circle())
    }

    /// Like a CD: spectral bands where the light falls.
    private var rainbow: some View {
        let spectrum: [Color] = [.red, .orange, .yellow, .green, .cyan, .blue, .purple]
        func stops(from start: Double, width: Double) -> [Gradient.Stop] {
            spectrum.enumerated().map { i, color in
                Gradient.Stop(color: color.opacity(0.85),
                              location: start + width * Double(i) / Double(spectrum.count - 1))
            }
        }
        let all = [Gradient.Stop(color: .clear, location: 0)]
            + [Gradient.Stop(color: .clear, location: 0.01)] + stops(from: 0.02, width: 0.13)
            + [Gradient.Stop(color: .clear, location: 0.16), Gradient.Stop(color: .clear, location: 0.50)]
            + stops(from: 0.51, width: 0.11)
            + [Gradient.Stop(color: .clear, location: 0.63), Gradient.Stop(color: .clear, location: 1)]
        return AngularGradient(gradient: Gradient(stops: all), center: .center, angle: .degrees(-40))
            .mask(ringMask)
            .blendMode(.plusLighter)
            .opacity(0.55)
            .clipShape(Circle())
    }

    /// Strongest mid-record, fading toward the label and the rim.
    private var ringMask: some View {
        RadialGradient(stops: [
            .init(color: .clear, location: 0.36),
            .init(color: .white, location: 0.62),
            .init(color: .white.opacity(0.4), location: 0.92),
            .init(color: .clear, location: 1.0),
        ], center: .center, startRadius: 0, endRadius: diameter / 2)
    }

    /// A dozen flakes that flash as the turn carries them through the sheen.
    private var twinkles: some View {
        var random = SeededRandom(seed: pressing.seed)
        let flakes = (0..<12).map { _ in
            (radius: random.next(in: 0.23...0.47), angle: random.next(in: 0...360),
             size: random.next(in: 0.6...1.0))
        }
        return ZStack {
            ForEach(flakes.indices, id: \.self) { i in
                let flake = flakes[i]
                let world = (flake.angle + angle).truncatingRemainder(dividingBy: 360)
                // The sheen's highlights sit at about -17° and 163°.
                let flash = max(spark(world, at: -17), spark(world, at: 163) * 0.7)
                if flash > 0.02 {
                    let a = world * .pi / 180
                    Sparkle()
                        .fill(Color(red: 1, green: 0.93, blue: 0.75))
                        .frame(width: diameter * 0.028 * flake.size, height: diameter * 0.028 * flake.size)
                        .opacity(flash)
                        .offset(x: cos(a) * diameter * flake.radius, y: sin(a) * diameter * flake.radius)
                }
            }
        }
        .blendMode(.plusLighter)
    }

    private func spark(_ world: Double, at center: Double) -> Double {
        var d = abs(world - center).truncatingRemainder(dividingBy: 360)
        d = min(d, 360 - d)
        return max(0, 1 - d / 9)
    }
}

/// A four-pointed glint.
private struct Sparkle: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY), w = rect.width / 2, k = w * 0.16
        var path = Path()
        path.move(to: CGPoint(x: c.x, y: c.y - w))
        path.addQuadCurve(to: CGPoint(x: c.x + w, y: c.y), control: CGPoint(x: c.x + k, y: c.y - k))
        path.addQuadCurve(to: CGPoint(x: c.x, y: c.y + w), control: CGPoint(x: c.x + k, y: c.y + k))
        path.addQuadCurve(to: CGPoint(x: c.x - w, y: c.y), control: CGPoint(x: c.x - k, y: c.y + k))
        path.addQuadCurve(to: CGPoint(x: c.x, y: c.y - w), control: CGPoint(x: c.x - k, y: c.y - k))
        return path
    }
}

/// Concentric rings between two radii (fractions of the frame's width).
struct GrooveRings: Shape {
    let count: Int
    let inner: CGFloat
    let outer: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard count > 1 else { return path }
        let center = CGPoint(x: rect.midX, y: rect.midY)
        for i in 0..<count {
            // Slightly uneven spacing, like music of varying loudness.
            let t = CGFloat(i) / CGFloat(count - 1)
            let wobble = sin(CGFloat(i) * 1.7) * 0.18 / CGFloat(count)
            let r = rect.width * (inner + (outer - inner) * min(max(t + wobble, 0), 1))
            path.addEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
        }
        return path
    }
}
