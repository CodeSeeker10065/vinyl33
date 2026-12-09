import AppKit
import SwiftUI

/// Hands its content the record's pressing (nil: classic black), worked
/// out from the cover in a task — never in the body, which the deck runs 30
/// times a second. Until a new cover is analysed, the last pressing stays,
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
    @State private var shown: VinylPressing?

    var body: some View {
        let pressing = colored ? (known ?? shown) : nil
        content(pressing)
            .animation(.easeInOut(duration: 0.6), value: pressing)
            .task(id: taskID) { await prepare() }
    }

    /// nil: not analysed yet; .some(nil): a greyscale cover.
    private var known: VinylPressing?? {
        let palette = VinylPalette.shared
        let colors: CoverColors? = switch source {
        case .image(let image): image.flatMap { palette.colors(for: $0) }
        case .artwork(let artwork): palette.colors(forArtwork: artwork)
        }
        guard let colors else {
            return hasCover ? nil : .some(nil)
        }
        return .some(VinylPressing(colors: colors, title: title))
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
        return "\(colored)|\(cover)|\(title)"
    }

    private func prepare() async {
        guard colored else { return }
        let palette = VinylPalette.shared
        let colors: CoverColors? = switch source {
        case .image(let image): image.map { palette.analyze($0) }
        case .artwork(let artwork): await palette.analyze(artwork: artwork)
        }
        let pressing = colors.flatMap { VinylPressing(colors: $0, title: title) }
        if let pressing, pressing.style == .marble {
            await palette.prepareMarble(pressing.marbleVariant)
        }
        shown = pressing
    }
}

/// The coloured vinyl under the grooves and the label: light coming
/// through the middle, deeper colour toward the thicker rim, and the
/// pressing's marble swirl or splatter. Turns with the record.
struct PressedVinylBody: View {
    let pressing: VinylPressing
    let diameter: CGFloat

    var body: some View {
        let base = pressing.base
        ZStack {
            Circle()
                .fill(RadialGradient(stops: [
                    .init(color: base.color(saturation: 0.9, brightness: 1.18), location: 0.0),
                    .init(color: base.color(saturation: 0.95, brightness: 1.08), location: 0.42),
                    .init(color: base.color(brightness: 0.88), location: 0.74),
                    .init(color: base.color(saturation: 1.1, brightness: 0.56), location: 1.0),
                ], center: .center, startRadius: 0, endRadius: diameter / 2))

            styleLayer

            // Thickness: the rim reads deeper, like light travelling through
            // more of the vinyl.
            Circle()
                .fill(RadialGradient(stops: [
                    .init(color: .clear, location: 0.5),
                    .init(color: .black.opacity(0.12), location: 0.86),
                    .init(color: .black.opacity(0.42), location: 1.0),
                ], center: .center, startRadius: 0, endRadius: diameter / 2))

            // Fine grooves (only where there's room for them to read).
            if diameter > 90 {
                GrooveRings(count: Int(min(diameter / 5, 90)), inner: 0.215, outer: 0.475)
                    .stroke(.black.opacity(0.13), lineWidth: 0.6)
                GrooveRings(count: Int(min(diameter / 10, 45)), inner: 0.218, outer: 0.472)
                    .stroke(.white.opacity(0.05), lineWidth: 0.5)
            }

            // The rim's edge catches the light.
            Circle()
                .strokeBorder(.white.opacity(0.10), lineWidth: max(0.5, diameter * 0.0025))
        }
        .frame(width: diameter, height: diameter)
    }

    @ViewBuilder private var styleLayer: some View {
        switch pressing.style {
        case .solid:
            EmptyView()
        case .marble:
            if let mask = VinylPalette.shared.marbleMask(pressing.marbleVariant) {
                let turn = Double(pressing.seed % 360)
                let mirrored = (pressing.seed >> 16) & 1 == 1
                RadialGradient(colors: [pressing.accent.color(brightness: 1.08),
                                        pressing.accent.color(brightness: 0.86)],
                               center: .center, startRadius: 0, endRadius: diameter / 2)
                    .mask(Image(decorative: mask, scale: 1)
                        .resizable()
                        .scaleEffect(x: mirrored ? -1 : 1, y: 1)
                        .rotationEffect(.degrees(turn)))
                    .opacity(0.78)
                    .clipShape(Circle())
            }
        case .splatter:
            ZStack {
                SplatterShape(seed: pressing.seed, group: 0)
                    .fill(pressing.accent.color.opacity(0.92))
                SplatterShape(seed: pressing.seed, group: 1)
                    .fill(pressing.base.color(saturation: 0.25, brightness: 1.25).opacity(0.85))
                SplatterShape(seed: pressing.seed, group: 2)
                    .fill(pressing.base.color(saturation: 1.1, brightness: 0.35).opacity(0.7))
            }
        }
    }
}

/// Light passing through the coloured vinyl where the sheen catches it:
/// a soft glow in the record's own colour. Doesn't turn (it's the light).
struct PressedVinylGlow: View {
    let pressing: VinylPressing
    let diameter: CGFloat

    var body: some View {
        let glow = pressing.base.color(saturation: 0.75, brightness: 1.5)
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
            // Strongest mid-record, fading toward the label and the rim.
            .mask(RadialGradient(stops: [
                .init(color: .clear, location: 0.36),
                .init(color: .white, location: 0.62),
                .init(color: .white.opacity(0.4), location: 0.92),
                .init(color: .clear, location: 1.0),
            ], center: .center, startRadius: 0, endRadius: diameter / 2))
            .blendMode(.plusLighter)
            .opacity(0.55)
            .frame(width: diameter, height: diameter)
            .clipShape(Circle())
            .allowsHitTesting(false)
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

/// Splatter specks: irregular droplets thrown across the grooved area,
/// a few with a trail of smaller ones. Group 0 is the accent colour
/// (most), 1 a pale one, 2 a deep one (fewest).
struct SplatterShape: Shape {
    let seed: UInt64
    let group: Int

    func path(in rect: CGRect) -> Path {
        var random = SeededRandom(seed: seed &+ UInt64(group) &* 0x51_7CC1_B727_220A)
        let count = [34, 14, 8][min(group, 2)]
        let maxSize = [0.024, 0.014, 0.010][min(group, 2)]
        let side = rect.width
        let center = CGPoint(x: rect.midX, y: rect.midY)
        var path = Path()
        for _ in 0..<count {
            // Between the label and the rim, evenly by area.
            let radius = (random.next(in: 0.05...0.22)).squareRoot() * side
            let angle = random.next() * 2 * .pi
            let size = side * (0.003 + (maxSize - 0.003) * pow(random.next(), 2.6))
            let point = CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
            addDroplet(to: &path, at: point, size: size, random: &random)
            // Bigger drops throw a short trail of little ones.
            if size > side * 0.010 {
                let direction = random.next() * 2 * .pi
                for k in 1...Int(random.next(in: 2...4)) {
                    let distance = size * (1.1 + Double(k) * 0.9)
                    let p = CGPoint(x: point.x + cos(direction) * distance,
                                    y: point.y + sin(direction) * distance)
                    addDroplet(to: &path, at: p, size: size * random.next(in: 0.12...0.3),
                               random: &random)
                }
            }
        }
        return path.intersection(Path(ellipseIn: rect.insetBy(dx: side * 0.02, dy: side * 0.02)))
    }

    private func addDroplet(to path: inout Path, at point: CGPoint, size: CGFloat,
                            random: inout SeededRandom) {
        let corners = 9
        let points = (0..<corners).map { i -> CGPoint in
            let a = Double(i) / Double(corners) * 2 * .pi
            let r = size * random.next(in: 0.72...1.18)
            return CGPoint(x: point.x + cos(a) * r, y: point.y + sin(a) * r)
        }
        // A smooth closed curve through the midpoints: blobby, never angular.
        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        path.move(to: mid(points[corners - 1], points[0]))
        for i in 0..<corners {
            path.addQuadCurve(to: mid(points[i], points[(i + 1) % corners]), control: points[i])
        }
        path.closeSubpath()
    }
}
