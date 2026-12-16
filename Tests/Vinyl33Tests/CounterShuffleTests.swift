import AppKit
import Testing
import WebKit
@testable import Vinyl33

// MARK: - Helpers

private func item(_ key: String, current: Bool = false) -> QueueItem {
    QueueItem(key: key, videoId: key, title: key, artist: "", duration: "", artwork: "",
              current: current, autoplay: false)
}

/// The open record and the records dealt out round it, from a queue
/// (`keys`) playing `current` (the open one).
private func spread(_ keys: [String], current: Int = 0)
    -> (open: CounterShuffle.Record?, row: [CounterShuffle.Record]) {
    let list = keys.enumerated().map { item($1, current: $0 == current) }
    return CounterShuffle.spread(list, focus: current) { record in
        (keys.firstIndex(of: record.key) ?? current) < current
    }
}

private func keys(_ count: Int, _ prefix: String = "k") -> [String] {
    (0..<count).map { "\(prefix)\($0)" }
}

/// YouTube Music's shuffle of `keys` playing `current`: that one first,
/// all the others after it (played ones too) in another order.
private func shuffled(_ keys: [String], current: Int = 0) -> [String] {
    var rest = keys
    let playing = rest.remove(at: current)
    var generator = SeededGenerator(seed: 7)
    rest.shuffle(using: &generator)
    return [playing] + rest
}

/// A run over a queue of `count` playing its first record.
private func run(_ count: Int) -> CounterShuffle {
    let s = spread(keys(count))
    return CounterShuffle(dealt: s.row, open: s.open)
}

/// The phase every 1/60 s from 0 to `end`, with repeats run together.
private func phases(_ run: CounterShuffle, until end: Double) -> [CounterShuffle.Phase] {
    var out: [CounterShuffle.Phase] = []
    for frame in 0...Int(end * 60) {
        let phase = run.phase(at: Double(frame) / 60)
        if out.last != phase { out.append(phase) }
    }
    return out
}

private func close(_ a: RecordPose, _ b: RecordPose, within e: Double = 1e-6) -> Bool {
    abs(a.x - b.x) < e && abs(a.y - b.y) < e && abs(a.z - b.z) < e && abs(a.tilt - b.tilt) < e
        && abs(a.turn - b.turn) < e && abs(a.spin - b.spin) < e && abs(a.scale - b.scale) < e
}

/// Lying face down (turned more than half over).
private func faceDown(_ record: TrickRecord) -> Bool {
    record.pose.tilt < CrateCamera.elevation - 90
}

/// Every record ends at rest in its crate slot, and the open one never
/// moved.
private func endsInTheCrate(_ run: CounterShuffle) -> Bool {
    guard let duration = run.duration, let landing = run.landing else { return false }
    let drawn = run.records(at: duration)
    let open = run.open.map { open in
        drawn.contains { $0.item.key == open.item.key && close($0.pose, open.slot.pose) }
    } ?? true
    // (A spare sleeve, the queue shrunk, goes in face down: whose it is
    // doesn't matter.)
    return open && landing.allSatisfy { record in
        drawn.contains { $0.item.key == record.item.key && close($0.pose, record.slot.pose) }
    }
}

/// From frame to frame (1/120 s) nothing jumps, nothing pops in or out,
/// and a record only turns into another while it lies face down (nothing
/// ever sinks into the crate or rises out of it mid-way).
private func movesSmoothly(_ run: CounterShuffle, until end: Double) -> Bool {
    var previous: [String: TrickRecord] = [:]
    for frame in 0...Int(end * 120) {
        let time = Double(frame) / 120
        let drawn = run.records(at: time)
        let now = Dictionary(drawn.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        if now.count != drawn.count { return false } // one drawn twice
        for (id, record) in now {
            if let before = previous[id] {
                let p = record.pose, q = before.pose
                let jump = max(abs(p.x - q.x), abs(p.y - q.y), abs(p.z - q.z), abs(p.scale - q.scale))
                // (A turn over takes 0.6 s: up to 7.5° a frame.)
                if jump > 0.08 || abs(p.tilt - q.tilt) > 8 || abs(p.spin - q.spin) > 4 { return false }
                if record.item.key != before.item.key, !(faceDown(record) && faceDown(before)) {
                    return false // turned into another in sight
                }
                if record.opacity < before.opacity - 0.2 || record.opacity > before.opacity + 0.2 {
                    return false
                }
            } else if frame > 0, record.opacity > 0.15 {
                return false // popped in
            }
        }
        for (id, before) in previous where now[id] == nil && before.opacity > 0.15 {
            return false // popped out
        }
        previous = now
    }
    return true
}

/// Turned face up, place by place, the records read `keys`.
private func reads(_ run: CounterShuffle, _ keys: [String]) -> Bool {
    guard let fileAt = run.fileAt else { return false }
    let drawn = run.records(at: fileAt - 0.01).filter { $0.tag != nil }
    let byPlace = (0..<run.dealt.count).map { place in
        drawn.min { a, b in
            let p = CounterShuffle.spot(place, count: run.dealt.count).pose(flip: 0)
            func d(_ r: TrickRecord) -> Double { abs(r.pose.x - p.x) + abs(r.pose.y - p.y) + abs(r.pose.z - p.z) }
            return d(a) < d(b)
        }
    }
    return byPlace.prefix(keys.count).map { $0?.item.key } == keys
        && drawn.allSatisfy { !faceDown($0) }
}

// MARK: - The pass

@Suite struct CounterShuffleTests {
    @Test func everyRecordButTheOpenOneIsDealtOut() {
        // Playing the 3rd of 9: the two played (in front) and the six to
        // come, read left to right; the one playing stays in the crate.
        let s = spread(keys(9), current: 2)
        #expect(s.open?.item.key == "k2")
        #expect(s.row.map(\.item.key) == ["k0", "k1", "k3", "k4", "k5", "k6", "k7", "k8"])
        // A long queue: what fits the stage.
        #expect(spread(keys(50)).row.count == CounterShuffle.Pace.most)
        #expect(spread(keys(50), current: 20).row.map(\.item.key).prefix(6) == ["k15", "k16", "k17", "k18", "k19", "k21"])
    }

    @Test func onTimeOrderPlaysOncePastEveryPhase() {
        var run = run(9) // eight dealt out
        #expect(abs(run.dealEnd - 3.0) < 1e-9) // 7 × 0.3 + 0.9
        #expect(abs(run.mixAt - 4.16) < 1e-9) // + 7 × 0.08 + 0.6
        let order = shuffled(keys(9))
        run.order(spread(order).row, at: 1.5)
        #expect(run.changed)
        // Mixed at least 2.5 s (three rounds of swaps).
        #expect((run.mixEnd ?? 0) - run.mixAt >= 2.5)
        let duration = run.duration ?? 0
        // 4.16 + 2.7 mix + 7 × 0.15 + 0.6 up + 0.5 hold + 7 × 0.3 + 0.9 file.
        #expect(abs(duration - 12.01) < 1e-9)
        #expect(phases(run, until: duration + 0.5) == [.deal, .faceDown, .mix, .faceUp, .hold, .file, .done])
        #expect(reads(run, Array(order.dropFirst())))
        #expect(endsInTheCrate(run))
        #expect(movesSmoothly(run, until: duration + 0.2))
    }

    @Test func theOpenRecordNeverMoves() {
        var run = run(9)
        run.order(spread(shuffled(keys(9))).row, at: 1)
        let open = try! #require(run.open)
        for frame in 0...Int((run.duration ?? 0) * 30) {
            let drawn = run.records(at: Double(frame) / 30)
            #expect(drawn.contains { $0.item.key == open.item.key && close($0.pose, open.slot.pose) })
        }
    }

    @Test func mixedFaceDownWithNoCoverInSight() {
        var run = run(9)
        run.order(spread(shuffled(keys(9))).row, at: 1)
        for frame in Int(run.mixAt * 60)...Int((run.mixEnd ?? 0) * 60) {
            let sleeves = run.records(at: Double(frame) / 60).filter { $0.tag != nil }
            #expect(sleeves.allSatisfy { faceDown($0) && $0.plainBack != nil })
        }
        // Sliding about: every round swaps two pairs.
        #expect(run.swaps.prefix(3).allSatisfy { $0.count == 2 })
    }

    @Test func aLateOrderMeetsFreshSwapsNeverTheSameTwice() {
        var run = run(9)
        run.order(spread(shuffled(keys(9))).row, at: 6.0)
        // The round under way at 6.0 is finished, then they're turned up.
        let mixEnd = run.mixEnd ?? 0
        #expect(mixEnd >= 6.0 && mixEnd < 6.0 + CounterShuffle.Pace.beat)
        let duration = run.duration ?? 0
        #expect(phases(run, until: duration + 0.5) == [.deal, .faceDown, .mix, .faceUp, .hold, .file, .done])
        // Every round mixes, and no pair is swapped again before all the
        // others have been (never the same twice running).
        let rounds = Int(((mixEnd - run.mixAt) / CounterShuffle.Pace.beat).rounded())
        let used = run.swaps.prefix(rounds).flatMap { $0 }
        #expect(run.swaps.prefix(rounds).allSatisfy { !$0.isEmpty })
        #expect(Set(used).count == used.count)
        #expect(zip(run.swaps, run.swaps.dropFirst()).allSatisfy { Set($0).isDisjoint(with: $1) })
        #expect(endsInTheCrate(run))
        #expect(movesSmoothly(run, until: duration + 0.2))
    }

    @Test func theOrderLandingChangesNothingAlreadyDrawn() {
        // The crate swaps in the run with its order mid-flight: the frame
        // then must be the frame it would have drawn anyway.
        let order = spread(shuffled(keys(9))).row
        for at in [1.5, 3.5, 5.0, 6.3, 7.9] {
            let waiting = run(9)
            var known = waiting
            known.order(order, at: at)
            let a = waiting.records(at: at), b = known.records(at: at)
            #expect(a.count == b.count)
            #expect(zip(a, b).allSatisfy { $0.id == $1.id && close($0.pose, $1.pose) })
        }
    }

    @Test func noOrderTurnsThemUpAsTheyWereAtEightSeconds() {
        #expect(CounterShuffle.Pace.timeout == 8)
        #expect(ShuffleOrderWait.limit == 8)
        var run = run(9)
        run.giveUp(at: CounterShuffle.Pace.timeout)
        #expect(!run.changed)
        #expect(run.landing == run.dealt)
        let mixEnd = run.mixEnd ?? 0
        #expect(mixEnd >= 8 && mixEnd < 8 + CounterShuffle.Pace.beat)
        let duration = run.duration ?? 0
        #expect(phases(run, until: duration + 0.5) == [.deal, .faceDown, .mix, .faceUp, .hold, .file, .done])
        #expect(reads(run, keys(9).dropFirst().map { $0 }))
        #expect(endsInTheCrate(run))
        #expect(movesSmoothly(run, until: duration + 0.2))
    }

    @Test func aRefusedPressTurnsThemStraightBackUp() {
        var run = run(9)
        run.giveUp(at: 0.3)
        // No mixing: face down, then face up as they were.
        #expect(run.mixEnd == run.mixAt)
        let duration = run.duration ?? 0
        #expect(phases(run, until: duration + 0.5) == [.deal, .faceDown, .faceUp, .hold, .file, .done])
        #expect(reads(run, keys(9).dropFirst().map { $0 }))
        #expect(endsInTheCrate(run))
        #expect(movesSmoothly(run, until: duration + 0.2))
        // Every record back in the very slot it came from.
        let drawn = run.records(at: duration)
        #expect(run.dealt.allSatisfy { r in drawn.contains { $0.item.key == r.item.key && close($0.pose, r.slot.pose) } })
    }

    @Test func aSecondOrderIsIgnored() {
        var run = run(9)
        run.order(spread(shuffled(keys(9))).row, at: 2)
        let first = run
        run.order(run.dealt, at: 3)
        run.giveUp(at: 4)
        #expect(run.landing == first.landing && run.mixEnd == first.mixEnd)
    }

    @Test func shuffleOffPutsTheOriginalOrderBack() {
        // Shuffled, playing the first; switched off, YouTube Music puts the
        // queue back as it was, the one playing 4th, three played in front.
        let original = keys(10)
        let now = shuffled(original, current: 3)
        let before = spread(now, current: 0)
        var run = CounterShuffle(dealt: before.row, open: before.open)
        let after = spread(original, current: 3)
        run.order(after.row, at: 1.2)
        #expect(run.changed)
        #expect(run.landing?.map(\.item.key) == ["k0", "k1", "k2", "k4", "k5", "k6", "k7", "k8", "k9"])
        // The played ones filed in front of the open record, tipped toward you.
        #expect(run.landing?.prefix(3).allSatisfy { $0.depth < 0 && $0.played } == true)
        let duration = run.duration ?? 0
        #expect(reads(run, ["k0", "k1", "k2", "k4", "k5", "k6", "k7", "k8", "k9"]))
        #expect(endsInTheCrate(run))
        #expect(movesSmoothly(run, until: duration + 0.2))
    }

    @Test(arguments: 1...7)
    func shortQueues(count: Int) {
        let s = spread(keys(count))
        guard count > 1 else {
            #expect(s.row.isEmpty) // the one playing: nothing to shuffle
            return
        }
        var run = CounterShuffle(dealt: s.row, open: s.open)
        // One row, the full pace, nothing closed up.
        #expect(abs(run.dealEnd - (Double(count - 2) * 0.3 + 0.9)) < 1e-9)
        run.order(spread(shuffled(keys(count))).row, at: 0.5)
        let duration = run.duration ?? 0
        let n = Double(count - 2)
        let mix = count > 2 ? 2.7 : 0.9
        #expect(abs(duration - (run.dealEnd + n * 0.08 + 0.6 + mix + n * 0.15 + 0.6 + 0.5 + n * 0.3 + 0.9)) < 1e-9)
        // Laid out: every record in its own place, left to right, a clear
        // step between neighbours, one row.
        let row = run.records(at: run.dealEnd).filter { $0.tag != nil }
        let xs = row.map(\.pose.x)
        #expect(zip(xs, xs.dropFirst()).allSatisfy { $1 - $0 > 0.3 })
        #expect(Set(row.map { ($0.pose.y * 1000).rounded() }).count == 1 || count == 2)
        #expect(reads(run, Array(shuffled(keys(count)).dropFirst())))
        #expect(endsInTheCrate(run))
        #expect(movesSmoothly(run, until: duration + 0.2))
    }

    @Test func aLongQueueTakesNoLongerThanEight() {
        let order = shuffled(keys(50))
        var run = run(50)
        #expect(run.dealt.count == 14)
        // Two rows of seven.
        let rows = Set(run.records(at: run.dealEnd).filter { $0.tag != nil }.map { ($0.pose.y * 100).rounded() })
        #expect(rows.count >= 2)
        #expect(abs(run.dealEnd - 3.0) < 1e-9)
        run.order(spread(order).row, at: 1)
        let duration = run.duration ?? 0
        #expect(abs(duration - CounterShuffle.longest(orderAt: 1)) < 1e-9)
        #expect(duration <= 12.1)
        #expect(reads(run, Array(order.dropFirst().prefix(14))))
        #expect(endsInTheCrate(run))
        #expect(movesSmoothly(run, until: duration + 0.2))
    }

    @Test func aQueueThatShrankOrGrewStillFilesBackSmoothly() {
        // Fewer records than places: the spare sleeve goes in face down at
        // the back; more: the new ones fade in where they stand.
        var shrank = run(6)
        shrank.order(spread(["k0", "k3", "k1", "k2"]).row, at: 1)
        #expect(endsInTheCrate(shrank))
        #expect(movesSmoothly(shrank, until: (shrank.duration ?? 0) + 0.2))
        var grew = run(4)
        grew.order(spread(["k0", "k2", "n1", "k1", "n2", "k3"]).row, at: 1)
        #expect(grew.extras.map(\.item.key) == ["n2", "k3"])
        #expect(movesSmoothly(grew, until: (grew.duration ?? 0) + 0.2))
    }
}

// MARK: - The crate around it

/// The crate model with a queue of `count` and no web page behind it.
@MainActor
private func crate(queue count: Int) -> (CrateModel, PlayerState) {
    _ = NSApplication.shared
    let state = PlayerState()
    state.isReady = true
    state.shuffleMode = .off
    state.queue = (0..<count).map { item("q\($0)", current: $0 == 0) }
    state.queueCurrentIndex = 0
    let controller = PlayerController(state: state, bridge: WebBridge(webView: WKWebView(frame: .zero)),
                                      history: HistoryStore())
    let model = CrateModel(state: state, commands: controller, initialPull: .none,
                           onClose: {}, onPlay: { _, _ in })
    return (model, state)
}

@MainActor
@Suite struct CrateShuffleTests {
    /// The run once it knows what it lands on, however slow the machine.
    private func landed(_ model: CrateModel) async throws -> CounterShuffle {
        let end = Date.now.addingTimeInterval(60)
        while model.shuffleRun?.run.landing == nil, Date.now < end { try await Task.sleep(for: .milliseconds(10)) }
        let run = try #require(model.shuffleRun?.run)
        try #require(run.landing != nil)
        return run
    }

    @Test func aPressWhileShufflingIsIgnored() {
        let (model, state) = crate(queue: 10)
        model.shuffleCrate()
        let started = model.shuffleRun
        #expect(started != nil)
        // The SHUFFLE tab again: no second press reaches YouTube Music.
        model.pressDivider(.shuffle)
        #expect(state.shuffleMode == .off)
        // Shuffle switched again in the web player: the run isn't restarted.
        model.shuffleCrate()
        #expect(model.shuffleRun?.start == started?.start)
        #expect(model.shuffleRun?.run.dealt == started?.run.dealt)
    }

    @Test func aRefusedPressStopsTheWait() async throws {
        let (model, _) = crate(queue: 10)
        model.shuffleCrate()
        model.shuffleRefused()
        let run = try await landed(model)
        // Turned up as they were, without waiting out the 8 s.
        #expect(run.landing == run.dealt)
        #expect(!run.changed)
        #expect((run.mixEnd ?? .infinity) < CounterShuffle.Pace.timeout)
    }

    @Test func theNewOrderIsTakenWhenItComes() async throws {
        let (model, state) = crate(queue: 10)
        model.shuffleCrate()
        let dealt = try #require(model.shuffleRun?.run.dealt)
        var queue = state.queue
        queue[1...].reverse()
        state.queue = queue
        let run = try await landed(model)
        #expect(run.changed)
        #expect(run.landing?.map(\.item.key) != dealt.map(\.item.key))
        #expect((run.mixEnd ?? 0) - run.mixAt >= 2.5)
    }

    @Test func theOpenRecordStaysAndTheRestAreDealt() {
        let (model, _) = crate(queue: 10)
        model.shuffleCrate()
        let run = model.shuffleRun?.run
        #expect(run?.open?.item.key == "q0")
        #expect(run?.dealt.map(\.item.key) == (1..<10).map { "q\($0)" })
    }

    @Test func aSingleRecordIsNotShuffled() {
        let (model, _) = crate(queue: 1)
        model.shuffleCrate()
        #expect(model.shuffleRun == nil)
    }
}
