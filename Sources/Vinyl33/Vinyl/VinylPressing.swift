import AppKit
import Observation
import SwiftUI

// Coloured vinyl: each record is pressed in a look taken from its cover,
// like the coloured pressings on a collector's wall. The colours are worked
// out once per cover and the patterns drawn once per song, off the main
// thread (the deck redraws 30 times a second: only the turn changes). The
// look is picked from the title, so the same song is the same record in the
// crate, in flight and on the platter.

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

    func adjusted(saturation s: Double = 1, brightness b: Double = 1) -> VinylTone {
        VinylTone(hue: hue, saturation: min(max(saturation * s, 0), 1),
                  brightness: min(max(brightness * b, 0), 1))
    }

    /// For texture rendering off the main thread.
    var rgb: VinylRGB {
        let h = (hue - floor(hue)) * 6, s = saturation, v = brightness
        let c = v * s, x = c * (1 - abs(h.truncatingRemainder(dividingBy: 2) - 1)), m = v - c
        let (r, g, b): (Double, Double, Double) = switch Int(h) {
        case 0: (c, x, 0)
        case 1: (x, c, 0)
        case 2: (0, c, x)
        case 3: (0, x, c)
        case 4: (x, 0, c)
        default: (c, 0, x)
        }
        return VinylRGB(r: r + m, g: g + m, b: b + m)
    }

    /// Cream, a pressing plant's "white".
    static let cream = VinylTone(hue: 0.11, saturation: 0.10, brightness: 0.95)
    static let neutral = VinylTone(hue: 0.6, saturation: 0.04, brightness: 0.62)
}

struct VinylRGB: Equatable, Sendable {
    var r: Double, g: Double, b: Double

    static let white = VinylRGB(r: 0.95, g: 0.95, b: 0.94)
    static let black = VinylRGB(r: 0.05, g: 0.05, b: 0.055)

    func mix(_ other: VinylRGB, _ t: Double) -> VinylRGB {
        VinylRGB(r: r + (other.r - r) * t, g: g + (other.g - g) * t, b: b + (other.b - b) * t)
    }
}

/// What a cover gives a record: up to three colours, most dominant first
/// (none: a greyscale cover).
struct CoverColors: Equatable, Sendable {
    var base: VinylTone?
    var second: VinylTone?
    var third: VinylTone?

    static let greyscale = CoverColors(base: nil, second: nil, third: nil)
}

/// The pressing looks, after a real collector's wall.
enum VinylLook: String, CaseIterable, Sendable {
    case black, clear, translucent, opaque, marble, marbleMixed, splatter, multiSplatter
    case starburst, halfHalf, triColor, smoke, iridescent, glitter, glow, picture, halo

    var title: String {
        switch self {
        case .black: "Classic Black"
        case .clear: "Clear"
        case .translucent: "Translucent"
        case .opaque: "Opaque Pastel"
        case .marble: "Marble Swirl"
        case .marbleMixed: "Marble Mixed"
        case .splatter: "Splatter"
        case .multiSplatter: "Multicolour Splatter"
        case .starburst: "Starburst"
        case .halfHalf: "Half & Half"
        case .triColor: "Tri-Colour"
        case .smoke: "Smoke"
        case .iridescent: "Iridescent"
        case .glitter: "Glitter"
        case .glow: "Glow in the Dark"
        case .picture: "Picture Disc"
        case .halo: "Halo"
        }
    }

    /// Drawn from a precomputed pattern texture (the rest are plain fills).
    var textured: Bool {
        switch self {
        case .marble, .marbleMixed, .splatter, .multiSplatter, .starburst, .smoke, .glitter: true
        default: false
        }
    }

    /// Everyday pressings most of the time, specials now and then (per mille).
    static let weights: [(VinylLook, Int)] = [
        (.translucent, 260), (.opaque, 120), (.marble, 90), (.marbleMixed, 60),
        (.splatter, 60), (.multiSplatter, 40), (.starburst, 60), (.smoke, 40),
        (.clear, 40), (.black, 30), (.halfHalf, 35), (.triColor, 30), (.iridescent, 25),
        (.glitter, 25), (.glow, 15), (.picture, 35), (.halo, 35),
    ]
    /// A greyscale cover has no colour to press: black, clear, smoke or glitter.
    static let greyscaleWeights: [(VinylLook, Int)] = [
        (.black, 500), (.clear, 200), (.smoke, 200), (.glitter, 100),
    ]

    /// One look from the mix, stable per song. A greyscale cover keeps to
    /// the looks that need no colour if the mix has any; otherwise it's
    /// pressed in the mix's looks in a neutral grey. `weighted`: rare
    /// pressings stay rare (else every look in the mix as often).
    static func pick(seed: UInt64, greyscale: Bool, mix: Set<VinylLook> = Set(allCases),
                     weighted: Bool = true) -> VinylLook {
        let mix = mix.isEmpty ? Set(allCases) : mix
        var table = (greyscale ? greyscaleWeights : weights).filter { mix.contains($0.0) }
        if table.isEmpty { table = weights.filter { mix.contains($0.0) } }
        if !weighted { table = table.map { ($0.0, 1) } }
        let total = table.reduce(0) { $0 + $1.1 }
        var roll = Int((seed >> 20) % UInt64(total))
        for (look, weight) in table {
            if roll < weight { return look }
            roll -= weight
        }
        return table[0].0
    }

    /// The stored mix ("" or nothing known: every look).
    static func mix(from string: String) -> Set<VinylLook> {
        let looks = Set(string.split(separator: ",").compactMap { VinylLook(rawValue: String($0)) })
        return looks.isEmpty ? Set(allCases) : looks
    }

    static func mixString(_ mix: Set<VinylLook>) -> String {
        allCases.filter(mix.contains).map(\.rawValue).joined(separator: ",")
    }
}

/// How one record is pressed. nil elsewhere means classic black.
struct VinylPressing: Equatable {
    var look: VinylLook
    var base: VinylTone
    var second: VinylTone
    var third: VinylTone
    /// Stable per title: picks the look and its pattern.
    var seed: UInt64
    /// The cover, for a picture disc.
    var picture: NSImage?

    static func == (a: VinylPressing, b: VinylPressing) -> Bool {
        a.look == b.look && a.base == b.base && a.second == b.second && a.third == b.third
            && a.seed == b.seed && a.picture === b.picture
    }

    /// `mix`: the looks chosen in View ▸ Vinyl Looks (one look: every record
    /// in it); `weighted`: rare pressings stay rare.
    static func make(colors: CoverColors, title: String, mix: Set<VinylLook> = Set(VinylLook.allCases),
                     weighted: Bool = true, picture: NSImage?) -> VinylPressing? {
        let seed = seed(for: title)
        var look = ColoredVinylDebug.forcedLook
            ?? VinylLook.pick(seed: seed, greyscale: colors.base == nil, mix: mix, weighted: weighted)
        guard look != .black else { return nil }
        // Until the cover has loaded, a picture disc is pressed in its colour.
        if look == .picture, picture == nil { look = .translucent }
        let base = colors.base ?? .neutral
        let second = colors.second
            ?? VinylTone(hue: base.hue, saturation: base.saturation * 0.3, brightness: 0.9)
        let third = colors.third ?? base.adjusted(saturation: 1.1, brightness: 0.6)
        return VinylPressing(look: look, base: base, second: second, third: third, seed: seed,
                             picture: look == .picture ? picture : nil)
    }

    /// One bit of the seed (a look's variant: which base, which ink…).
    func bit(_ n: Int) -> Bool { (seed >> UInt64(n)) & 1 == 1 }

    /// Identifies the pattern texture (same song + cover = same texture).
    var textureKey: String {
        func q(_ t: VinylTone) -> String {
            String(format: "%.3f,%.3f,%.3f", t.hue, t.saturation, t.brightness)
        }
        return "\(look.rawValue)|\(seed)|\(q(base))|\(q(second))|\(q(third))"
    }

    var textureSpec: VinylTexture.Spec {
        VinylTexture.Spec(look: look, base: base, second: second, third: third, seed: seed)
    }

    /// FNV-1a over the normalised title: stable across launches (unlike
    /// `hashValue`), and the crate's and the deck's titles agree.
    static func seed(for title: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in title.lowercased().trimmingCharacters(in: .whitespaces).utf8 {
            hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3
        }
        // FNV's low bits are weak for short strings: mix before use.
        hash ^= hash >> 33; hash &*= 0xff51_afd7_ed55_8ccd; hash ^= hash >> 33
        return hash
    }
}

// MARK: - Cover analysis

enum CoverAnalysis {
    static let side = 32
    private static let buckets = 24

    /// The cover's colours: downsampled to 32 px, hues bucketed and weighted
    /// by saturation × count, near-black / near-white / grey pixels ignored.
    /// Mostly greyscale covers give `.greyscale`.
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
        // Further colours: at least 45° of hue from those already taken,
        // and a real presence on the cover.
        func next(after taken: [Int]) -> Int? {
            let others = (0..<buckets).filter { i in
                taken.allSatisfy { let d = abs(i - $0); return min(d, buckets - d) >= 3 }
            }
            return others.max { smoothed($0) < smoothed($1) }
                .flatMap { smoothed($0) >= smoothed(taken[0]) * 0.12 ? $0 : nil }
        }

        let first = (0..<buckets).max { smoothed($0) < smoothed($1) }!
        let second = next(after: [first])
        let third = second.flatMap { next(after: [first, $0]) }
        return CoverColors(base: tone(around: first), second: second.map(tone(around:)),
                           third: third.map(tone(around:)))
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

/// Cover colours, cover images and pattern textures, worked out once and
/// shared by every view that draws a record (observable, so a record
/// redraws itself the moment its pattern is ready).
@MainActor
@Observable
final class VinylPalette {
    static let shared = VinylPalette()

    private struct ImageEntry {
        weak var image: NSImage?
        var colors: CoverColors
    }

    /// A pattern at deck size, and a pre-shrunk one for the small players.
    struct Texture {
        let large: CGImage
        let small: CGImage
    }

    /// By image identity (the deck's cover); the weak reference guards
    /// against a new image reusing a released one's address.
    private var byImage: [ObjectIdentifier: ImageEntry] = [:]
    /// By the queue's artwork URL string, with the cover (picture discs).
    private var byArtwork: [String: CoverColors] = [:]
    @ObservationIgnored private var artworkImages: [String: NSImage] = [:]
    private var textures: [String: Texture] = [:]
    @ObservationIgnored private var texturesInFlight: Set<String> = []
    @ObservationIgnored private var textureOrder: [String] = []

    func colors(for image: NSImage) -> CoverColors? {
        guard let entry = byImage[ObjectIdentifier(image)], entry.image === image else { return nil }
        return entry.colors
    }

    func colors(forArtwork artwork: String) -> CoverColors? { byArtwork[artwork] }
    func image(forArtwork artwork: String) -> NSImage? { artworkImages[artwork] }
    func texture(for pressing: VinylPressing) -> Texture? { textures[pressing.textureKey] }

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
        seed(artwork: artwork, image: image)
        return byArtwork[artwork]
    }

    /// Records a queue cover (also how debug snapshots fake one).
    func seed(artwork: String, image: NSImage) {
        if artworkImages.count > 60 { artworkImages.removeAll() }
        artworkImages[artwork] = image
        if byArtwork.count > 300 { byArtwork.removeAll() }
        byArtwork[artwork] = analyze(image)
    }

    /// Draws a record's pattern off the main thread; until it's ready the
    /// record shows its plain colour.
    func prepareTexture(for pressing: VinylPressing) async {
        let key = pressing.textureKey
        guard pressing.look.textured, textures[key] == nil, !texturesInFlight.contains(key) else { return }
        texturesInFlight.insert(key)
        let spec = pressing.textureSpec
        let pixels = await Task.detached(priority: .userInitiated) {
            VinylTexture.render(spec)
        }.value
        store(pixels, for: key)
        texturesInFlight.remove(key)
    }

    /// Debug snapshots render in one pass: draw it now.
    func prepareTextureNow(for pressing: VinylPressing) {
        guard pressing.look.textured, textures[pressing.textureKey] == nil else { return }
        store(VinylTexture.render(pressing.textureSpec), for: pressing.textureKey)
    }

    private func store(_ pixels: VinylTexture.Pixels, for key: String) {
        guard let large = VinylTexture.image(pixels.large, side: VinylTexture.side),
              let small = VinylTexture.image(pixels.small, side: VinylTexture.smallSide) else { return }
        // ~4 MB each: keep the last couple of dozen songs.
        if textureOrder.count >= 24 {
            textures[textureOrder.removeFirst()] = nil
        }
        textureOrder.append(key)
        textures[key] = Texture(large: large, small: small)
    }
}
