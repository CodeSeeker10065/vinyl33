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
//   the crate and fan out in the air in a wide arc, a clear gap between
//   every two covers, and are riffled (one half riding round outside the
//   other): once briskly, then slowly over and over, never still, until
//   YouTube Music's new order is in; then they drop straight back into the
//   crate in that order one after another, the back first, the open record
//   last. Up in the air no cover lies on another.
// · Repeat all: no record moves; a loop arrow is drawn on the REPEAT tab in
//   silver paint pen (see CrateDividers), and rubbed out when it goes off.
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

// MARK: - Shuffle: up in the air, riffled, dropped back in

/// The records on view lift out of the crate the moment shuffle is pressed
/// and fan out in the air like a hand of cards; the hand is riffled (one
/// brisk riffle, then slower ones, one after another, never still) until
/// YouTube Music's new order is in; then the records drop straight back
/// into the crate in that order one after another, the back first and the
/// open record last.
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
    /// The hand before each riffle and after the last, left to right
    /// (indices into `lifted`); where each record is in each; and the
    /// records each riffle carries over.
    private let hands: [[Int]]
    private let places: [[Int]]
    private let carried: [Set<Int>]
    /// When the records start dropping back in (nil: still in the air).
    private(set) var dropAt: Double?
    /// The records on view in the new order, in the order they drop back
    /// in: the back of the crate first, the open record last.
    private(set) var landing: [Record] = []

    // Timeline (seconds).
    static let fanAt = 0.62      // up out of the crate and fanned
    static let pass = 0.6        // the first riffle (the least it gets)
    static var riffled: Double { fanAt + pass }
    static let slowPass = 1.1    // each riffle after it, while it waits
    /// Riffles worked out ahead: more than the longest wait (the timeout,
    /// the covers and the drop) needs.
    private static let riffles = 8
    /// No new order by then: back into the crate as they were.
    static let timeout = 4.0
    static let landGap = 0.09    // between records dropping in
    static let landTime = 0.52   // one record's drop

    init(lifted: [Record], open: Int, seed: UInt64) {
        self.lifted = lifted
        self.open = open
        // Into the hand left to right as they were stacked in the crate
        // (the one underneath first), so the hand keeps the crate's
        // overlaps as it opens out and no record jumps over another.
        var hand = lifted.indices.sorted { (lifted[$0].slot.z, $0) < (lifted[$1].slot.z, $1) }
        var generator = SeededGenerator(seed: seed)
        var hands = [hand], carried: [Set<Int>] = []
        for _ in 0..<Self.riffles {
            let riffle = Self.riffle(hand, using: &generator)
            hand = riffle.fan
            hands.append(hand)
            carried.append(riffle.carried)
        }
        self.hands = hands
        self.carried = carried
        places = hands.map { hand in
            var place = [Int](repeating: 0, count: hand.count)
            for (p, i) in hand.enumerated() { place[i] = p }
            return place
        }
    }

    /// Which riffle is under way `time` seconds in, and how far through it
    /// (the first brisk, then slower ones back to back).
    private static func riffle(at time: Double) -> (index: Int, u: Double) {
        if time < riffled { return (0, Ease.clamp((time - fanAt) / pass)) }
        let k = 1 + Int((time - riffled) / slowPass)
        guard k < riffles else { return (riffles - 1, 1) }
        return (k, (time - riffled - Double(k - 1) * slowPass) / slowPass)
    }

    /// A riffle: cut the hand, and drop the two halves into one another (as
    /// cards fall from two thumbs), keeping each half's own order. The
    /// right half is carried over the left.
    private static func riffle(_ fan: [Int], using generator: inout SeededGenerator)
        -> (fan: [Int], carried: Set<Int>) {
        let n = fan.count
        // Too few to riffle (or no luck): the last card round to the front.
        let rotated = (fan: Array(fan.suffix(1) + fan.dropLast()), carried: Set(fan.suffix(1)))
        guard n > 2 else { return n == 2 ? rotated : (fan, []) }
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
        return rotated
    }

    /// When the last record has settled (once it's dropping).
    var duration: Double? {
        dropAt.map {
            $0 + max(Self.landGap * Double(max(landing.count - 1, 0)) + Self.landTime,
                     Self.landGap * 0.5 * Double(max(lifted.count - 1, 0)) + 0.5)
        }
    }

    /// The order is known at `time` (the new one, or the old one if none
    /// came): drop the records straight back in (once the first riffle has
    /// had its time; the hand goes on riffling as they leave it).
    mutating func drop(_ records: [Record], at time: Double) {
        dropAt = max(time + 0.02, Self.riffled + 0.08)
        landing = records
    }

    // MARK: The hand

    // The records are held up over the bin in a wide fan: each on its own
    // spoke round one pivot, a clear gap to the next, all in one plane
    // turned to face you. Shapes in one plane that don't touch never
    // overlap on screen, so while the hand is up no cover lies on another.

    /// The hand's plane: leaned back and turned to face the camera.
    private static let handTilt = 40.0, handTurn = 11.0
    /// Where in the plane the fan's pivot is (record sizes from the plane's
    /// origin, which sits over the open record's hinge), and how far out
    /// from it anything may reach (a carried record out on its lane), so the
    /// whole hand stays on screen.
    private static let pivot = (a: 0.2, b: -0.62)
    private static let reach = 2.1
    /// The widest the fan opens, and the biggest a record gets in it.
    private static let maxSpread = 160 * Double.pi / 180
    private static let maxSize = 0.46
    /// Gap between neighbours, as a share of a record.
    private static let gap = 0.15

    /// For a hand of `count`: the angle between neighbouring spokes, each
    /// record's size, and the spokes' length. The records are as big as
    /// fits: spokes far enough apart for the gaps, and the carried
    /// records' lane still within reach.
    static func handLayout(count: Int) -> (step: Double, size: Double, radius: Double) {
        let lanes = 2 + gap
        var step = count > 1 ? maxSpread / Double(count - 1) : 1
        var size = min(maxSize, reach * step / (1 + gap + lanes * step))
        let radius = reach - size * lanes
        step = min(step, size * (1 + gap) / radius)
        if count < 2 { size = maxSize }
        return (step, size, radius)
    }

    /// How far out a carried record rides: clear past the others' tops.
    static func lane(count: Int) -> Double { handLayout(count: count).size * (1 + gap) }

    /// A point of the hand's plane, as a record's hinge, spun `spin` degrees
    /// in the plane and scaled.
    private static func planePose(a: Double, b: Double, spin: Double, scale: Double) -> RecordPose {
        let t = handTilt * .pi / 180, u = handTurn * .pi / 180
        // The plane's right and up, in the world.
        let right = (x: cos(u), y: 0.0, z: -sin(u))
        let up = (x: -sin(t) * sin(u), y: cos(t), z: -sin(t) * cos(u))
        let origin = (x: 0.06, y: 0.02, z: 0.5)
        return RecordPose(x: origin.x + a * right.x + b * up.x,
                          y: origin.y + a * right.y + b * up.y,
                          z: origin.z + a * right.z + b * up.z,
                          tilt: handTilt, turn: handTurn, spin: spin, scale: scale)
    }

    /// Place `place` (0 = far left; fractional while sliding) in a hand of
    /// `count`, `out` further out along its spoke, the whole hand turned by
    /// `sway` radians and raised `bob`.
    static func handPose(place: Double, count: Int, out: Double = 0, sway: Double = 0,
                         bob: Double = 0) -> RecordPose {
        let layout = handLayout(count: count)
        let angle = (place - Double(count - 1) / 2) * layout.step + sway
        let r = layout.radius + out
        return planePose(a: pivot.a + r * sin(angle), b: pivot.b + bob + r * cos(angle),
                         spin: angle * 180 / .pi, scale: layout.size)
    }

    /// Down at the back of the crate, out of sight (where records that left
    /// the view go, and records new to it come up from).
    static func backPose(near pose: RecordPose) -> RecordPose {
        RecordPose(x: pose.x * 0.6, y: 0.04, z: -0.36, tilt: CrateDivider.lean, turn: 0, spin: 0, scale: 0.96)
    }

    /// Stacking in the hand: the crate's own order before the riffle, the
    /// new hand's after it (switched at the riffle's middle, when the
    /// carried records are out on their lane and nothing touches).
    private static func handZ(_ place: Int) -> Double { 140 + Double(place) }

    /// Every record in the trick `time` seconds in.
    func records(at time: Double) -> [TrickRecord] {
        if let dropAt, time >= dropAt { return dropRecords(at: time, from: dropAt) }
        return lifted.indices.map { i in
            let record = lifted[i]
            if time < Self.fanAt {
                let lift = liftPose(i, at: time)
                return TrickRecord(item: record.item, pose: lift.pose, z: lift.z,
                                   brightness: mixValue(record.slot.brightness, -0.001, Ease.clamp(lift.u * 2.5)),
                                   played: record.played)
            }
            let air = airPose(i, at: time)
            return TrickRecord(item: record.item, pose: air.pose, z: air.z, played: record.played)
        }
    }

    /// Up out of the crate as one neat stack (the crate's order kept, the
    /// open record leading), then opened out along the arc like a fan,
    /// every record to its own place, none passing another.
    private func liftPose(_ i: Int, at time: Double) -> (pose: RecordPose, u: Double, z: Double) {
        let n = lifted.count
        let start = lifted[i].slot.pose
        let place = places[0][i]
        let delay = 0.02 * Double(abs(i - open))
        let u = Ease.clamp((time - delay) / (Self.fanAt - delay))
        let rise = Ease.out(u / 0.5)
        let middle = Double(n - 1) / 2
        let spread = Ease.inOut((u - 0.38) / 0.62)
        let fan = Self.handPose(place: mixValue(middle, Double(place), spread), count: n)
        var up = RecordPose.mix(start, fan, 0.3)
        up.y = max(start.y, fan.y) + 0.3
        up.scale = (start.scale + fan.scale) / 2
        return (RecordPose.bezier(start, up, fan, rise), u, Self.handZ(place))
    }

    /// In the hand: riffled, over and over (slower after the first),
    /// swaying gently, until it's time to drop. A riffle: the carried half
    /// rides out along its spokes clear of the others, both halves slide
    /// round (each keeping its own order, so no two records cross), and the
    /// carried records come down into the gaps.
    private func airPose(_ i: Int, at time: Double) -> (pose: RecordPose, z: Double) {
        let n = lifted.count
        let (k, u) = Self.riffle(at: time)
        let from = places[k][i]
        let to = places[k + 1][i]
        let slide = Ease.inOut((u - 0.3) / 0.4)
        let out = carried[k].contains(i)
            ? Self.lane(count: n) * (Ease.inOut(u / 0.3) - Ease.inOut((u - 0.7) / 0.3))
            : 0
        // The whole hand sways as one, so the gaps stay as they are.
        var sway = 0.0, bob = 0.0
        let held = time - Self.riffled
        if held > 0 {
            let amount = Ease.clamp(held / 0.8)
            let phase = 2 * .pi * held / 1.9
            sway = 0.022 * amount * sin(phase + 1.1)
            bob = 0.014 * amount * sin(phase)
        }
        let pose = Self.handPose(place: mixValue(Double(from), Double(to), slide), count: n,
                                 out: out, sway: sway, bob: bob)
        return (pose, Self.handZ(u < 0.5 ? from : to))
    }

    /// Back into the crate one after another, each from where it hangs in
    /// the hand (records new to the view come up from the back of the bin;
    /// lifted ones no longer on view go down it). On the way down a record
    /// already stacks as it will in the crate, under the hand still up, so
    /// none jumps over another as it lands.
    private func dropRecords(at time: Double, from dropAt: Double) -> [TrickRecord] {
        var out: [TrickRecord] = []
        let landingKeys = Set(landing.map(\.item.key))
        // Leaving: one after another from the ends of the hand inwards, each
        // sinking back from its own place and gone before their ways meet.
        let middle = Double(lifted.count - 1) / 2
        let leaving = lifted.indices
            .filter { !landingKeys.contains(lifted[$0].item.key) }
            .map { (i: $0, place: places[Self.riffle(at: dropAt).index + 1][$0]) }
            .sorted { abs(Double($0.place) - middle) > abs(Double($1.place) - middle) }
        for (k, record) in leaving.enumerated() {
            let i = record.i
            let at = dropAt + Self.landGap * 0.5 * Double(k)
            let hanging = airPose(i, at: min(time, at))
            guard time >= at else {
                out.append(TrickRecord(item: lifted[i].item, pose: hanging.pose, z: hanging.z,
                                       played: lifted[i].played))
                continue
            }
            let u = Ease.inOut((time - at) / 0.5)
            var lift = hanging.pose
            lift.y += 0.15
            lift.z -= 0.15
            let pose = RecordPose.bezier(hanging.pose, lift, Self.backPose(near: hanging.pose), u)
            out.append(TrickRecord(item: lifted[i].item, pose: pose, z: 60 + Double(record.place),
                                   opacity: 1 - Ease.inOut(u / 0.55), played: lifted[i].played))
        }
        for (j, record) in landing.enumerated() {
            let at = dropAt + Self.landGap * Double(j)
            let i = lifted.firstIndex { $0.item.key == record.item.key }
            let hanging = i.map { airPose($0, at: min(time, at)) }
            let source = hanging?.pose ?? Self.backPose(near: record.slot.pose)
            guard time >= at else {
                out.append(TrickRecord(item: record.item, pose: source, z: hanging?.z ?? 80,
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
            out.append(TrickRecord(item: record.item, pose: pose, z: record.slot.z,
                                   opacity: i == nil ? Ease.inOut(p / 0.4) : 1,
                                   brightness: mixValue(-0.001, record.slot.brightness, Ease.clamp((e - 0.5) / 0.5)),
                                   played: record.played))
        }
        return out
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
