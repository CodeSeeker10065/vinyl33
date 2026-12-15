import AppKit
import QuartzCore
import SwiftUI

// The crate acting out shuffle and repeat. Each trick is worked out from
// the time since it started (one function of time, so a frame is the same
// live or rendered offscreen), and while one runs the records are drawn as
// flat pictures (rendered once) moved only by their projection: no record
// is laid out or redrawn frame by frame.
//
// · Shuffle: spread on the counter. The moment it's pressed, the records
//   on view are lifted out one at a time and laid in a neat row across the
//   stage; once YouTube Music's new order is in, the row sorts itself into
//   it and the records are filed back into the crate, the open one last
//   (see CounterShuffle). Never round again: a late order only lets the row
//   drift slowly one way.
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

// MARK: - Shuffle: spread on the counter, re-sorted, filed back in

/// One slow, calm pass. The moment shuffle is pressed, the records on view
/// are lifted out of the crate one at a time, front to back, and laid in a
/// neat row across the stage like records spread on a shop counter, every
/// cover seen. Once YouTube Music's new order is in, the row sorts itself:
/// records slide along to their new places (those moving far lifted over
/// the others), records leaving the view sink back into the crate, new ones
/// rise out of it into their gaps. Then they're filed back into the crate
/// one by one, the back first, the open record last.
///
/// Nothing ever goes round again. If the order is late the laid-out row
/// drifts very slowly one way until it's in; if it never comes (or YouTube
/// Music doesn't take the press) the records are filed back as they were.
/// No record ever turns into another: they keep who they are all the way.
struct CounterShuffle {
    struct Record: Equatable {
        let item: QueueItem
        /// Where it stands in the crate (0 = open, <0 tipped toward you,
        /// >0 packed behind).
        let depth: Int
        let played: Bool

        var slot: CrateSlot { QueueCrateView.slot(depth: depth) }

        static func == (a: Record, b: Record) -> Bool {
            a.item.key == b.item.key && a.depth == b.depth
        }
    }

    // MARK: Pace (seconds) — every timing of the shuffle, to tune here

    enum Pace {
        /// Laid out: one record lifted every `dealGap`, each taking
        /// `dealTime` (a long hand closes the gaps up so the whole deal
        /// never takes longer than eight records do).
        static let dealGap = 0.38, dealTime = 1.0
        static let dealMax = dealTime + 7 * dealGap
        /// The row re-sorting into the new order, then a beat in it.
        static let sortTime = 2.0, sortHold = 0.35
        /// Filed back: one every `fileGap`, each taking `fileTime` (as
        /// with the deal, never longer than eight records).
        static let fileGap = 0.32, fileTime = 0.9
        static let fileMax = fileTime + 7 * fileGap
        /// A late order: the row drifts this far left (record sizes),
        /// slowing as it goes (`driftTime` to get most of the way).
        static let drift = 0.06, driftTime = 2.5
        /// No new order by then (from the press): filed back as they were.
        static var timeout: Double { ShuffleOrderWait.limit }
    }

    /// What the crate is doing at a moment (in this order, each once).
    enum Phase: Int, Comparable {
        case deal, wait, sort, hold, file, done
        static func < (a: Phase, b: Phase) -> Bool { a.rawValue < b.rawValue }
    }

    /// The records on view when shuffle was pressed, front to back.
    let dealt: [Record]
    /// The records on view in the new order, front to back (nil: not
    /// known yet).
    private(set) var landing: [Record]?
    /// When the row starts sorting (or, with nothing to sort, holding
    /// before it's filed back).
    private(set) var sortAt: Double?
    /// The new order is a different one (else the row is filed straight
    /// back, nothing sorted).
    private(set) var changed = false

    init(dealt: [Record]) {
        self.dealt = dealt
    }

    // MARK: Timing

    static func dealGap(_ count: Int) -> Double {
        count > 1 ? min(Pace.dealGap, (Pace.dealMax - Pace.dealTime) / Double(count - 1)) : 0
    }

    static func fileGap(_ count: Int) -> Double {
        count > 1 ? min(Pace.fileGap, (Pace.fileMax - Pace.fileTime) / Double(count - 1)) : 0
    }

    /// The last record is laid in the row.
    var dealEnd: Double { Self.dealGap(dealt.count) * Double(max(dealt.count - 1, 0)) + Pace.dealTime }

    /// The new order is known at `time`: the row sorts into it once it's
    /// all laid out (straight away if it already is).
    mutating func order(_ records: [Record], at time: Double) {
        guard landing == nil else { return }
        landing = records
        changed = records != dealt
        sortAt = max(dealEnd, time + 0.1)
    }

    /// No new order (timed out, or YouTube Music didn't take the press):
    /// filed back as they were.
    mutating func giveUp(at time: Double) {
        order(dealt, at: time)
    }

    /// Filing back starts.
    var fileAt: Double? {
        sortAt.map { $0 + (changed ? Pace.sortTime : 0) + Pace.sortHold }
    }

    /// When the last record has settled (once the order is known).
    var duration: Double? {
        guard let fileAt, let landing else { return nil }
        return fileAt + Self.fileGap(landing.count) * Double(max(landing.count - 1, 0)) + Pace.fileTime
    }

    /// The longest a shuffle takes once the order is known at `orderAt`
    /// (for snapshot films): eight records or more, the order changed.
    static func longest(orderAt: Double) -> Double {
        max(Pace.dealMax, min(orderAt, Pace.timeout) + 0.1) + Pace.sortTime + Pace.sortHold + Pace.fileMax
    }

    func phase(at time: Double) -> Phase {
        if time < dealEnd { return .deal }
        guard let sortAt, let fileAt, let duration, time >= sortAt else { return .wait }
        if time >= duration { return .done }
        if time >= fileAt { return .file }
        return changed && time < sortAt + Pace.sortTime ? .sort : .hold
    }

    // MARK: Where things are

    /// The stage seen square on: a plane facing the camera through the
    /// crate. A record placed in it faces you, its centre at (a, b) record
    /// sizes (right, up), `lift` toward you.
    static func stage(a: Double, b: Double, lift: Double, scale: Double, spin: Double = 0) -> RecordPose {
        let t = CrateCamera.elevation * .pi / 180, u = -CrateCamera.yaw * .pi / 180
        let right = (cos(u), 0.0, -sin(u))
        let up = (-sin(t) * sin(u), cos(t), -sin(t) * cos(u))
        let normal = (cos(t) * sin(u), sin(t), cos(t) * cos(u))
        let origin = (0.06, 0.02, 0.5)
        // The hinge (bottom-centre) half a record below the centre.
        let hang = 0.5 * scale * cos(spin * .pi / 180)
        return RecordPose(x: origin.0 + a * right.0 + (b - hang) * up.0 + lift * normal.0,
                          y: origin.1 + a * right.1 + (b - hang) * up.1 + lift * normal.1,
                          z: origin.2 + a * right.2 + (b - hang) * up.2 + lift * normal.2,
                          tilt: CrateCamera.elevation, turn: -CrateCamera.yaw, spin: spin, scale: scale)
    }

    /// The row: centred across the stage, a little above the crate's rim
    /// and in front of it, the covers overlapping like records spread out
    /// by hand.
    private static let rowB = 0.42, rowLift = 0.35, rowScale = 0.58, rowSpan = 3.6

    /// Place `place` of a row of `count`.
    static func rowPose(_ place: Double, count: Int) -> RecordPose {
        let step = count > 1 ? min((rowSpan - rowScale) / Double(count - 1), rowScale * 0.82) : 0
        let a = (place - Double(count - 1) / 2) * step
        // Laid by hand: each a touch off square.
        let spin = sin(place * 2.3) * 1.6
        return stage(a: a, b: rowB, lift: rowLift, scale: rowScale, spin: spin)
    }

    /// The whole row moved `a` record sizes along the stage.
    private static func along(_ a: Double) -> RecordPose {
        stage(a: a, b: 0, lift: 0, scale: 0) - stage(a: 0, b: 0, lift: 0, scale: 0)
    }

    /// How far a late order has let the row drift (0…1, slowing as it
    /// goes: always the same way, never back).
    func drift(at time: Double) -> Double {
        let held = max(min(time, sortAt ?? time) - dealEnd, 0)
        return 1 - exp(-held / Pace.driftTime)
    }

    /// Down at the back of the crate, out of sight (where records that
    /// leave the view go).
    static func backPose(near pose: RecordPose) -> RecordPose {
        RecordPose(x: pose.x * 0.6, y: 0.04, z: -0.36, tilt: CrateDivider.lean, turn: 0, spin: 0, scale: 0.96)
    }

    /// From `a` to `b` over a raised arc.
    static func arc(_ a: RecordPose, _ b: RecordPose, rise: Double, _ t: Double) -> RecordPose {
        var mid = RecordPose.mix(a, b, 0.5)
        mid.y += rise
        return RecordPose.bezier(a, mid, b, t)
    }

    // MARK: Every record, moment by moment

    /// Every record in the shuffle `time` seconds in.
    func records(at time: Double) -> [TrickRecord] {
        guard let landing, let sortAt, let fileAt, time >= sortAt else { return dealing(at: time) }
        let n = dealt.count
        let shift = Self.along(-Pace.drift * drift(at: sortAt))
        let oldPlace = Dictionary(dealt.enumerated().map { ($1.item.key, $0) }, uniquingKeysWith: { a, _ in a })
        let newPlace = Dictionary(landing.enumerated().map { ($1.item.key, $0) }, uniquingKeysWith: { a, _ in a })
        var out: [TrickRecord] = []
        // Leaving the view: sink back into the back of the crate, one
        // after another from the left.
        for (i, record) in dealt.enumerated() where newPlace[record.item.key] == nil {
            let row = Self.rowPose(Double(i), count: n) + shift
            let u = Ease.inOut((time - sortAt - 0.1 * Double(i)) / (Pace.sortTime * 0.55))
            guard u < 1 else { continue }
            out.append(TrickRecord(item: record.item,
                                   pose: Self.arc(row, Self.backPose(near: row), rise: 0.1, u),
                                   z: 150 + Double(i), opacity: 1 - Ease.clamp((u - 0.4) / 0.6),
                                   played: record.played))
        }
        // Filed back: the back of the crate first, then the ones tipped
        // toward you, the open record last.
        let filing = landing.indices.sorted { a, b in
            func key(_ d: Int) -> (Int, Int) { d > 0 ? (0, -d) : d < 0 ? (1, d) : (2, 0) }
            return key(landing[a].depth) < key(landing[b].depth)
        }
        let count = landing.count
        // Each record's turn in the sort, left to right by its new place.
        let stagger = count > 1 ? min(0.09, 0.66 / Double(count - 1)) : 0
        let sortSpan = Pace.sortTime - 0.35 - stagger * Double(max(count - 1, 0))
        let fileGap = Self.fileGap(count)
        for (j, record) in landing.enumerated() {
            let target = Self.rowPose(Double(j), count: count) + shift
            var sorted = target
            var z = 200 + Double(j)
            var opacity = 1.0
            if changed {
                let u = Ease.inOut((time - sortAt - 0.35 - stagger * Double(j)) / sortSpan)
                if let i = oldPlace[record.item.key] {
                    let from = Self.rowPose(Double(i), count: n) + shift
                    let far = abs(i - j)
                    sorted = Self.arc(from, target, rise: far > 1 ? 0.22 : 0.04, u)
                    if far > 1, u > 0, u < 1 { z = 260 + Double(j) }
                } else {
                    // New to the view: up out of the crate into its gap.
                    let from = QueueCrateView.slot(depth: QueueCrateView.depthBehind - 1).pose
                    sorted = Self.arc(from, target, rise: 0.3, u)
                    opacity = Ease.clamp(u * 3)
                    if u < 1 { z = 240 + Double(j) }
                }
            }
            let turn = Double(filing.firstIndex(of: j) ?? 0)
            let f = Ease.inOut((time - fileAt - turn * fileGap) / Pace.fileTime)
            let slot = record.slot
            var pose = Self.arc(sorted, slot.pose, rise: 0.3, f)
            // A little settle as it lands.
            pose.y -= 0.014 * Ease.bump((f - 0.85) / 0.15)
            out.append(TrickRecord(item: record.item, pose: pose,
                                   z: f > 0 ? (f < 0.6 ? 320 - turn : slot.z) : z,
                                   opacity: f >= 1 ? slot.opacity : opacity,
                                   brightness: mixValue(-0.001, slot.brightness, Ease.clamp((f - 0.5) / 0.5)),
                                   played: record.played))
        }
        return out
    }

    /// Lifted out one at a time, front to back, each over a low arc into
    /// its place in the row (the row drifting on slowly if the order's
    /// late).
    private func dealing(at time: Double) -> [TrickRecord] {
        let n = dealt.count
        let gap = Self.dealGap(n)
        let shift = Self.along(-Pace.drift * drift(at: time))
        return dealt.enumerated().map { i, record in
            let start = record.slot
            let row = Self.rowPose(Double(i), count: n) + shift
            let u = Ease.inOut((time - Double(i) * gap) / Pace.dealTime)
            let flying = u > 0 && u < 1
            return TrickRecord(item: record.item, pose: Self.arc(start.pose, row, rise: 0.35, u),
                               z: flying ? 300 : (u >= 1 ? 200 + Double(i) : start.z),
                               opacity: max(start.opacity, Ease.clamp(u * 4)),
                               brightness: mixValue(start.brightness, -0.001, u), played: record.played)
        }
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
