import CoreGraphics
import Foundation

/// The patterned pressings (marble, splatter, starburst, smoke, glitter),
/// drawn once per song into a texture off the main thread. Patterns live in
/// polar coordinates — noise stretched along the radius — because that's
/// how a pressed puck of mixed vinyl spreads: outward from the centre.
enum VinylTexture {
    static let side = 1024
    static let smallSide = 256

    struct Spec: Sendable {
        var look: VinylLook
        var base: VinylTone
        var second: VinylTone
        var third: VinylTone
        var seed: UInt64
    }

    struct Pixels: Sendable {
        var large: [UInt8]
        var small: [UInt8]
    }

    /// Premultiplied RGBA, transparent outside the disc.
    nonisolated static func render(_ spec: Spec) -> Pixels {
        let painter = Painter(spec: spec)
        var out = [UInt8](repeating: 0, count: side * side * 4)
        let half = Double(side) / 2
        for py in 0..<side {
            for px in 0..<side {
                let x = (Double(px) + 0.5 - half) / half
                let y = (Double(py) + 0.5 - half) / half
                let r = (x * x + y * y).squareRoot()
                guard r < 1 + 1 / half else { continue }
                // Hidden under the label: plain base, no noise to compute.
                let (color, alpha0) = r < 0.37
                    ? painter.under()
                    : painter.paint(x: x, y: y, r: r, theta: angle(x, y), px: px, py: py)
                let edge = min(max((1 - r) * half + 0.5, 0), 1) // antialiased rim
                let a = alpha0 * edge
                let i = (py * side + px) * 4
                out[i] = byte(color.r * a); out[i + 1] = byte(color.g * a)
                out[i + 2] = byte(color.b * a); out[i + 3] = byte(a)
            }
        }
        return Pixels(large: out, small: shrink(out))
    }

    static func image(_ pixels: [UInt8], side: Int) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true,
                       intent: .defaultIntent)
    }

    /// 0..<1 around the disc.
    private nonisolated static func angle(_ x: Double, _ y: Double) -> Double {
        let a = atan2(y, x) / (2 * .pi)
        return a < 0 ? a + 1 : a
    }

    private nonisolated static func byte(_ v: Double) -> UInt8 {
        UInt8(min(max(v * 255 + 0.5, 0), 255))
    }

    /// Box-filtered copy for the mini player, pill and notch (a 1024 px
    /// texture shrunk to 20 pt on the fly would shimmer).
    private nonisolated static func shrink(_ big: [UInt8]) -> [UInt8] {
        let factor = side / smallSide
        var out = [UInt8](repeating: 0, count: smallSide * smallSide * 4)
        for sy in 0..<smallSide {
            for sx in 0..<smallSide {
                var sum = (0, 0, 0, 0)
                for dy in 0..<factor {
                    var i = ((sy * factor + dy) * side + sx * factor) * 4
                    for _ in 0..<factor {
                        sum.0 += Int(big[i]); sum.1 += Int(big[i + 1])
                        sum.2 += Int(big[i + 2]); sum.3 += Int(big[i + 3])
                        i += 4
                    }
                }
                let n = factor * factor, o = (sy * smallSide + sx) * 4
                out[o] = UInt8(sum.0 / n); out[o + 1] = UInt8(sum.1 / n)
                out[o + 2] = UInt8(sum.2 / n); out[o + 3] = UInt8(sum.3 / n)
            }
        }
        return out
    }
}

// MARK: - The looks

private struct Painter: Sendable {
    let spec: VinylTexture.Spec
    let noise: Noise
    let base: VinylRGB, second: VinylRGB, third: VinylRGB
    /// Clear vs white/black base and the like.
    let variant: (Bool, Bool)
    /// A greyscale cover: black ink on white.
    let neutral: Bool

    init(spec: VinylTexture.Spec) {
        self.spec = spec
        noise = Noise(seed: spec.seed)
        base = spec.base.rgb; second = spec.second.rgb; third = spec.third.rgb
        variant = ((spec.seed >> 7) & 1 == 1, (spec.seed >> 9) & 1 == 1)
        neutral = spec.base.saturation < 0.1
    }

    /// What's under the label.
    func under() -> (VinylRGB, Double) {
        switch spec.look {
        case .glitter: (VinylRGB.black, 1)
        case .smoke: (VinylRGB(r: 0.5, g: 0.5, b: 0.5), 0.9)
        case .marble: (base, 1)
        default: (VinylRGB.white, 1)
        }
    }

    func paint(x: Double, y: Double, r: Double, theta: Double, px: Int, py: Int) -> (VinylRGB, Double) {
        switch spec.look {
        case .marble: marble(r, theta)
        case .marbleMixed: marbleMixed(r, theta)
        case .splatter: splatter(x, y, r, theta)
        case .multiSplatter: multiSplatter(x, y, r, theta)
        case .starburst: starburst(r, theta)
        case .smoke: smoke(r, theta)
        case .glitter: glitter(px, py)
        default: (base, 1)
        }
    }

    /// Two tones of the cover's colour, mottled in soft radial streaks with
    /// a slight turn (the reference's purple and green marbles).
    private func marble(_ r: Double, _ t: Double) -> (VinylRGB, Double) {
        let turn = t + 0.07 * (noise.fbm(t + 0.6, r * 1.6, period: 5, octaves: 2) - 0.5)
        let broad = noise.fbm(turn, r * 1.9, period: 12, octaves: 4)
        let fine = noise.fbm(turn + 0.31, r * 4.5, period: 56, octaves: 3)
        let m = smoothstep(0.30, 0.70, broad * 0.68 + fine * 0.32)
        let light = spec.base.adjusted(saturation: 0.5, brightness: 1.3).rgb
        let deep = spec.base.adjusted(saturation: 1.1, brightness: 0.7).rgb
        return (light.mix(deep, m), 1)
    }

    /// The cover's colour streaked through white (the blue-and-white mix).
    private func marbleMixed(_ r: Double, _ t: Double) -> (VinylRGB, Double) {
        let broad = noise.fbm(t, r * 1.8, period: 22, octaves: 4)
        let fine = noise.fbm(t + 0.5, r * 4, period: 80, octaves: 3)
        let m = smoothstep(0.40, 0.72, broad * 0.6 + fine * 0.4)
        let ink = neutral ? VinylRGB(r: 0.2, g: 0.2, b: 0.21)
            : spec.base.adjusted(saturation: 1.05, brightness: 0.95).rgb
        return (VinylRGB.white.mix(ink, m * 0.92), 0.97)
    }

    /// Radial dashes and droplets of ink, thicker toward the label.
    private func splatMask(_ x: Double, _ y: Double, _ r: Double, _ t: Double, shift: Double,
                           density: Double) -> Double {
        let streak = noise.fbm(t + shift, r * 3 + shift * 3, period: 150, octaves: 3)
        let threshold = 0.59 + 0.12 * r - density
        let dashes = smoothstep(threshold, threshold + 0.04, streak)
        let drop = noise.fbm(x * 17 + shift * 17, y * 17 - shift * 11, period: 0, octaves: 2)
        let drops = smoothstep(0.75 - density, 0.775 - density, drop)
        return max(dashes, drops)
    }

    /// Black (or the cover colour) on white or clear: the classic splatter.
    private func splatter(_ x: Double, _ y: Double, _ r: Double, _ t: Double) -> (VinylRGB, Double) {
        let clear = variant.0 && !neutral
        let ink = variant.1 && !neutral ? spec.base.adjusted(brightness: 0.85).rgb : VinylRGB.black
        let m = splatMask(x, y, r, t, shift: 0, density: 0.02)
        let ground = clear ? VinylRGB(r: 0.9, g: 0.9, b: 0.9) : VinylRGB.white
        return (ground.mix(ink, m), clear ? 0.3 + 0.7 * m : 1)
    }

    /// Two or three cover colours thrown over cream.
    private func multiSplatter(_ x: Double, _ y: Double, _ r: Double, _ t: Double) -> (VinylRGB, Double) {
        var color = VinylRGB.white.mix(VinylTone.cream.rgb, 0.6)
        let inks = variant.0 ? [base, second, third] : [base, second]
        for (k, ink) in inks.enumerated() {
            let m = splatMask(x, y, r, t, shift: Double(k) * 0.37 + 0.11, density: -0.015)
            color = color.mix(ink, m * 0.95)
        }
        return (color, 1)
    }

    /// Thin spokes of colour from a dense core near the label.
    private func starburst(_ r: Double, _ t: Double) -> (VinylRGB, Double) {
        let clear = variant.0 && variant.1
        let spokes = noise.fbm(t, 0.5, period: 240, octaves: 2)
        let wide = noise.fbm(t + 0.2, 0.5, period: 60, octaves: 2)
        let reach = 0.62 + 0.5 * noise.fbm(t + 0.7, 1.5, period: 28, octaves: 2)
        let alongLength = 1 - smoothstep(reach - 0.2, reach, r)
        let thin = smoothstep(0.58, 0.72, spokes) * alongLength
        let thick = smoothstep(0.62, 0.74, wide) * (1 - smoothstep(0.45, reach + 0.1, r)) * 0.85
        let core = (1 - smoothstep(0.40, 0.56, r)) * (0.55 + 0.45 * spokes)
        let m = min(1, max(thin, thick, core))
        let ink = neutral ? VinylRGB(r: 0.12, g: 0.12, b: 0.13)
            : spec.base.adjusted(saturation: 1.1, brightness: 0.85).rgb
        let ground = clear ? VinylRGB(r: 0.9, g: 0.9, b: 0.9) : VinylTone.cream.rgb.mix(.white, 0.4)
        return (ground.mix(ink, m), clear ? 0.28 + 0.72 * m : 1)
    }

    /// Cloudy grey and white haze, a little see-through.
    private func smoke(_ r: Double, _ t: Double) -> (VinylRGB, Double) {
        let broad = noise.fbm(t, r * 2.4, period: 14, octaves: 5)
        let fine = noise.fbm(t + 0.4, r * 6, period: 60, octaves: 3)
        let v = smoothstep(0.16, 0.70, broad * 0.7 + fine * 0.3)
        let tint = spec.base.adjusted(saturation: 0.25).rgb
        let dark = VinylRGB(r: 0.24, g: 0.24, b: 0.25).mix(tint, 0.08)
        let light = VinylRGB(r: 0.93, g: 0.93, b: 0.93)
        return (dark.mix(light, v), 0.72 + 0.26 * v)
    }

    /// Fine gold (or silver) flakes on black or clear.
    private func glitter(_ px: Int, _ py: Int) -> (VinylRGB, Double) {
        let clear = variant.0 && !variant.1
        let ground = clear ? (VinylRGB(r: 0.85, g: 0.85, b: 0.85), 0.25) : (VinylRGB.black, 1.0)
        let cell = 5
        let cx = px / cell, cy = py / cell
        let h = noise.hash(cx, cy, 91)
        guard h < 0.22 else { return ground }
        let ox = Double(cx * cell) + 1.5 + noise.hash(cx, cy, 92) * 2
        let oy = Double(cy * cell) + 1.5 + noise.hash(cx, cy, 93) * 2
        let size = 0.9 + noise.hash(cx, cy, 94) * 1.3
        let d = ((Double(px) + 0.5 - ox) * (Double(px) + 0.5 - ox)
            + (Double(py) + 0.5 - oy) * (Double(py) + 0.5 - oy)).squareRoot()
        let cover = min(max(size - d + 0.5, 0), 1)
        guard cover > 0 else { return ground }
        let gold = VinylRGB(r: 0.98, g: 0.80, b: 0.45)
        let silver = VinylRGB(r: 0.92, g: 0.93, b: 0.96)
        let flake = (variant.1 ? silver : gold).mix(.black, noise.hash(cx, cy, 95) * 0.4)
        return (ground.0.mix(flake, cover), ground.1 + (1 - ground.1) * cover)
    }
}

// MARK: - Noise

/// Value noise, optionally periodic in x (x is the angle around the disc,
/// 0..<1 times `period`, so patterns meet seamlessly at 360°).
private struct Noise: Sendable {
    let seed: UInt64

    func hash(_ x: Int, _ y: Int, _ salt: UInt64 = 0) -> Double {
        var h = seed &+ salt &* 0x632B_E59B_D9B4_E019
        h ^= UInt64(bitPattern: Int64(x)) &* 0x9E37_79B9_7F4A_7C15
        h ^= UInt64(bitPattern: Int64(y)) &* 0xC2B2_AE3D_27D4_EB4F
        h ^= h >> 29; h &*= 0xBF58_476D_1CE4_E5B9; h ^= h >> 32
        return Double(h & 0xFFFF) / 65535
    }

    /// `period` 0: plain 2D noise over (x, y).
    func value(_ x: Double, _ y: Double, period: Int) -> Double {
        let xf = x.rounded(.down), yf = y.rounded(.down)
        var x0 = Int(xf), x1 = x0 + 1
        if period > 0 {
            x0 = ((x0 % period) + period) % period
            x1 = (x0 + 1) % period
        }
        let y0 = Int(yf)
        let fx = x - xf, fy = y - yf
        let ux = fx * fx * (3 - 2 * fx), uy = fy * fy * (3 - 2 * fy)
        let a = hash(x0, y0), b = hash(x1, y0), c = hash(x0, y0 + 1), d = hash(x1, y0 + 1)
        return (a + (b - a) * ux) * (1 - uy) + (c + (d - c) * ux) * uy
    }

    /// Fractal sum. Periodic: x is the angle (0..<1) and is scaled by
    /// `period`; otherwise x is a plain coordinate.
    func fbm(_ x: Double, _ y: Double, period: Int, octaves: Int) -> Double {
        var sum = 0.0, amplitude = 0.5, norm = 0.0
        var px = period > 0 ? x * Double(period) : x, py = y, p = period
        for octave in 0..<octaves {
            sum += amplitude * value(px, py + Double(octave) * 7.3, period: p)
            norm += amplitude
            px *= 2; py *= 2; p *= 2
            amplitude *= 0.5
        }
        return sum / norm
    }
}

private func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let t = min(max((x - a) / (b - a), 0), 1)
    return t * t * (3 - 2 * t)
}

/// Small deterministic random numbers (SplitMix64) for sparkles and such.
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
