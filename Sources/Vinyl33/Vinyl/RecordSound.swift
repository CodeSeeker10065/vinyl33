import AVFAudio
import Foundation

/// Two short, quiet effects. Separating them lets the tape wind down and
/// the needle land with the animation even when the cover takes a while.
@MainActor
final class RecordSound {
    static let shared = RecordSound()
    private var player: AVAudioPlayer?

    enum Cue { case wind(RecordDirection), open }

    func play(_ cue: Cue) {
        guard Settings.shared.recordSounds else { return }
        player = try? AVAudioPlayer(data: Self.wave(cue))
        player?.play()
    }

    func stop() { player?.stop() }

    /// Mono, 16-bit PCM. The motor pitch bends with the tape direction.
    /// Filtered noise gives the sleeve its rustle and the stylus its crackle.
    static func wave(_ cue: Cue) -> Data {
        let rate = 24_000
        let opening: Bool
        let reverse: Bool
        switch cue {
        case .wind(let direction): opening = false; reverse = direction == .previous
        case .open: opening = true; reverse = false
        }
        let count = opening ? rate : rate / 2
        var data = Data("RIFF".utf8)
        func number<T: FixedWidthInteger>(_ n: T) {
            withUnsafeBytes(of: n.littleEndian) { data.append(contentsOf: $0) }
        }
        number(UInt32(36 + count * 2))
        data.append(contentsOf: "WAVEfmt ".utf8)
        number(UInt32(16))
        number(UInt16(1))
        number(UInt16(1))
        number(UInt32(rate))
        number(UInt32(rate * 2))
        number(UInt16(2))
        number(UInt16(16))
        data.append(contentsOf: "data".utf8)
        number(UInt32(count * 2))

        var seed: UInt32 = 33
        var rustle = 0.0, phase = 0.0, pop = 0.0
        for i in 0..<count {
            let t = Double(i) / Double(rate)
            seed = seed &* 1664525 &+ 1013904223
            let noise = Double(seed) / Double(UInt32.max) * 2 - 1
            rustle += 0.22 * (noise - rustle)
            let slide = min(max((t - (opening ? 0.28 : 0.16)) / 0.34, 0), 1)
            var sample = 0.10 * rustle * sin(.pi * slide)
            if !opening {
                let speed = reverse ? 1 - 2 * t : 2 * t
                let hz = 260 + 500 * speed + 16 * sin(95 * t)
                phase += 2 * .pi * hz / Double(rate)
                let motor = sin(phase) + 0.35 * sin(2 * phase) + 0.20 * sin(3.02 * phase)
                sample += (0.023 * motor + 0.04 * rustle) * sin(2 * .pi * t)
            } else if t >= 0.72 {
                let age = t - 0.72
                pop = noise > 0.998 ? 0.04 : pop * 0.82
                sample += 0.12 * sin(620 * age) * exp(-65 * age)
                sample += (0.018 * rustle + pop) * (1 - age / 0.28)
            }
            number(Int16(sample * 32767))
        }
        return data
    }
}
