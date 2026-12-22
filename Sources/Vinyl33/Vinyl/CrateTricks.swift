import AppKit
import QuartzCore
import SwiftUI

// The crate acting out shuffle and repeat. Each trick is worked out from
// the time since it started (one function of time, so a frame is the same
// live or rendered offscreen), and while one runs the records are drawn as
// flat pictures (rendered once) moved only by their projection: no record
// is laid out or redrawn frame by frame.
//
// · Shuffle: the records round the open one are dealt out across the
//   stage, turned face down, mixed with slow sliding swaps while YouTube
//   Music's new order comes in, turned face up in it and filed back into
//   the crate (see CounterShuffle). Never round again.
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
    /// Drawn with a plain sleeve back (0 black, 1 kraft) when seen from
    /// behind: a shuffle's records lying face down.
    var plainBack: Int?
    /// Its own name, for a record that may turn into another (else the
    /// record's key).
    var tag: String?
    var id: String { tag ?? item.key }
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

// MARK: - Shuffle: dealt out, turned face down, mixed, turned up in order

/// One slow, calm pass, like a shop assistant shuffling records on the
/// counter. The moment shuffle is pressed, the records around the open one
/// are dealt out of the crate one at a time and laid across the stage
/// (one row, or two for a long queue), covers up; then they're turned face
/// down one after another, plain sleeve backs up, and mixed with slow
/// sliding swaps while YouTube Music's new order comes in. Once it's in,
/// they're turned face up left to right, now in the new order, held a
/// moment to be read, and filed back into the crate, the back first. The
/// open record stays where it is all along.
///
/// Who a record is only changes while it lies face down (a sleeve's back
/// tells you nothing), so no record ever sinks into the crate or rises out
/// of it mid-way. Nothing ever goes round again: a late order is met with
/// fresh swaps, never the same pair twice running; no order at all (or a
/// press YouTube Music doesn't take) turns them face up as they were.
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
        /// Dealt out: one record every `dealGap`, each taking `dealTime`.
        static let dealGap = 0.3, dealTime = 0.9
        /// Turned face down, one every `downGap`, each taking `downTime`.
        static let downGap = 0.08, downTime = 0.6
        /// Mixed: a round of swaps every `beat`, at least `beats` of them.
        static let beat = 0.9, beats = 3
        /// Turned face up, left to right.
        static let upGap = 0.15, upTime = 0.6
        /// Held in the new order, to be read.
        static let hold = 0.5
        /// Filed back: one every `fileGap`, each taking `fileTime`.
        static let fileGap = 0.3, fileTime = 0.9
        /// A long row closes its gaps up: no stage takes longer than for
        /// this many records.
        static let paced = 8
        /// Records dealt out at most (what fits the stage).
        static let most = 14
        /// No new order by then (from the press): turned up as they were.
        static var timeout: Double { ShuffleOrderWait.limit }
        /// Swap rounds worked out ahead (more than any wait needs).
        static let rounds = Int((timeout / beat).rounded(.up)) + beats + 2
    }

    /// What the crate is doing at a moment (in this order, each once).
    enum Phase: Int, Comparable {
        case deal, faceDown, mix, faceUp, hold, file, done
        static func < (a: Phase, b: Phase) -> Bool { a.rawValue < b.rawValue }
    }

    /// Two places in the row trading sleeves.
    struct Swap: Hashable {
        let a: Int, b: Int
    }

    /// The records dealt out, in their places along the row (read left to
    /// right, the upper row first).
    let dealt: [Record]
    /// The open record: stays standing in the crate.
    let open: Record?
    /// The records turned face up, place by place, in the new order (nil:
    /// not known yet). As many as `dealt` at most.
    private(set) var landing: [Record]?
    /// Records new to the view the row has no place for (the queue grew):
    /// they fade in where they stand as the others are filed.
    private(set) var extras: [Record] = []
    /// The mixing ends (the order known).
    private(set) var mixEnd: Double?
    /// The new order is a different one.
    private(set) var changed = false
    /// Each round's swaps, and where each sleeve lies before each round
    /// (`places[r][k]`: the place of sleeve k, the one dealt to place k).
    let swaps: [[Swap]]
    private let places: [[Int]]

    init(dealt: [Record], open: Record? = nil) {
        self.dealt = dealt
        self.open = open
        (swaps, places) = Self.plan(dealt.count)
    }

    /// The open record and the records dealt out around it from `list`
    /// (the crate's records, `focus` the open one): every one on view in
    /// front of it, then the ones behind it, up to `Pace.most`.
    static func spread(_ list: [QueueItem], focus: Int, played: (QueueItem) -> Bool)
        -> (open: Record?, row: [Record]) {
        guard list.indices.contains(focus) else { return (nil, []) }
        func record(_ index: Int) -> Record {
            Record(item: list[index], depth: index - focus, played: played(list[index]))
        }
        let front = Array(max(focus - QueueCrateView.depthFront, 0)..<focus)
        let behind = Array((focus + 1)..<min(list.count, focus + 1 + Pace.most - front.count))
        return (record(focus), (front + behind).map(record))
    }

    // MARK: Timing

    /// A stage's gap between records, closed up for a long row.
    private static func gap(_ gap: Double, _ count: Int) -> Double {
        count > 1 ? min(gap, gap * Double(Pace.paced - 1) / Double(count - 1)) : 0
    }

    private static func span(_ gap: Double, _ time: Double, _ count: Int) -> Double {
        Self.gap(gap, count) * Double(max(count - 1, 0)) + time
    }

    var dealEnd: Double { Self.span(Pace.dealGap, Pace.dealTime, dealt.count) }
    var mixAt: Double { dealEnd + Self.span(Pace.downGap, Pace.downTime, dealt.count) }
    /// Turning face up starts.
    var upAt: Double? { mixEnd }
    /// Filing back starts.
    var fileAt: Double? { mixEnd.map { $0 + Self.span(Pace.upGap, Pace.upTime, dealt.count) + Pace.hold } }
    /// When the last record has settled (once the order is known).
    var duration: Double? { fileAt.map { $0 + Self.span(Pace.fileGap, Pace.fileTime, dealt.count) } }

    /// Swap rounds begun by `time` (a round under way is finished).
    private func roundsBegun(by time: Double) -> Int {
        time <= mixAt ? 0 : Int(((time - mixAt) / Pace.beat).rounded(.down)) + 1
    }

    /// The new order is known at `time` (`records`: the records the row
    /// should show, as `spread` gives them): mixing goes on for its least,
    /// or to the end of the round under way, then they're turned up in it.
    mutating func order(_ records: [Record], at time: Double) {
        guard landing == nil else { return }
        set(records, rounds: max(dealt.count > 1 ? Pace.beats : 1, roundsBegun(by: time)))
    }

    /// No new order (timed out, or YouTube Music didn't take the press):
    /// once they're face down and the round under way is done, they're
    /// turned up as they were.
    mutating func giveUp(at time: Double) {
        guard landing == nil else { return }
        set(dealt, rounds: roundsBegun(by: time))
    }

    private mutating func set(_ records: [Record], rounds: Int) {
        landing = Array(records.prefix(dealt.count))
        extras = records.dropFirst(dealt.count).filter { !$0.slot.hidden }
        changed = landing != dealt
        mixEnd = mixAt + Pace.beat * Double(min(rounds, swaps.count))
    }

    /// The longest a shuffle takes once the order is known at `orderAt`
    /// (for snapshot films): a long row.
    static func longest(orderAt: Double) -> Double {
        let mixAt = span(Pace.dealGap, Pace.dealTime, Pace.paced) + span(Pace.downGap, Pace.downTime, Pace.paced)
        let at = min(orderAt, Pace.timeout)
        let rounds = at <= mixAt ? 0 : Int(((at - mixAt) / Pace.beat).rounded(.down)) + 1
        return mixAt + Pace.beat * Double(max(Pace.beats, rounds)) + span(Pace.upGap, Pace.upTime, Pace.paced)
            + Pace.hold + span(Pace.fileGap, Pace.fileTime, Pace.paced)
    }

    func phase(at time: Double) -> Phase {
        if time < dealEnd { return .deal }
        if time < mixAt { return .faceDown }
        guard let mixEnd, let fileAt, let duration, time >= mixEnd else { return .mix }
        if time >= duration { return .done }
        if time >= fileAt { return .file }
        return time < fileAt - Pace.hold ? .faceUp : .hold
    }

    // MARK: The mixing, worked out ahead

    /// Fresh swaps every round: two places well apart (across the row, as
    /// far as it goes), a round's swaps never sharing a place, and no pair
    /// swapped again until every other has been (never the same twice
    /// running). Two records are swapped once only (swapping them again
    /// would only swap them back).
    private static func plan(_ count: Int) -> ([[Swap]], [[Int]]) {
        var generator = SeededGenerator(seed: 0x33 &+ UInt64(count))
        let apart = count >= 4 ? 2 : 1
        var pairs: [Swap] = []
        for a in 0..<max(count, 0) {
            for b in a..<count where b - a >= apart { pairs.append(Swap(a: a, b: b)) }
        }
        let perRound = count <= 5 ? 1 : 2
        var fresh: [Swap] = []
        var last = Set<Swap>()
        var sleeveAt = Array(0..<max(count, 0)) // place → sleeve
        var place = sleeveAt // sleeve → place
        var rounds: [[Swap]] = [], places: [[Int]] = [place]
        for round in 0..<Pace.rounds {
            var picked: [Swap] = []
            if count > 2 || (count == 2 && round == 0) {
                for _ in 0..<perRound {
                    if fresh.allSatisfy({ last.contains($0) || picked.contains($0) }) {
                        fresh += pairs.shuffled(using: &generator)
                    }
                    let busy = Set(picked.flatMap { [$0.a, $0.b] })
                    guard let index = fresh.firstIndex(where: {
                        !last.contains($0) && !busy.contains($0.a) && !busy.contains($0.b)
                    }) else { break }
                    picked.append(fresh.remove(at: index))
                }
            }
            for swap in picked {
                sleeveAt.swapAt(swap.a, swap.b)
                place[sleeveAt[swap.a]] = swap.a
                place[sleeveAt[swap.b]] = swap.b
            }
            last = Set(picked)
            rounds.append(picked)
            places.append(place)
        }
        return (rounds, places)
    }

    // MARK: Where things are

    /// The stage seen square on: a plane facing the camera through the
    /// crate. A record placed in it faces you, its centre at (a, b) record
    /// sizes (right, up), `lift` toward you; `flip` 0 face up … 1 face down
    /// (turned over top toward you, about its centre; its back picture is
    /// drawn to read the right way up turned over this way).
    static func stage(a: Double, b: Double, lift: Double, scale: Double, spin: Double = 0,
                      flip: Double = 0) -> RecordPose {
        let t = CrateCamera.elevation * .pi / 180, u = -CrateCamera.yaw * .pi / 180
        let tilt = CrateCamera.elevation - 180 * Ease.clamp(flip)
        func up(_ angle: Double) -> (Double, Double, Double) {
            (-sin(angle) * sin(u), cos(angle), -sin(angle) * cos(u))
        }
        let right = (cos(u), 0.0, -sin(u))
        let normal = (cos(t) * sin(u), sin(t), cos(t) * cos(u))
        let plane = up(t), own = up(tilt * .pi / 180)
        let origin = (0.06, 0.02, 0.5)
        // The hinge (bottom-centre) half a record below the centre.
        let hang = 0.5 * scale * cos(spin * .pi / 180)
        return RecordPose(x: origin.0 + a * right.0 + b * plane.0 + lift * normal.0 - hang * own.0,
                          y: origin.1 + a * right.1 + b * plane.1 + lift * normal.1 - hang * own.1,
                          z: origin.2 + a * right.2 + b * plane.2 + lift * normal.2 - hang * own.2,
                          tilt: tilt, turn: -CrateCamera.yaw, spin: spin, scale: scale)
    }

    /// A place on the stage.
    struct Spot {
        var a, b, lift, scale, spin, z: Double

        func pose(flip: Double) -> RecordPose {
            CounterShuffle.stage(a: a, b: b, lift: lift, scale: scale, spin: spin, flip: flip)
        }

        static func mix(_ p: Spot, _ q: Spot, _ t: Double) -> Spot {
            Spot(a: mixValue(p.a, q.a, t), b: mixValue(p.b, q.b, t), lift: mixValue(p.lift, q.lift, t),
                 scale: mixValue(p.scale, q.scale, t), spin: mixValue(p.spin, q.spin, t), z: q.z)
        }
    }

    /// Up to this many records lie in one row; more make two.
    static let oneRow = 7
    private static let rowSpan = 3.6

    /// Place `place` of `count`: centred across the stage, a little above
    /// the crate's rim and in front of it, the covers just overlapping like
    /// records spread out by hand. Two rows: the upper one first, the
    /// lower one a little nearer, overlapping its foot.
    static func spot(_ place: Int, count: Int) -> Spot {
        let twoRows = count > oneRow
        let upper = (count + 1) / 2
        let (row, column, inRow) = !twoRows ? (0, place, count)
            : place < upper ? (0, place, upper) : (1, place - upper, count - upper)
        let scale = twoRows ? 0.5 : 0.58
        let step = inRow > 1 ? min((rowSpan - scale) / Double(inRow - 1), scale * 0.82) : 0
        let a = (Double(column) - Double(inRow - 1) / 2) * step
        let b = !twoRows ? 0.42 : row == 0 ? 0.68 : 0.2
        let lift = !twoRows ? 0.35 : row == 0 ? 0.25 : 0.5
        // Laid by hand: each a touch off square.
        let spin = sin(Double(place) * 2.3) * 1.6
        return Spot(a: a, b: b, lift: lift, scale: scale, spin: spin, z: 200 + Double(row * 20 + column))
    }

    /// From `a` to `b` over a raised arc.
    static func arc(_ a: RecordPose, _ b: RecordPose, rise: Double, _ t: Double) -> RecordPose {
        var mid = RecordPose.mix(a, b, 0.5)
        mid.y += rise
        return RecordPose.bezier(a, mid, b, t)
    }

    /// Where sleeve `k` lies at `time` (sliding in a swap or still), and
    /// its final place once the mixing is over.
    private func lying(_ k: Int, at time: Double) -> (spot: Spot, place: Int) {
        let n = dealt.count
        let rounds = mixEnd.map { Int((($0 - mixAt) / Pace.beat).rounded()) } ?? swaps.count
        let done = places[rounds][k]
        guard time > mixAt else { return (Self.spot(k, count: n), done) }
        let elapsed = (time - mixAt) / Pace.beat
        let round = Int(elapsed.rounded(.down))
        guard round < rounds else { return (Self.spot(done, count: n), done) }
        let from = places[round][k], to = places[round + 1][k]
        guard from != to else { return (Self.spot(from, count: n), done) }
        // Sliding: the swap's two sleeves pass, the one heading right
        // lifted over the other (each of a round's swaps on its own lane).
        let u = Ease.inOut(elapsed - Double(round))
        let lane = Double(swaps[round].firstIndex { $0.a == min(from, to) && $0.b == max(from, to) } ?? 0)
        var spot = Spot.mix(Self.spot(from, count: n), Self.spot(to, count: n), u)
        let over = to > from
        spot.lift += Ease.bump(u) * (over ? 0.18 + 0.06 * lane : 0.03)
        spot.b += Ease.bump(u) * (over ? 0.08 : -0.05)
        spot.z = (over ? 290 : 270) + lane
        return (spot, done)
    }

    // MARK: Every record, moment by moment

    /// Every record in the shuffle `time` seconds in.
    func records(at time: Double) -> [TrickRecord] {
        var out: [TrickRecord] = []
        if let open {
            let slot = open.slot
            out.append(TrickRecord(item: open.item, pose: slot.pose, z: slot.z, opacity: slot.opacity,
                                   brightness: slot.brightness, played: open.played))
        }
        out += dealt.indices.map { sleeve($0, at: time) }
        if let fileAt, let duration {
            let u = Ease.inOut((time - fileAt) / (duration - fileAt))
            for record in extras {
                let slot = record.slot
                out.append(TrickRecord(item: record.item, pose: slot.pose, z: slot.z, opacity: u * slot.opacity,
                                       brightness: slot.brightness, played: record.played))
            }
        }
        return out
    }

    /// The record dealt to place `k`, wherever it is.
    private func sleeve(_ k: Int, at time: Double) -> TrickRecord {
        let n = dealt.count
        let start = dealt[k]
        let (spot, place) = lying(k, at: time)
        // Face down…
        var flip = Ease.inOut((time - dealEnd - Self.gap(Pace.downGap, n) * Double(k)) / Pace.downTime)
        var record = start
        var turnedUp = false
        if let mixEnd, let landing, time >= mixEnd, place < landing.count {
            // …and up again, left to right, as the record now at its place.
            record = landing[place]
            turnedUp = true
            flip -= Ease.inOut((time - mixEnd - Self.gap(Pace.upGap, n) * Double(place)) / Pace.upTime)
        }
        var out = TrickRecord(item: record.item, pose: spot.pose(flip: flip), z: spot.z, played: record.played,
                              tag: "shuffle-\(k)")
        if time >= dealEnd { out.plainBack = Self.plainBack(k) }

        // Dealt: lifted out over a low arc into its place.
        let deal = Ease.inOut((time - Self.gap(Pace.dealGap, n) * Double(k)) / Pace.dealTime)
        if deal < 1 {
            let slot = start.slot
            out.pose = Self.arc(slot.pose, out.pose, rise: 0.35, deal)
            out.z = deal > 0 ? 300 : slot.z
            out.opacity = max(slot.opacity, Ease.clamp(deal * 4))
            out.brightness = mixValue(slot.brightness, -0.001, deal)
            return out
        }

        // Filed back: the back of the crate first, then the ones tipped
        // toward you (the open record never left).
        guard let fileAt, let landing, time >= fileAt else { return out }
        let order = (0..<n).sorted { a, b in
            func key(_ p: Int) -> (Int, Int) {
                guard p < landing.count else { return (-1, p) } // spare sleeves first
                let d = landing[p].depth
                return d > 0 ? (0, -d) : (1, d)
            }
            return key(a) < key(b)
        }
        let turn = Double(order.firstIndex(of: place) ?? 0)
        let f = Ease.inOut((time - fileAt - turn * Self.gap(Pace.fileGap, n)) / Pace.fileTime)
        guard f > 0 else { return out }
        // A spare sleeve (the queue shrank) goes in at the back, face down.
        let slot = turnedUp ? record.slot
            : QueueCrateView.slot(depth: QueueCrateView.depthBehind + place)
        var pose = Self.arc(out.pose, slot.pose, rise: 0.3, f)
        // A little settle as it lands.
        pose.y -= 0.014 * Ease.bump((f - 0.85) / 0.15)
        out.pose = pose
        out.z = f < 0.6 ? 320 - turn : slot.z
        out.opacity = mixValue(1, slot.opacity, Ease.clamp((f - 0.5) / 0.5))
        out.brightness = mixValue(-0.001, slot.brightness, Ease.clamp((f - 0.5) / 0.5))
        out.plainBack = nil
        return out
    }

    /// A face-down sleeve's back: black card mostly, now and then kraft
    /// (as the crate's backs are), by the sleeve, not the record in it.
    static func plainBack(_ k: Int) -> Int { (k * 5 + 1) % 3 == 0 ? 1 : 0 }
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

    /// A plain sleeve back (0 black, 1 kraft), nothing on it to tell whose.
    func plainBack(_ kind: Int, size: CGFloat) -> NSImage {
        let key = "plain|\(kind)|\(Int(size.rounded()))"
        if let hit = cache[key] { return hit }
        let content = PlainSleeveBack(kraft: kind == 1, size: size)
            .scaleEffect(x: 1, y: -1) // drawn to read the right way up from behind
            .padding(Self.pad)
            .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: content)
        renderer.scale = scale
        let image = renderer.nsImage ?? NSImage(size: NSSize(width: size, height: size))
        cache[key] = image
        return image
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

    /// Every time the crate view was worked out, and the deck under it
    /// redrawn (offscreen benchmarks read these).
    private(set) var totalBodies = 0
    private(set) var totalDeckFrames = 0

    /// The crate view worked out again (cheap to call: a count).
    func countBody() {
        totalBodies += 1
        if link != nil { bodies += 1 }
    }

    /// The deck under the crate redrawn (its platter turning).
    func countDeckFrame() { totalDeckFrames += 1 }

    /// The deck's sleeve and its record worked out again.
    private(set) var totalSleeves = 0
    private(set) var totalRecords = 0
    func countSleeve() { totalSleeves += 1 }
    func countRecord() { totalRecords += 1 }

    /// The bottom bar's played row worked out again.
    private(set) var totalPlayedRows = 0
    func countPlayedRow() { totalPlayedRows += 1 }
    /// How many played records it showed whole, last time (tests read it).
    private(set) var playedRowShown = 0
    func notePlayedRow(shown: Int) { playedRowShown = shown }
    /// Where the played row's covers and the search field are, in the window
    /// (tests check that one never lies over the other).
    var playedRowFrame: CGRect = .zero
    /// How far the played row is scrolled (pt).
    var playedRowOffset: CGFloat = 0
    var searchFrame: CGRect = .zero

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
