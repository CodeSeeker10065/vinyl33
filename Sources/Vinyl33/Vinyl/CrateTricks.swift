import AppKit
import QuartzCore
import SwiftUI

// The crate acting out shuffle and repeat. Each trick is worked out from
// the time since it started (one function of time, so a frame is the same
// live or rendered offscreen), and while one runs the records are drawn as
// flat pictures (rendered once) moved only by their projection: no record
// is laid out or redrawn frame by frame.
//
// · Shuffle: the moment it's pressed, the records on view lift up out of
//   the crate and fan out in the air like a hand of cards, are riffled once
//   and held (swaying a little) until YouTube Music's new order is in, then
//   drop back into the crate in that order one after another, the back
//   first, the open record last.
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
    var id: String { item.key }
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

extension RecordPose {
    static func mix(_ a: RecordPose, _ b: RecordPose, _ t: Double) -> RecordPose {
        a + (b - a).scaled(t)
    }

    /// A curve from `a` to `b` pulled toward `c` (leaves heading for c).
    static func bezier(_ a: RecordPose, _ c: RecordPose, _ b: RecordPose, _ t: Double) -> RecordPose {
        mix(mix(a, c, t), mix(c, b, t), t)
    }
}

// MARK: - Shuffle: up in the air, riffled once, dropped back in

/// The records on view lift out of the crate the moment shuffle is pressed
/// and fan out in the air like a hand of cards; the hand is riffled once
/// and held, swaying a little, until YouTube Music's new order is in; then
/// the records drop back into the crate in that order one after another,
/// the back first and the open record last.
struct ShuffleFlight {
    struct Record {
        let item: QueueItem
        let slot: CrateSlot
        let played: Bool
    }

    /// The records lifted, front to back as they stood.
    let lifted: [Record]
    /// The open record, in `lifted`.
    let open: Int
    /// The hand before and after the riffle, back card first (indices into
    /// `lifted`), and the cards the riffle carried over.
    private let fanBefore: [Int]
    private let fanAfter: [Int]
    private let carried: Set<Int>
    /// When the records start dropping back in (nil: still in the air).
    private(set) var dropAt: Double?
    /// The records on view in the new order, in the order they drop back
    /// in: the back of the crate first, the open record last.
    private(set) var landing: [Record] = []

    // Timeline (seconds).
    static let fanAt = 0.62      // up out of the crate and fanned
    static let pass = 0.6        // the riffle
    static var riffled: Double { fanAt + pass }
    /// No new order by then: back into the crate as they were.
    static let timeout = 4.0
    static let landGap = 0.09    // between records dropping in
    static let landTime = 0.52   // one record's drop

    init(lifted: [Record], open: Int, seed: UInt64) {
        self.lifted = lifted
        self.open = open
        let n = lifted.count
        // As lifted: the crate's front record on top of the hand.
        let fan = Array((0..<n).reversed())
        var generator = SeededGenerator(seed: seed)
        let riffle = Self.riffle(fan, using: &generator)
        fanBefore = fan
        fanAfter = riffle.fan
        carried = riffle.carried
    }

    /// A riffle: cut the hand, and drop the two halves into one another (as
    /// cards fall from two thumbs), keeping each half's own order.
    private static func riffle(_ fan: [Int], using generator: inout SeededGenerator)
        -> (fan: [Int], carried: Set<Int>) {
        let n = fan.count
        guard n > 2 else { return (fan.reversed(), Set(fan.suffix(1))) }
        for _ in 0..<6 {
            let cut = min(max(n / 2 + Int.random(in: -1...1, using: &generator), 1), n - 1)
            var left = Array(fan[..<cut]), right = Array(fan[cut...])
            var out: [Int] = []
            while !left.isEmpty || !right.isEmpty {
                let takeLeft = right.isEmpty
                    || (!left.isEmpty && Int.random(in: 0..<(left.count + right.count),
                                                    using: &generator) < left.count)
                out.append(takeLeft ? left.removeFirst() : right.removeFirst())
            }
            if out != fan { return (out, Set(fan[cut...])) }
        }
        return (fan.reversed(), Set(fan))
    }

    /// When the last record has settled (once it's dropping).
    var duration: Double? {
        dropAt.map { $0 + Self.landGap * Double(max(landing.count - 1, 0)) + Self.landTime }
    }

    /// The order is known at `time` (the new one, or the old one if none
    /// came): drop the records back in, once the riffle is done.
    mutating func drop(_ records: [Record], at time: Double) {
        dropAt = max(time + 0.02, Self.riffled + 0.08)
        landing = records
    }

    // MARK: Poses

    /// Card `rank` (0 = the back) of a hand of `count`, held up over the bin
    /// facing you, pivoting a little below the cards' feet.
    static func fanPose(rank: Int, count: Int) -> RecordPose {
        let n = max(count, 1)
        // The front card nearly upright, the hand spread out to its left.
        let spread = min(9 * Double(n - 1), 60)
        let angle = n > 1 ? 10 - spread + spread * Double(rank) / Double(n - 1) : 6
        let a = angle * .pi / 180
        let pivot = 0.42
        return RecordPose(x: 0.16 + sin(a) * pivot, y: 0.30 - (1 - cos(a)) * pivot,
                          z: 0.40 + 0.022 * Double(rank), tilt: 36, turn: 10, spin: angle, scale: 0.9)
    }

    /// Down at the back of the crate, out of sight (where records that left
    /// the view go, and records new to it come up from).
    static func backPose(near pose: RecordPose) -> RecordPose {
        RecordPose(x: pose.x * 0.6, y: 0.04, z: -0.36, tilt: CrateDivider.lean, turn: 0, spin: 0, scale: 0.96)
    }

    private static func airZ(_ pose: RecordPose) -> Double { 110 + pose.z * 40 }

    /// Every record in the trick `time` seconds in.
    func records(at time: Double) -> [TrickRecord] {
        if let dropAt, time >= dropAt { return dropRecords(at: time, from: dropAt) }
        return lifted.indices.map { i in
            let record = lifted[i]
            if time < Self.fanAt {
                let lift = liftPose(i, at: time)
                return TrickRecord(item: record.item, pose: lift.pose,
                                   z: lift.u < 0.12 ? record.slot.z : Self.airZ(lift.pose),
                                   brightness: mixValue(record.slot.brightness, -0.001, Ease.clamp(lift.u * 2.5)),
                                   played: record.played)
            }
            let pose = airPose(i, at: time)
            return TrickRecord(item: record.item, pose: pose, z: Self.airZ(pose), played: record.played)
        }
    }

    /// Up out of the crate (straight up first), then out into the hand.
    private func liftPose(_ i: Int, at time: Double) -> (pose: RecordPose, u: Double) {
        let start = lifted[i].slot.pose
        let fan = Self.fanPose(rank: fanBefore.firstIndex(of: i) ?? 0, count: lifted.count)
        // The open record first, then outwards from it.
        let delay = 0.03 * Double(abs(i - open))
        let u = Ease.inOut((time - delay) / (Self.fanAt - delay))
        var up = start
        up.y += 0.62
        up.z = start.z * 0.4 + 0.18
        up.tilt = start.tilt * 0.35 + 18
        up.turn = 4
        return (RecordPose.bezier(start, up, fan, u), u)
    }

    /// In the hand: riffled once (the cards carried over arc up and over
    /// into the gaps), then held, swaying gently while it waits.
    private func airPose(_ i: Int, at time: Double) -> RecordPose {
        let n = lifted.count
        let from = fanBefore.firstIndex(of: i) ?? 0
        let to = fanAfter.firstIndex(of: i) ?? 0
        let travel = Self.pass * 0.78
        let delay = (Self.pass - travel) * (n > 1 ? Double(to) / Double(n - 1) : 0)
        let u = Ease.clamp((time - Self.fanAt - delay) / travel)
        var pose = RecordPose.mix(Self.fanPose(rank: from, count: n), Self.fanPose(rank: to, count: n),
                                  Ease.inOut(u))
        let over = carried.contains(i)
        let arc = Ease.bump(u)
        pose.y += (over ? 0.16 : 0.025) * arc
        pose.z += (over ? 0.22 : 0.0) * arc
        pose.tilt -= (over ? 8 : 2) * arc
        pose.spin += (over ? 4 : 0) * arc
        let held = time - Self.riffled
        if held > 0 {
            let sway = Ease.clamp(held / 0.8)
            let phase = 2 * .pi * held / 1.9 + Double(to) * 0.4
            pose.y += 0.014 * sway * sin(phase)
            pose.spin += 1.4 * sway * sin(phase + 1.1)
        }
        return pose
    }

    /// Back into the crate one after another, each from where it hangs in
    /// the hand (records new to the view come up from the back of the bin;
    /// lifted ones no longer on view go down it).
    private func dropRecords(at time: Double, from dropAt: Double) -> [TrickRecord] {
        var out: [TrickRecord] = []
        let landingKeys = Set(landing.map(\.item.key))
        for i in lifted.indices where !landingKeys.contains(lifted[i].item.key) {
            let from = airPose(i, at: dropAt)
            let u = Ease.inOut((time - dropAt) / 0.5)
            var lift = from
            lift.y += 0.15
            lift.z -= 0.15
            let pose = RecordPose.bezier(from, lift, Self.backPose(near: from), u)
            out.append(TrickRecord(item: lifted[i].item, pose: pose, z: Self.airZ(pose) - 20,
                                   opacity: 1 - Ease.inOut((u - 0.2) / 0.7), played: lifted[i].played))
        }
        for (j, record) in landing.enumerated() {
            let at = dropAt + Self.landGap * Double(j)
            let i = lifted.firstIndex { $0.item.key == record.item.key }
            let source = i.map { airPose($0, at: min(time, at)) } ?? Self.backPose(near: record.slot.pose)
            guard time >= at else {
                out.append(TrickRecord(item: record.item, pose: source, z: Self.airZ(source),
                                       opacity: i == nil ? 0 : 1, played: record.played))
                continue
            }
            let p = Ease.clamp((time - at) / Self.landTime)
            let e = Ease.inOut(p)
            let target = record.slot.pose
            var over = target
            over.y = max(source.y, target.y) + 0.32
            over.z = (source.z + target.z) / 2
            over.spin = 0
            var pose = RecordPose.bezier(source, over, target, e)
            // A little settle as it lands.
            pose.y -= 0.016 * Ease.bump((p - 0.8) / 0.2)
            out.append(TrickRecord(item: record.item, pose: pose,
                                   z: e < 0.6 ? Self.airZ(pose) : record.slot.z,
                                   opacity: i == nil ? Ease.inOut(p / 0.4) : 1,
                                   brightness: mixValue(-0.001, record.slot.brightness, Ease.clamp((e - 0.5) / 0.5)),
                                   played: record.played))
        }
        return out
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

    /// A moment logged at once, with the time of day (e.g. a press, and the
    /// trick it starts), to see how long one takes to answer the other.
    func event(_ what: String) {
        guard enabled else { return }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        append("\(formatter.string(from: .now)) \(what)\n")
    }

    func note(snapshotMs: Double) {
        guard enabled else { return }
        snapshots.append(snapshotMs)
    }

    func finish() {
        guard let link else { return }
        link.invalidate()
        self.link = nil
        guard stamps.count > 2 else { return }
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
        append(line)
    }

    private func append(_ line: String) {
        guard let path else { return }
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else {
            try? line.write(toFile: path, atomically: true, encoding: .utf8)
        }
    }
}
