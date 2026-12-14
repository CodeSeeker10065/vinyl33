import AppKit
import QuartzCore
import SwiftUI

// The crate acting out shuffle and repeat. Each trick is worked out from
// the time since it started (one function of time, so a frame is the same
// live or rendered offscreen), and while one runs the records are drawn as
// flat pictures (rendered once) moved only by their projection: no record
// is laid out or redrawn frame by frame.
//
// · Shuffle: one slow, calm pass. The moment it's pressed, the records on
//   view lift up out of the crate and fan out in the air in a wide arc, a
//   clear gap between every two covers; a finger runs slowly along the
//   hand, each cover coming up out of it in turn so you can see it (on
//   back and forth, as slowly, while YouTube Music's new order is awaited);
//   then the records move into the new order (the ones out of place ride
//   over the others into their new spots) and drop back into the crate in
//   it one after another, the back first, the open record last. Up in the
//   air no cover lies on another while the hand is at rest.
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

// MARK: - Shuffle: up in the air, browsed, put in the new order, dropped back in

/// One slow, calm pass. The records on view lift out of the crate the
/// moment shuffle is pressed and fan out in the air like a hand of cards;
/// then they are browsed, one cover at a time, a finger running slowly
/// along the hand (each cover comes up out of the hand in turn, so you see
/// it); once YouTube Music's new order is in, the records move into it
/// (the ones out of place ride over the others and come down in their new
/// spots) and drop back into the crate in that order, the back first and
/// the open record last.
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
    /// Where each lifted record is in the hand (0 = far left): as they
    /// were stacked in the crate, so the hand keeps the crate's overlaps as
    /// it opens out and no record jumps over another.
    private let places: [Int]
    /// When the hand starts moving into the new order (nil: still browsing).
    private(set) var switchAt: Double?
    /// The records on view in the new order, in the order they drop back
    /// in: the back of the crate first, the open record last.
    private(set) var landing: [Record] = []
    /// The move into the new order.
    private var plan = Reorder()

    private struct Reorder {
        /// Records in the new hand, and where each is in it (by key).
        var count = 0
        var place: [String: Int] = [:]
        /// Out of place: these ride over the others to their new spots
        /// (the rest just slide along, keeping their order).
        var movers: Set<String> = []
        /// Lifted records no longer on view, and records new to it.
        var leaving: [Int] = []
        var arriving: [Int] = []
        /// Nothing changes (no new order came): straight back in.
        var still = true
        /// The movers and the newcomers take turns, left to right by
        /// their new places (and the leaving ones by where they hung).
        var turn: [String: Int] = [:]
        var turns = 0
    }

    /// One mover's (or newcomer's) turn in the move into the new order, as
    /// shares of it: up onto the outer lane from `up`, along it, and down
    /// into its new place from `down`, each record a little after the one
    /// before, so they go one after another rather than all at once.
    private static let laneTime = 0.16
    private func turnWindow(_ key: String) -> (up: Double, down: Double) {
        let k = Double(plan.turn[key] ?? 0)
        let step = plan.turns > 1 ? 0.26 / Double(plan.turns - 1) : 0
        return (k * step, 0.58 + k * step)
    }

    // MARK: Pace (seconds) — every timing of the shuffle, to tune here

    enum Pace {
        /// Up out of the crate and opened into the fan.
        static let lift = 1.0
        /// Browsing: each cover rising out of the hand and settling back
        /// before the next; the whole pass along the hand is held between
        /// these (a long or short hand).
        static let perCover = 0.45
        static let browseMin = 2.0, browseMax = 5.5
        /// Into the new order, the records moving one after another.
        static let reorder = 1.6
        /// A beat in the new order before the drop.
        static let settle = 0.3
        /// One record's drop, the gap between two records starting theirs,
        /// and the whole drop at most (a long queue closes the gaps up).
        static let landTime = 0.7
        static let landGap = 0.15
        static let dropMax = 2.0
        /// No new order by then: back into the crate as they were (well
        /// after the longest browse, so it never cuts a pass short).
        static let timeout = 12.0
    }

    static var fanAt: Double { Pace.lift }
    /// One slow pass of the finger along the hand, end to end.
    let browse: Double
    var browsed: Double { Self.fanAt + browse }
    static var switchTime: Double { Pace.reorder }
    static var settle: Double { Pace.settle }
    static var timeout: Double { Pace.timeout }
    static var landTime: Double { Pace.landTime }
    /// Between records dropping in.
    static func landGap(_ count: Int) -> Double {
        count > 1 ? min(Pace.landGap, (Pace.dropMax - Pace.landTime) / Double(count - 1)) : 0
    }
    static func browseTime(count: Int) -> Double {
        min(max(Pace.perCover * Double(count), Pace.browseMin), Pace.browseMax)
    }
    /// The longest a shuffle takes once the order is known at `orderAt`
    /// (for snapshot films).
    static func longest(orderAt: Double) -> Double {
        max(min(orderAt, timeout), fanAt + Pace.browseMax) + switchTime + settle + Pace.dropMax
    }

    init(lifted: [Record], open: Int) {
        self.lifted = lifted
        self.open = open
        browse = Self.browseTime(count: lifted.count)
        let hand = lifted.indices.sorted { (lifted[$0].slot.z, $0) < (lifted[$1].slot.z, $1) }
        var places = [Int](repeating: 0, count: lifted.count)
        for (p, i) in hand.enumerated() { places[i] = p }
        self.places = places
    }

    /// When the records start dropping back in (once the order is known).
    var dropAt: Double? {
        switchAt.map { $0 + (plan.still ? 0 : Self.switchTime + Self.settle) }
    }

    /// When the last record has settled (once the order is known).
    var duration: Double? {
        dropAt.map { $0 + Self.landGap(landing.count) * Double(max(landing.count - 1, 0)) + Self.landTime }
    }

    /// The order is known at `time` (the new one, or the old one if none
    /// came): once the finger has been along the whole hand, the records
    /// move into it and drop back in. Till then they go on being browsed.
    mutating func drop(_ records: [Record], at time: Double) {
        switchAt = max(time + 0.02, browsed)
        landing = records
        var plan = Reorder()
        plan.count = records.count
        let hand = records.indices.sorted { (records[$0].slot.z, $0) < (records[$1].slot.z, $1) }
        for (p, j) in hand.enumerated() { plan.place[records[j].item.key] = p }
        let liftedKeys = Set(lifted.map(\.item.key))
        plan.leaving = lifted.indices.filter { plan.place[lifted[$0].item.key] == nil }
        plan.arriving = records.indices.filter { !liftedKeys.contains(records[$0].item.key) }
        // The records staying, left to right as they hang: the longest run
        // already in the new order slides along; the others ride over it.
        let staying = lifted.indices.filter { plan.place[lifted[$0].item.key] != nil }
            .sorted { places[$0] < places[$1] }
        let targets = staying.map { plan.place[lifted[$0].item.key]! }
        let kept = Self.longestRising(targets, keep: staying.map { places[$0] })
        plan.movers = Set(staying.indices.filter { !kept.contains($0) }.map { lifted[staying[$0]].item.key })
        let goers = (Array(plan.movers) + plan.arriving.map { records[$0].item.key })
            .sorted { plan.place[$0]! < plan.place[$1]! }
        for (k, key) in goers.enumerated() { plan.turn[key] = k }
        plan.turns = goers.count
        plan.leaving.sort { places[$0] < places[$1] }
        plan.still = plan.leaving.isEmpty && plan.arriving.isEmpty
            && staying.allSatisfy { plan.place[lifted[$0].item.key] == places[$0] }
        self.plan = plan
    }

    /// The longest rising run of `targets` (as a set of indices), favouring
    /// the records that stay where they are (`targets[i] == keep[i]`).
    private static func longestRising(_ targets: [Int], keep: [Int]) -> Set<Int> {
        guard !targets.isEmpty else { return [] }
        let weight = targets.indices.map { targets[$0] == keep[$0] ? 1.5 : 1.0 }
        var best = weight, previous = [Int](repeating: -1, count: targets.count)
        for i in targets.indices {
            for j in 0..<i where targets[j] < targets[i] && best[j] + weight[i] > best[i] {
                best[i] = best[j] + weight[i]
                previous[i] = j
            }
        }
        var i = best.indices.max { (best[$0], $0) < (best[$1], $1) }!
        var out = Set<Int>()
        while i >= 0 {
            out.insert(i)
            i = previous[i]
        }
        return out
    }

    // MARK: The hand

    // The records are held up over the bin in a wide fan: each on its own
    // spoke round one pivot, a clear gap to the next, all in one plane
    // turned to face you. Shapes in one plane that don't touch never
    // overlap on screen, so while the hand is up no cover lies on another;
    // a record lifted out along its spoke only moves further from the rest.

    /// The hand's plane: leaned back and turned to face the camera.
    private static let handTilt = 40.0, handTurn = 11.0
    /// Where in the plane the fan's pivot is (record sizes from the plane's
    /// origin, which sits over the open record's hinge), and how far out
    /// from it anything may reach (a record out on the outer lane), so the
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
    /// fits: spokes far enough apart for the gaps, and the outer lane
    /// still within reach.
    static func handLayout(count: Int) -> (step: Double, size: Double, radius: Double) {
        let lanes = 2 + gap
        var step = count > 1 ? maxSpread / Double(count - 1) : 1
        var size = min(maxSize, reach * step / (1 + gap + lanes * step))
        let radius = reach - size * lanes
        step = min(step, size * (1 + gap) / radius)
        if count < 2 { size = maxSize }
        return (step, size, radius)
    }

    /// A place in the hand (fractional while sliding): its spoke's angle,
    /// the record's size, the spoke's length.
    private struct Spoke {
        var angle: Double
        var size: Double
        var radius: Double

        static func mix(_ a: Spoke, _ b: Spoke, _ t: Double) -> Spoke {
            Spoke(angle: mixValue(a.angle, b.angle, t), size: mixValue(a.size, b.size, t),
                  radius: mixValue(a.radius, b.radius, t))
        }

        /// How far out the outer lane is: clear past the others' tops.
        var lane: Double { size * (1 + ShuffleFlight.gap) }
    }

    private static func spoke(place: Double, count: Int) -> Spoke {
        let layout = handLayout(count: count)
        return Spoke(angle: (place - Double(count - 1) / 2) * layout.step, size: layout.size,
                     radius: layout.radius)
    }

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

    /// On `spoke`, `out` further out along it, a little bigger by `grow`,
    /// the whole hand turned by `sway` radians and raised `bob`.
    private static func handPose(_ spoke: Spoke, out: Double = 0, grow: Double = 1,
                                 sway: (angle: Double, bob: Double) = (0, 0)) -> RecordPose {
        let angle = spoke.angle + sway.angle
        let r = spoke.radius + out
        return planePose(a: pivot.a + r * sin(angle), b: pivot.b + sway.bob + r * cos(angle),
                         spin: angle * 180 / .pi, scale: spoke.size * grow)
    }

    /// Place `place` in a hand of `count`.
    static func handPose(place: Double, count: Int) -> RecordPose {
        handPose(spoke(place: place, count: count))
    }

    /// The whole hand sways gently as one while it's up (so the gaps stay
    /// as they are).
    private static func sway(at time: Double) -> (angle: Double, bob: Double) {
        let held = time - fanAt
        guard held > 0 else { return (0, 0) }
        let amount = Ease.clamp(held / 0.9)
        let phase = 2 * .pi * held / 2.8
        return (0.02 * amount * sin(phase), 0.012 * amount * sin(phase * 0.5))
    }

    /// Down at the back of the crate, out of sight (where records that left
    /// the view go).
    static func backPose(near pose: RecordPose) -> RecordPose {
        RecordPose(x: pose.x * 0.6, y: 0.04, z: -0.36, tilt: CrateDivider.lean, turn: 0, spin: 0, scale: 0.96)
    }

    /// Stacking in the hand, left under right (as in the crate).
    private static func handZ(_ place: Double) -> Double { 140 + place }

    // MARK: Browsing

    /// Where the browsing finger is `time` seconds in (a place in the hand;
    /// off either end at the turns): one steady pass from left to right,
    /// then on back and forth, as slowly, while the new order is awaited.
    /// Each cover gets about `Pace.perCover` seconds of it.
    private func finger(at time: Double) -> Double {
        let passes = max(time - Self.fanAt, 0) / browse
        let k = passes.rounded(.down), f = passes - k
        let along = Int(k) % 2 == 0 ? f : 1 - f
        let overhang = 0.7 // the finger starts and turns just off the ends
        let span = Double(lifted.count - 1) + 2 * overhang
        return span * along - overhang
    }

    /// How far each lifted record is up out of the hand, being looked at
    /// (0…1), and the spotlight on it: the others a shade darker while
    /// browsing, fading out as the hand moves into the new order.
    private func browsing(_ i: Int, at time: Double) -> (up: Double, dim: Double) {
        let d = Double(places[i]) - finger(at: time)
        // Fully up while the finger is on it, down again before the finger
        // is far into the next (one cover at a time, rising and settling).
        let a = abs(d)
        let up = a <= 0.1 ? 1 : a >= 0.7 ? 0 : 0.5 * (1 + cos(.pi * (a - 0.1) / 0.6))
        let fade = switchAt.map { 1 - Ease.inOut((time - $0) / 0.5) } ?? 1
        let light = Ease.inOut((time - Self.fanAt) / 0.5) * fade
        return (up * fade, -0.12 * light * (1 - up))
    }

    // MARK: Every record, moment by moment

    /// Every record in the trick `time` seconds in.
    func records(at time: Double) -> [TrickRecord] {
        if let dropAt, time >= dropAt { return dropRecords(at: time, from: dropAt) }
        if time < Self.fanAt {
            return lifted.indices.map { i in
                let record = lifted[i]
                let lift = liftPose(i, at: time)
                return TrickRecord(item: record.item, pose: lift.pose, z: lift.z,
                                   brightness: mixValue(record.slot.brightness, -0.001, Ease.clamp(lift.u * 2.5)),
                                   played: record.played)
            }
        }
        var out = lifted.indices.compactMap { liftedInAir($0, at: time) }
        if switchAt != nil { out += plan.arriving.map { arrivingInAir($0, at: time) } }
        return out
    }

    /// Up out of the crate as one neat stack (the crate's order kept, the
    /// open record leading), then opened out along the arc like a fan,
    /// every record to its own place, none passing another.
    private func liftPose(_ i: Int, at time: Double) -> (pose: RecordPose, u: Double, z: Double) {
        let n = lifted.count
        let start = lifted[i].slot.pose
        let place = places[i]
        let delay = 0.025 * Double(abs(i - open))
        let u = Ease.clamp((time - delay) / (Self.fanAt - delay))
        let rise = Ease.out(u / 0.5)
        let middle = Double(n - 1) / 2
        let spread = Ease.inOut((u - 0.38) / 0.62)
        let fan = Self.handPose(place: mixValue(middle, Double(place), spread), count: n)
        var up = RecordPose.mix(start, fan, 0.3)
        up.y = max(start.y, fan.y) + 0.3
        up.scale = (start.scale + fan.scale) / 2
        return (RecordPose.bezier(start, up, fan, rise), u, Self.handZ(Double(place)))
    }

    /// How far through the move into the new order (0…1).
    private func switching(at time: Double) -> Double {
        guard let switchAt, !plan.still else { return 0 }
        return Ease.clamp((time - switchAt) / Self.switchTime)
    }

    /// A lifted record up in the hand: browsed, then moved to its new place
    /// (riding over the others if it's out of place) or, no longer on
    /// view, sinking away into the back of the crate (nil once gone).
    private func liftedInAir(_ i: Int, at time: Double) -> TrickRecord? {
        let record = lifted[i]
        let n = lifted.count
        let sway = Self.sway(at: time)
        let look = browsing(i, at: time)
        let from = Self.spoke(place: Double(places[i]), count: n)
        let raised = from.lane * 0.85 * look.up
        let grow = 1 + 0.2 * look.up
        let zLook = 25 * look.up
        let u = switching(at: time)
        guard let place = plan.place[record.item.key] else {
            // Leaving: sinks back from where it hangs, gone before the
            // others close up.
            let hanging = Self.handPose(from, out: raised, grow: grow, sway: sway)
            guard let switchAt, !plan.still, time > switchAt else {
                return TrickRecord(item: record.item, pose: hanging, z: Self.handZ(Double(places[i])) + zLook,
                                   brightness: -0.001 + look.dim, played: record.played)
            }
            // One after another, from the left.
            let k = Double(plan.leaving.firstIndex(of: i) ?? 0)
            let start = plan.leaving.count > 1 ? k * 0.25 / Double(plan.leaving.count - 1) : 0
            let s = Ease.inOut((u - start) / 0.3)
            guard s < 1 else { return nil }
            var over = hanging
            over.y += 0.15
            over.z -= 0.15
            return TrickRecord(item: record.item,
                               pose: RecordPose.bezier(hanging, over, Self.backPose(near: hanging), s),
                               z: 60 + Double(places[i]), opacity: 1 - Ease.inOut(s / 0.55),
                               brightness: -0.001 + look.dim, played: record.played)
        }
        let to = Self.spoke(place: Double(place), count: plan.count)
        let mover = plan.movers.contains(record.item.key)
        // The rest slide along together (keeping their order) while the
        // movers ride over them, one after another.
        var slide = Ease.inOut((u - 0.12) / 0.48)
        var ride = 0.0
        if mover {
            let turn = turnWindow(record.item.key)
            let lane = Self.laneTime
            slide = Ease.inOut((u - turn.up - lane) / (turn.down - turn.up - lane))
            ride = Ease.inOut((u - turn.up) / lane) - Ease.inOut((u - turn.down) / lane)
        }
        let spoke = Spoke.mix(from, to, slide)
        ride *= spoke.lane
        let pose = Self.handPose(spoke, out: max(raised, ride), grow: grow, sway: sway)
        let z = mover && u > 0 && u < 1
            ? 180 + Double(place)
            : Self.handZ(mixValue(Double(places[i]), Double(place), slide)) + zLook
        return TrickRecord(item: record.item, pose: pose, z: z, brightness: -0.001 + look.dim,
                           played: record.played)
    }

    /// A record new to the view: shows up out on the outer lane over its
    /// new place and comes down into the gap left for it.
    private func arrivingInAir(_ j: Int, at time: Double) -> TrickRecord {
        let record = landing[j]
        let place = plan.place[record.item.key] ?? 0
        let u = switching(at: time)
        let to = Self.spoke(place: Double(place), count: plan.count)
        let turn = turnWindow(record.item.key)
        let pose = Self.handPose(to, out: to.lane * (1 - Ease.inOut((u - turn.down) / Self.laneTime)),
                                 sway: Self.sway(at: time))
        return TrickRecord(item: record.item, pose: pose, z: u < 1 ? 170 + Double(place) : Self.handZ(Double(place)),
                           opacity: Ease.inOut((u - turn.up) / 0.22), played: record.played)
    }

    /// Back into the crate one after another, each from its place in the
    /// hand. On the way down a record already stacks as it will in the
    /// crate, under the hand still up, so none jumps over another as it
    /// lands.
    private func dropRecords(at time: Double, from dropAt: Double) -> [TrickRecord] {
        let gap = Self.landGap(landing.count)
        var out: [TrickRecord] = []
        for (j, record) in landing.enumerated() {
            let at = dropAt + gap * Double(j)
            let hanging: TrickRecord? = if let i = lifted.firstIndex(where: { $0.item.key == record.item.key }) {
                liftedInAir(i, at: min(time, at))
            } else {
                arrivingInAir(j, at: min(time, at))
            }
            let source = hanging?.pose ?? Self.backPose(near: record.slot.pose)
            guard time >= at else {
                out.append(TrickRecord(item: record.item, pose: source, z: hanging?.z ?? 80,
                                       opacity: hanging?.opacity ?? 0,
                                       brightness: hanging?.brightness ?? -0.001, played: record.played))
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
                                   brightness: mixValue(hanging?.brightness ?? -0.001, record.slot.brightness,
                                                        Ease.clamp((e - 0.5) / 0.5)),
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
