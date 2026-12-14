import AppKit
import QuartzCore
import SwiftUI

// The crate acting out shuffle and repeat. Each trick is worked out from
// the time since it started (one function of time, so a frame is the same
// live or rendered offscreen), and while one runs the records are drawn as
// flat pictures (rendered once) moved only by their projection: no record
// is laid out or redrawn frame by frame.
//
// · Shuffle: once YouTube Music's new order is in, the crate is flipped
//   through once, fast, front to back; each record takes its new song while
//   its back is to you, so the new order shows as they swing back up.
// · Repeat all: the crate is thumbed through, record after record tipping
//   forward, then all swing back up to where you were: round once. The
//   REPEAT tab pops up and its arrows turn a full circle.
// · Repeat one: a clothes peg comes down onto the record spinning and
//   snaps shut on it; turning repeat off, it springs open and comes away.

// MARK: - Where a record rests

/// A record's resting place in the crate by depth (0 = open, <0 flipped
/// toward you, >0 packed behind), as the crate draws it.
struct CrateSlot {
    var pose: RecordPose
    var z: Double
    var brightness: Double
    var hidden: Bool

    var opacity: Double { hidden ? 0 : 1 }
}

/// One record drawn by a trick at one moment.
struct TrickRecord: Identifiable {
    let item: QueueItem
    var pose: RecordPose
    var z: Double
    var opacity: Double = 1
    var brightness: Double = -0.001
    var played = false
    /// Identity when the record changes song mid-trick (else the song's).
    var key: String?
    var id: String { key ?? item.key }
}

enum Ease {
    static func clamp(_ x: Double) -> Double { min(max(x, 0), 1) }
    static func inOut(_ x: Double) -> Double {
        let x = clamp(x)
        return x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
    }
    static func out(_ x: Double) -> Double { 1 - pow(1 - clamp(x), 3) }
    static func inQuad(_ x: Double) -> Double { clamp(x) * clamp(x) }
    /// 0 → 1 → 0 over the span.
    static func bump(_ x: Double) -> Double { sin(.pi * clamp(x)) }
}

func mixValue(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

// MARK: - Shuffle: one quick flip through the crate

/// The crate thumbed through once, fast, front to back (the repeat-all
/// motion, quicker): each record tips forward, and while its back is to you
/// it becomes the song YouTube Music's new order puts there, so the new
/// order shows record by record as they swing back up, the open one last.
struct CrateRiffle {
    struct Swap {
        let old: QueueItem
        let new: QueueItem
        let oldPlayed: Bool
        let newPlayed: Bool
        /// When the record shows the new song (0: from the start, as it
        /// was out of sight or showing its back already).
        let at: Double
    }

    let loop: CrateLoop
    let swaps: [Swap]
    let depths: [Int]
    var duration: Double { loop.duration }

    static let shape = CrateLoop.Shape(lead: 0.03, step: 0.05, hold: 0.1, backGap: 0.028, settle: 0.5,
                                       flip: Spring(response: 0.3, dampingRatio: 0.86),
                                       back: Spring(response: 0.36, dampingRatio: 0.78))

    /// `old`/`new`: the song at each depth before and after (by depth from
    /// the open record), every depth the thumbing can show.
    init(records: [(depth: Int, old: QueueItem, new: QueueItem, oldPlayed: Bool, newPlayed: Bool)],
         steps: Int, slot: (Int) -> CrateSlot, facesFront: (RecordPose) -> Bool) {
        let loop = CrateLoop(items: records.map { ($0.old, $0.depth, $0.oldPlayed) }, steps: steps,
                             slot: slot, shape: Self.shape)
        self.loop = loop
        depths = records.map(\.depth)
        swaps = zip(records, loop.records).map { entry, record in
            var at = 0.0
            if entry.depth >= 0, !slot(entry.depth).hidden, entry.old.key != entry.new.key {
                // The moment its back turns to you, tipping past upright.
                let tipped = Self.shape.lead + Self.shape.step * Double(entry.depth)
                at = tipped + 0.1
                var t = tipped
                while t < tipped + 0.6 {
                    let pose = SpringMove.follow(from: record.start, moves: record.moves, at: t).pose
                    if !facesFront(pose) { at = t; break }
                    t += 1.0 / 240
                }
            }
            return Swap(old: entry.old, new: entry.new, oldPlayed: entry.oldPlayed,
                        newPlayed: entry.newPlayed, at: at)
        }
    }

    func records(at time: Double) -> [TrickRecord] {
        zip(loop.records(at: time), zip(swaps, depths)).map { record, swapDepth in
            let (swap, depth) = swapDepth
            let swapped = time >= swap.at
            return TrickRecord(item: swapped ? swap.new : swap.old, pose: record.pose, z: record.z,
                               opacity: record.opacity, brightness: record.brightness,
                               played: swapped ? swap.newPlayed : swap.oldPlayed, key: "crate\(depth)")
        }
    }

    /// The pictures it shows: each song, the sides it can be seen from.
    func pictures(slot: (Int) -> CrateSlot) -> [(item: QueueItem, played: Bool, front: Bool, back: Bool)] {
        let steps = loop.steps
        return zip(swaps, depths).flatMap { swap, depth in
            let seen = (0...steps).map { depth - $0 }.filter { !slot($0).hidden }
            let front = seen.contains { $0 >= 0 }, back = seen.contains { $0 < 0 }
            var out: [(item: QueueItem, played: Bool, front: Bool, back: Bool)] = []
            if swap.at > 0 { out.append((swap.old, swap.oldPlayed, front, false)) }
            out.append((swap.new, swap.newPlayed, front, back))
            return out
        }
    }
}

// MARK: - Repeat all: once round the crate

struct CrateLoop {
    struct Record {
        let item: QueueItem
        let played: Bool
        let start: CrateSlot
        let moves: [SpringMove]
    }

    let records: [Record]
    let duration: Double
    /// How far the crate was thumbed (records tipped forward).
    let steps: Int

    /// The timing: first tip, between tips, before swinging back, between
    /// records swinging back, and the settle after.
    struct Shape {
        var lead = 0.12
        var step = 0.11
        var hold = 0.34
        var backGap = 0.045
        var settle = 0.75
        var flip = Spring(response: 0.42, dampingRatio: 0.8) // the crate's own flip
        var back = Spring(response: 0.5, dampingRatio: 0.7)
    }

    /// `depths`: every record the thumbing can show, by its depth now;
    /// `slot` gives where a depth rests.
    init(items: [(item: QueueItem, depth: Int, played: Bool)], steps: Int,
         slot: (Int) -> CrateSlot, shape: Shape = Shape()) {
        self.steps = steps
        let backAt = shape.lead + shape.step * Double(max(steps - 1, 0)) + shape.hold
        var records: [Record] = []
        for entry in items {
            var moves: [SpringMove] = []
            for k in stride(from: 1, through: steps, by: 1) {
                moves.append(SpringMove(at: shape.lead + shape.step * Double(k - 1),
                                        slot: slot(entry.depth - k), spring: shape.flip))
            }
            // Back up, the top of the tipped pile first.
            let order = Double(max(steps - 1 - entry.depth, 0))
            moves.append(SpringMove(at: backAt + shape.backGap * min(order, Double(steps)),
                                    slot: slot(entry.depth), spring: shape.back))
            records.append(Record(item: entry.item, played: entry.played,
                                  start: slot(entry.depth), moves: moves))
        }
        self.records = records
        duration = backAt + shape.backGap * Double(steps) + shape.settle
    }

    func records(at time: Double) -> [TrickRecord] {
        records.map { record in
            let now = SpringMove.follow(from: record.start, moves: record.moves, at: time)
            return TrickRecord(item: record.item, pose: now.pose, z: now.z, opacity: now.opacity,
                               brightness: now.brightness, played: record.played)
        }
    }

    /// The REPEAT tab: pops up, and its arrows go round once.
    func tab(at time: Double) -> (lift: Double, turn: Double) {
        let lift = 0.07 * Ease.bump(time / 0.55) + 0.03 * Ease.bump((time - 0.55) / (duration - 0.9))
        let turn = 360 * Ease.inOut((time - 0.05) / (duration - 0.4))
        return (lift, turn)
    }
}

/// A record sent to a new resting place by spring, at a moment: SwiftUI's
/// own springs, worked out by hand so a frame can be computed for any time
/// (a new target picks up where, and how fast, the last left off).
struct SpringMove {
    let at: Double
    let slot: CrateSlot
    let spring: Spring

    struct State {
        var pose: RecordPose
        var opacity: Double
        var brightness: Double
        var z: Double
    }

    static func follow(from start: CrateSlot, moves: [SpringMove], at time: Double) -> State {
        var pose = start.pose, opacity = start.opacity, brightness = start.brightness
        var velocity = RecordPose.zero, opacityVelocity = 0.0, brightnessVelocity = 0.0
        var z = start.z
        var from = (pose, opacity, brightness)
        var current: SpringMove?
        func advance(to t: Double) {
            guard let move = current else { return }
            let dt = t - move.at
            let s = move.spring
            let change = move.slot.pose - from.0
            pose = from.0 + s.value(target: change, initialVelocity: velocity, time: dt)
            velocity = s.velocity(target: change, initialVelocity: velocity, time: dt)
            let dOpacity = move.slot.opacity - from.1
            opacity = from.1 + s.value(target: dOpacity, initialVelocity: opacityVelocity, time: dt)
            opacityVelocity = s.velocity(target: dOpacity, initialVelocity: opacityVelocity, time: dt)
            let dBright = move.slot.brightness - from.2
            brightness = from.2 + s.value(target: dBright, initialVelocity: brightnessVelocity, time: dt)
            brightnessVelocity = s.velocity(target: dBright, initialVelocity: brightnessVelocity, time: dt)
        }
        for move in moves where move.at <= time {
            advance(to: move.at)
            from = (pose, opacity, brightness)
            current = move
            z = move.slot.z
        }
        advance(to: time)
        return State(pose: pose, opacity: min(max(opacity, 0), 1), brightness: brightness, z: z)
    }
}

// MARK: - Repeat one: the peg

/// Where the peg is, relative to clipped on (in record sizes and degrees).
struct PegPose: Equatable {
    var dx: Double = 0
    var dy: Double = 0
    var angle: Double = 0
    /// Jaws apart (0 shut on the sleeve, 1 wide open).
    var open: Double = 0
    var opacity: Double = 1
    /// The snap's little burst (0…1 through it; nil none).
    var snap: Double?

    static let clipped = PegPose()
}

struct PegClip {
    let key: String
    /// Clipping on (or coming off).
    let on: Bool

    var duration: Double { on ? 0.85 : 0.6 }

    func peg(at t: Double) -> PegPose? {
        if on {
            if t < 0.36 {
                // Comes in from above, jaws held open.
                let u = Ease.out(t / 0.36)
                return PegPose(dx: mixValue(0.16, 0, u), dy: mixValue(-0.5, -0.08, u),
                               angle: mixValue(30, 3, u), open: 1, opacity: Ease.clamp(t / 0.1))
            }
            if t < 0.43 {
                // Snaps down onto the edge, jaws shutting.
                let u = Ease.inQuad((t - 0.36) / 0.07)
                return PegPose(dy: mixValue(-0.08, 0.016, u), angle: mixValue(3, 0, u),
                               open: 1 - u, snap: nil)
            }
            let s = t - 0.43
            let wobble = exp(-s * 9) * cos(s * 34)
            return PegPose(dy: 0.016 * wobble, angle: -2.5 * exp(-s * 8) * sin(s * 30), open: 0,
                           snap: s < 0.22 ? s / 0.22 : nil)
        }
        if t < 0.1 {
            return PegPose(dy: -0.01 * Ease.out(t / 0.1), open: Ease.out(t / 0.1))
        }
        let u = Ease.inOut((t - 0.1) / 0.45)
        return PegPose(dx: mixValue(0, 0.16, u), dy: mixValue(-0.01, -0.55, u), angle: mixValue(0, 28, u),
                       open: 1, opacity: 1 - Ease.clamp((u - 0.45) / 0.55))
    }

    /// The record, jolted by the snap (or let go).
    func jolt(at t: Double) -> RecordPose {
        var pose = RecordPose.zero
        let s = t - (on ? 0.43 : 0.06)
        guard s > 0 else { return pose }
        let wave = exp(-s * 10) * sin(s * 30)
        pose.y = (on ? -0.02 : 0.014) * wave
        pose.tilt = (on ? 2.5 : -1.5) * wave
        return pose
    }
}

// MARK: - Records drawn as pictures

/// Each record's look rendered once to a picture (front or back, played or
/// not, at the crate's size), so a trick only moves pictures about.
@MainActor
final class RecordSnapshots {
    static let pad: CGFloat = 22 // room for the sleeve's shadow
    private var cache: [String: NSImage] = [:]
    var scale: CGFloat = 2

    private func key(_ item: QueueItem, size: CGFloat, back: Bool, played: Bool) -> String {
        let art = !item.artwork.isEmpty && ArtworkLoader.shared.cachedImage(forArtwork: item.artwork) != nil
        return "\(item.key)|\(Int(size.rounded()))|\(back)|\(played)|\(art)|\(item.title)"
    }

    func has(_ item: QueueItem, size: CGFloat, back: Bool, played: Bool) -> Bool {
        cache[key(item, size: size, back: back, played: played)] != nil
    }

    func image(for item: QueueItem, size: CGFloat, back: Bool, played: Bool) -> NSImage {
        let key = key(item, size: size, back: back, played: played)
        if let hit = cache[key] { return hit }
        let started = CACurrentMediaTime()
        let content = RecordFace(item: item, size: size, showBack: back, vinylOut: false, played: played)
            .padding(Self.pad)
            .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: content)
        renderer.scale = scale
        let image = renderer.nsImage ?? NSImage(size: NSSize(width: size, height: size))
        if cache.count > 240 { cache.removeAll() }
        cache[key] = image
        CratePerf.shared.note(snapshotMs: (CACurrentMediaTime() - started) * 1000)
        return image
    }
}

/// A record picture placed by the camera.
struct SnapshotRecord: View {
    let image: NSImage
    let pose: RecordPose
    let camera: CrateCamera
    var peg: PegPose?

    var body: some View {
        let s = camera.size, pad = RecordSnapshots.pad
        Image(nsImage: image)
            .resizable()
            .frame(width: s + pad * 2, height: s + pad * 2)
            .padding(-pad)
            .frame(width: s, height: s)
            .overlay(alignment: .topLeading) {
                if let peg { PlacedPeg(peg: peg, size: s) }
            }
            .projectionEffect(camera.transform(pose))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Frame meter (VINYL33_PERF_LOG)

/// Debug: with VINYL33_PERF_LOG = a file, each trick logs how steadily it
/// ran (the display's frame callbacks, on the main thread, as drawn) and
/// how long its record pictures took to render.
@MainActor
final class CratePerf: NSObject {
    static let shared = CratePerf()
    private let path = ProcessInfo.processInfo.environment["VINYL33_PERF_LOG"]
    private var link: CADisplayLink?
    private var stamps: [CFTimeInterval] = []
    private var snapshots: [Double] = []
    private var label = ""

    var enabled: Bool { path != nil }

    func begin(_ label: String, in view: NSView?) {
        guard enabled, let view else { return }
        finish()
        self.label = label
        stamps = []
        snapshots = []
        bodies = 0
        marks = []
        let link = view.displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        stamps.append(link.timestamp)
    }

    private var bodies = 0

    /// The crate view worked out again (cheap to call: a count).
    func countBody() {
        if link != nil { bodies += 1 }
    }

    private var marks: [String] = []

    /// A moment worth seeing in the log (e.g. the new order coming in).
    func mark(_ what: String) {
        guard link != nil, let first = stamps.first else { return }
        marks.append(String(format: "%@ %.2fs", what, CACurrentMediaTime() - first))
    }

    func note(snapshotMs: Double) {
        guard enabled else { return }
        snapshots.append(snapshotMs)
    }

    func finish() {
        guard let link else { return }
        link.invalidate()
        self.link = nil
        guard let path, stamps.count > 2 else { return }
        let gaps = zip(stamps.dropFirst(), stamps).map { ($0 - $1) * 1000 }
        let sorted = gaps.sorted()
        let frame = sorted[sorted.count / 2]
        let dropped = gaps.reduce(0) { $0 + max(Int(($1 / frame).rounded()) - 1, 0) }
        let total = (stamps.last! - stamps.first!)
        let long = zip(stamps.dropFirst(), stamps).filter { ($0 - $1) * 1000 > frame * 1.6 }
            .map { String(format: "%.2fs", $0.1 - stamps[0]) }.joined(separator: " ")
        let line = String(format: "%@: %.2fs, %d frames, %.1f fps, median %.2f ms, worst %.1f ms, dropped %d; %d pictures, %.1f ms total, worst %.1f ms; crate view worked out %d times; long frames at %@; %@\n",
                          label, total, gaps.count, Double(gaps.count) / total, frame, sorted.last ?? 0,
                          dropped, snapshots.count, snapshots.reduce(0, +), snapshots.max() ?? 0, bodies, long, marks.joined(separator: ", "))
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else {
            try? line.write(toFile: path, atomically: true, encoding: .utf8)
        }
    }
}
