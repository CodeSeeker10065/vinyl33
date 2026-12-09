import AppKit
import Observation
import SwiftUI

// Coloured vinyl: each record is pressed in a colour taken from its cover,
// like a coloured pressing. The colour is worked out once per cover (never
// in a view's body: the deck redraws 30 times a second) and the style —
// solid, marble or splatter — is picked from the title, so the same song is
// the same record in the crate, in flight and on the platter.

/// A colour as hue / saturation / brightness, all 0...1.
struct VinylTone: Equatable, Sendable {
    var hue: Double
    var saturation: Double
    var brightness: Double

    func color(saturation s: Double = 1, brightness b: Double = 1) -> Color {
        Color(hue: hue, saturation: min(max(saturation * s, 0), 1),
              brightness: min(max(brightness * b, 0), 1))
    }

    var color: Color { color() }
}

/// What a cover gives a record: its dominant colour (nil: a greyscale
/// cover, pressed in classic black) and a second one for marble swirls.
struct CoverColors: Equatable, Sendable {
    var base: VinylTone?
    var second: VinylTone?

    static let greyscale = CoverColors(base: nil, second: nil)
}

/// How one record is pressed.
struct VinylPressing: Equatable, Sendable {
    enum Style: String, Sendable {
        case solid, marble, splatter
    }

    var style: Style
    var base: VinylTone
    /// The swirl / speck colour: the cover's second colour, else a pale
    /// cream of the base (the classic marble look).
    var accent: VinylTone
    /// Stable per title: picks the marble pattern, its turn and the specks.
    var seed: UInt64

    init?(colors: CoverColors, title: String) {
        guard let base = colors.base else { return nil }
        let seed = Self.seed(for: title)
        guard let style = Self.style(for: seed) else { return nil }
        self.style = style
        self.base = base
        self.accent = Self.accent(base: base, second: colors.second)
        self.seed = seed
    }

    static func accent(base: VinylTone, second: VinylTone?) -> VinylTone {
        second ?? VinylTone(hue: base.hue, saturation: base.saturation * 0.3, brightness: 0.88)
    }

    /// The marble texture this record uses (a few are made, shared by all).
    var marbleVariant: Int { Int((seed >> 8) % UInt64(MarbleTexture.variants)) }

    /// FNV-1a over the normalised title: stable across launches (unlike
    /// `hashValue`), and the crate's and the deck's titles agree.
    static func seed(for title: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in title.lowercased().trimmingCharacters(in: .whitespaces).utf8 {
            hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3
        }
        return hash
    }

    /// Mostly solid, like a real shop's shelf; marble and splatter now and then.
    /// nil: drawn classic black (debug override only).
    static func style(for seed: UInt64) -> Style? {
        if let forced = ColoredVinylDebug.forcedStyle { return forced.style }
        return switch seed % 20 {
        case 0..<12: .solid
        case 12..<17: .marble
        default: .splatter
        }
    }
}

// MARK: - Cover analysis

enum CoverAnalysis {
    static let side = 32
    private static let buckets = 24

    /// The cover's dominant colour: downsampled to 32 px, hues bucketed and
    /// weighted by saturation × count, near-black / near-white / grey pixels
    /// ignored. Mostly greyscale covers give `.greyscale`.
    @MainActor
    static func colors(of image: NSImage) -> CoverColors {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let pixels = downsample(cg) else { return .greyscale }
        return colors(rgba: pixels)
    }

    private static func downsample(_ image: CGImage) -> [UInt8]? {
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return drawn ? pixels : nil
    }

    private struct Bucket {
        var weight = 0.0
        var x = 0.0, y = 0.0 // hue as a unit vector (hue wraps)
        var saturation = 0.0, brightness = 0.0
    }

    static func colors(rgba: [UInt8]) -> CoverColors {
        var bins = [Bucket](repeating: Bucket(), count: buckets)
        let count = rgba.count / 4
        for i in 0..<count {
            let a = Double(rgba[i * 4 + 3]) / 255
            guard a > 0.5 else { continue }
            let r = Double(rgba[i * 4]) / 255 / a
            let g = Double(rgba[i * 4 + 1]) / 255 / a
            let b = Double(rgba[i * 4 + 2]) / 255 / a
            let (h, s, v) = hsb(r, g, b)
            // Near-black, grey and near-white say nothing about the colour.
            guard v > 0.16, s > 0.22, !(v > 0.92 && s < 0.3) else { continue }
            let index = min(Int(h * Double(buckets)), buckets - 1)
            let w = s
            bins[index].weight += w
            bins[index].x += cos(h * 2 * .pi) * w
            bins[index].y += sin(h * 2 * .pi) * w
            bins[index].saturation += s * w
            bins[index].brightness += v * w
        }

        let total = bins.reduce(0) { $0 + $1.weight }
        // Under ~7% of the cover in colour: it's a greyscale cover.
        guard total / Double(count) > 0.07 else { return .greyscale }

        func smoothed(_ i: Int) -> Double {
            bins[(i + buckets - 1) % buckets].weight * 0.5 + bins[i].weight
                + bins[(i + 1) % buckets].weight * 0.5
        }
        func tone(around i: Int) -> VinylTone {
            var merged = Bucket()
            for j in [i - 1, i, i + 1] {
                let bin = bins[(j + buckets) % buckets]
                merged.weight += bin.weight
                merged.x += bin.x; merged.y += bin.y
                merged.saturation += bin.saturation; merged.brightness += bin.brightness
            }
            var hue = atan2(merged.y, merged.x) / (2 * .pi)
            if hue < 0 { hue += 1 }
            return pressable(VinylTone(hue: hue, saturation: merged.saturation / merged.weight,
                                       brightness: merged.brightness / merged.weight))
        }

        let first = (0..<buckets).max { smoothed($0) < smoothed($1) }!
        // A second colour at least 45° of hue away, if the cover has a real one.
        let others = (0..<buckets).filter {
            let d = abs($0 - first)
            return min(d, buckets - d) >= 3
        }
        let second = others.max { smoothed($0) < smoothed($1) }
            .flatMap { smoothed($0) >= smoothed(first) * 0.15 ? tone(around: $0) : nil }
        return CoverColors(base: tone(around: first), second: second)
    }

    /// Keep it a colour vinyl could be pressed in: never washed out, never
    /// neon, never so dark it reads as black anyway.
    private static func pressable(_ tone: VinylTone) -> VinylTone {
        // Yellows go muddy when darkened: they may stay brighter.
        let hueDistance = min(abs(tone.hue - 0.13), 1 - abs(tone.hue - 0.13))
        let yellow = max(0, 1 - hueDistance / 0.12)
        return VinylTone(hue: tone.hue,
                         saturation: min(max(tone.saturation, 0.40), 0.82),
                         brightness: min(max(tone.brightness * 0.92, 0.42), 0.74 + 0.14 * yellow))
    }

    private static func hsb(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
        let maxC = max(r, g, b), minC = min(r, g, b), delta = maxC - minC
        guard maxC > 0, delta > 0 else { return (0, 0, maxC) }
        var h: Double
        if maxC == r { h = (g - b) / delta } else if maxC == g { h = (b - r) / delta + 2 }
        else { h = (r - g) / delta + 4 }
        h /= 6
        if h < 0 { h += 1 }
        return (h, delta / maxC, maxC)
    }
}

// MARK: - Cache

/// Cover colours and marble textures, worked out once and shared by every
/// view that draws a record (observable, so a record recolours itself the
/// moment its cover has been analysed).
@MainActor
@Observable
final class VinylPalette {
    static let shared = VinylPalette()

    private struct ImageEntry {
        weak var image: NSImage?
        var colors: CoverColors
    }

    /// By image identity (the deck's cover); the weak reference guards
    /// against a new image reusing a released one's address.
    private var byImage: [ObjectIdentifier: ImageEntry] = [:]
    /// By the queue's artwork URL string.
    private var byArtwork: [String: CoverColors] = [:]
    private var masks: [Int: CGImage] = [:]
    @ObservationIgnored private var masksInFlight: Set<Int> = []

    func colors(for image: NSImage) -> CoverColors? {
        guard let entry = byImage[ObjectIdentifier(image)], entry.image === image else { return nil }
        return entry.colors
    }

    func colors(forArtwork artwork: String) -> CoverColors? { byArtwork[artwork] }

    func marbleMask(_ variant: Int) -> CGImage? { masks[variant] }

    /// Analyse a cover now (cheap: 32×32 pixels) if it hasn't been yet.
    @discardableResult
    func analyze(_ image: NSImage) -> CoverColors {
        if let known = colors(for: image) { return known }
        let colors = CoverAnalysis.colors(of: image)
        if byImage.count > 200 { byImage = byImage.filter { $0.value.image != nil } }
        byImage[ObjectIdentifier(image)] = ImageEntry(image: image, colors: colors)
        return colors
    }

    /// A queue song's cover: loaded through ArtworkLoader (the sleeve shares
    /// the download), then analysed.
    func analyze(artwork: String) async -> CoverColors? {
        if let known = byArtwork[artwork] { return known }
        guard !artwork.isEmpty,
              let url = URL(string: PlayerController.upgradedArtworkURL(artwork)),
              let image = await ArtworkLoader.shared.image(for: url) else { return nil }
        let colors = analyze(image)
        if byArtwork.count > 300 { byArtwork.removeAll() }
        byArtwork[artwork] = colors
        return colors
    }

    /// Debug snapshots: a fake queue cover, analysed on the spot.
    func seed(artwork: String, image: NSImage) {
        byArtwork[artwork] = analyze(image)
    }

    /// Makes a marble texture off the main thread; the record shows solid
    /// for the moment it takes.
    func prepareMarble(_ variant: Int) async {
        guard masks[variant] == nil, !masksInFlight.contains(variant) else { return }
        masksInFlight.insert(variant)
        let pixels = await Task.detached(priority: .userInitiated) {
            MarbleTexture.pixels(variant: variant)
        }.value
        masks[variant] = MarbleTexture.image(from: pixels)
        masksInFlight.remove(variant)
    }

    /// Debug snapshots render in one pass: make them all now.
    func prepareAllMarblesNow() {
        for variant in 0..<MarbleTexture.variants where masks[variant] == nil {
            masks[variant] = MarbleTexture.image(from: MarbleTexture.pixels(variant: variant))
        }
    }
}

// MARK: - Marble texture

/// A swirl mask (white, alpha = how much of the second colour shows),
/// independent of colour so a handful serve every record. Domain-warped
/// noise twisted into a spiral, the way a pressed puck of mixed pellets
/// smears outward.
enum MarbleTexture {
    static let variants = 4
    static let side = 512

    nonisolated static func pixels(variant: Int) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: side * side * 4)
        let offset = Double(variant) * 17.31
        let twist = 1.3 + Double(variant % 2) * 0.6
        for py in 0..<side {
            for px in 0..<side {
                let u = (Double(px) + 0.5) / Double(side) * 2 - 1
                let v = (Double(py) + 0.5) / Double(side) * 2 - 1
                let r = (u * u + v * v).squareRoot()
                guard r <= 1.01 else { continue }
                // Swirl: turn each point by an angle growing with the radius.
                let angle = atan2(v, u) + twist * r
                let x = cos(angle) * r * 1.9 + offset
                let y = sin(angle) * r * 1.9 - offset
                let qx = fbm(x + 1.7, y + 9.2)
                let qy = fbm(x + 8.3, y + 2.8)
                let n = fbm(x + 2.6 * qx, y + 2.6 * qy)
                // Broad soft blooms, plus a thin brighter vein along their edge.
                let bloom = smoothstep(0.53, 0.66, n)
                let vein = max(0, 1 - abs(n - 0.50) * 28) * 0.5
                let alpha = min(1, bloom * 0.92 + vein)
                let a = UInt8(alpha * 255)
                let i = (py * side + px) * 4
                out[i] = a; out[i + 1] = a; out[i + 2] = a; out[i + 3] = a // premultiplied white
            }
        }
        return out
    }

    static func image(from pixels: [UInt8]) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true,
                       intent: .defaultIntent)
    }

    // Value noise, fractal sum: smooth, cheap, and deterministic.
    private nonisolated static func fbm(_ x: Double, _ y: Double) -> Double {
        var sum = 0.0, amplitude = 0.5, x = x, y = y
        for _ in 0..<5 {
            sum += amplitude * noise(x, y)
            x = x * 2.03 + 3.1; y = y * 2.03 - 1.7
            amplitude *= 0.5
        }
        return sum / 0.96875
    }

    private nonisolated static func noise(_ x: Double, _ y: Double) -> Double {
        let xi = Int(x.rounded(.down)), yi = Int(y.rounded(.down))
        let fx = x - Double(xi), fy = y - Double(yi)
        let ux = fx * fx * (3 - 2 * fx), uy = fy * fy * (3 - 2 * fy)
        let a = lattice(xi, yi), b = lattice(xi + 1, yi)
        let c = lattice(xi, yi + 1), d = lattice(xi + 1, yi + 1)
        return (a + (b - a) * ux) * (1 - uy) + (c + (d - c) * ux) * uy
    }

    private nonisolated static func lattice(_ x: Int, _ y: Int) -> Double {
        var h = UInt64(bitPattern: Int64(x)) &* 0x9E37_79B9_7F4A_7C15
            ^ UInt64(bitPattern: Int64(y)) &* 0xC2B2_AE3D_27D4_EB4F
        h ^= h >> 29; h &*= 0xBF58_476D_1CE4_E5B9; h ^= h >> 32
        return Double(h & 0xFFFF) / 65535
    }

    private nonisolated static func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = min(max((x - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }
}

/// Small deterministic random numbers (SplitMix64) for the splatter.
struct SeededRandom {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return Double(z >> 11) / Double(1 << 53)
    }

    mutating func next(in range: ClosedRange<Double>) -> Double {
        range.lowerBound + next() * (range.upperBound - range.lowerBound)
    }
}
