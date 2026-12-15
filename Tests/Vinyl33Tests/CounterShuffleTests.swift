import AppKit
import Testing
import WebKit
@testable import Vinyl33

// MARK: - Helpers

private func item(_ key: String, current: Bool = false) -> QueueItem {
    QueueItem(key: key, videoId: key, title: key, artist: "", duration: "", artwork: "",
              current: current, autoplay: false)
}

/// Records on view, front to back, the open one at `open`.
private func records(_ keys: [String], open: Int = 0) -> [CounterShuffle.Record] {
    keys.enumerated().map { CounterShuffle.Record(item: item($1), depth: $0 - open, played: $0 < open) }
}

private let eight = records(["a", "b", "c", "d", "e", "f", "g", "h"], open: 1)
/// The same records on view, the upcoming ones in another order.
private let eightShuffled = records(["a", "b", "f", "c", "h", "e", "d", "g"], open: 1)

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

/// Every record ends at rest in its crate slot.
private func endsInTheCrate(_ run: CounterShuffle) -> Bool {
    guard let duration = run.duration, let landing = run.landing else { return false }
    let drawn = run.records(at: duration)
    guard drawn.count == landing.count else { return false }
    return landing.allSatisfy { record in
        drawn.first { $0.id == record.item.key }.map { close($0.pose, record.slot.pose) } ?? false
    }
}

/// From frame to frame (1/120 s) no record jumps, and a record only comes
/// or goes faded out: no sleeve ever turns into another.
private func movesSmoothly(_ run: CounterShuffle, orderAt: Double? = nil, until end: Double) -> Bool {
    var previous: [String: TrickRecord] = [:]
    for frame in 0...Int(end * 120) {
        let time = Double(frame) / 120
        let drawn = run.records(at: time)
        let now = Dictionary(drawn.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        if now.count != drawn.count { return false } // one sleeve drawn twice
        for (key, record) in now {
            if let before = previous[key] {
                let p = record.pose, q = before.pose
                let jump = max(abs(p.x - q.x), abs(p.y - q.y), abs(p.z - q.z), abs(p.scale - q.scale))
                if jump > 0.08 || abs(p.tilt - q.tilt) > 4 || abs(p.spin - q.spin) > 4 { return false }
            } else if frame > 0, record.opacity > 0.15 {
                return false // popped in
            }
        }
        for (key, before) in previous where now[key] == nil && before.opacity > 0.15 {
            return false // popped out
        }
        previous = now
    }
    return true
}

// MARK: - The pass

@Suite struct CounterShuffleTests {
    @Test func onTimeOrderPlaysOncePastEveryPhase() {
        var run = CounterShuffle(dealt: eight)
        #expect(abs(run.dealEnd - 3.66) < 1e-9) // 7 × 0.38 + 1.0
        run.order(eightShuffled, at: 1.5)
        // Sorting waits for the row to be laid out.
        #expect(run.sortAt == run.dealEnd)
        #expect(run.changed)
        let duration = run.duration ?? 0
        // 3.66 deal + 2.0 sort + 0.35 hold + 7 × 0.32 + 0.9 file ≈ 9.15 s.
        #expect(abs(duration - 9.15) < 1e-9)
        #expect(phases(run, until: duration + 0.5) == [.deal, .sort, .hold, .file, .done])
        #expect(endsInTheCrate(run))
        #expect(movesSmoothly(run, until: duration + 0.2))
    }

    @Test func aLateOrderDriftsOneWayAndRepeatsNothing() {
        var run = CounterShuffle(dealt: eight)
        run.order(eightShuffled, at: 6.0)
        #expect(abs((run.sortAt ?? 0) - 6.1) < 1e-9)
        let duration = run.duration ?? 0
        #expect(phases(run, until: duration + 0.5) == [.deal, .wait, .sort, .hold, .file, .done])
        // While it waits the whole row creeps the same way, ever slower.
        var xs: [Double] = [], steps: [Double] = []
        for frame in Int(run.dealEnd * 60) + 1..<Int(6.1 * 60) {
            let x = run.records(at: Double(frame) / 60)[0].pose.x
            if let last = xs.last { steps.append(last - x) }
            xs.append(x)
        }
        #expect(steps.allSatisfy { $0 > 0 })
        #expect(zip(steps, steps.dropFirst()).allSatisfy { $0.1 <= $0.0 + 1e-12 })
        #expect((xs.first ?? 0) - (xs.last ?? 0) < CounterShuffle.Pace.drift)
        #expect(endsInTheCrate(run))
        #expect(movesSmoothly(run, until: duration + 0.2))
    }

    @Test func theOrderLandingChangesNothingAlreadyDrawn() {
        // The crate swaps in the run with its order mid-flight: the frame
        // then must be the frame it would have drawn anyway.
        for at in [1.5, 3.0, 5.0, 7.9] {
            let waiting = CounterShuffle(dealt: eight)
            var known = waiting
            known.order(eightShuffled, at: at)
            let a = waiting.records(at: at), b = known.records(at: at)
            #expect(a.count == b.count)
            #expect(zip(a, b).allSatisfy { $0.id == $1.id && close($0.pose, $1.pose) })
        }
    }

    @Test func noOrderFilesTheRecordsBackAsTheyWereAtEightSeconds() {
        #expect(CounterShuffle.Pace.timeout == 8)
        #expect(ShuffleOrderWait.limit == 8)
        var run = CounterShuffle(dealt: eight)
        run.giveUp(at: CounterShuffle.Pace.timeout)
        #expect(!run.changed)
        #expect(run.landing == eight)
        let duration = run.duration ?? 0
        // Nothing to sort: a beat, then filed back.
        #expect(phases(run, until: duration + 0.5) == [.deal, .wait, .hold, .file, .done])
        #expect(abs(duration - (8.1 + 0.35 + 7 * 0.32 + 0.9)) < 1e-9)
        #expect(endsInTheCrate(run))
        #expect(movesSmoothly(run, until: duration + 0.2))
    }

    @Test func aRefusedPressFilesBackOnceLaidOut() {
        var run = CounterShuffle(dealt: eight)
        run.giveUp(at: 0.3)
        #expect(run.sortAt == run.dealEnd)
        let duration = run.duration ?? 0
        #expect(phases(run, until: duration + 0.5) == [.deal, .hold, .file, .done])
        #expect(endsInTheCrate(run))
        // Every record back in the very slot it came from.
        let drawn = run.records(at: duration)
        #expect(eight.allSatisfy { r in drawn.contains { $0.id == r.item.key && close($0.pose, r.slot.pose) } })
    }

    @Test func aSecondOrderIsIgnored() {
        var run = CounterShuffle(dealt: eight)
        run.order(eightShuffled, at: 2)
        let first = run
        run.order(eight, at: 3)
        run.giveUp(at: 4)
        #expect(run.landing == first.landing && run.sortAt == first.sortAt)
    }

    @Test(arguments: 2...7)
    func shortQueuesLayOutAndFileBack(count: Int) {
        let keys = (0..<count).map { "s\($0)" }
        let dealt = records(keys)
        var run = CounterShuffle(dealt: dealt)
        // Fewer than eight: the full pace, nothing closed up.
        #expect(abs(run.dealEnd - (Double(count - 1) * 0.38 + 1.0)) < 1e-9)
        run.order(records(Array(keys.reversed())), at: 0.5)
        let duration = run.duration ?? 0
        #expect(abs(duration - (run.dealEnd + 2.0 + 0.35 + Double(count - 1) * 0.32 + 0.9)) < 1e-9)
        // Laid out: every record in its own place, left to right, a clear
        // step between neighbours.
        let row = run.records(at: run.dealEnd)
        #expect(row.count == count)
        let xs = keys.compactMap { key in row.first { $0.id == key }?.pose.x }
        #expect(xs.count == count)
        #expect(zip(xs, xs.dropFirst()).allSatisfy { $1 - $0 > 0.3 })
        #expect(endsInTheCrate(run))
        #expect(movesSmoothly(run, until: duration + 0.2))
    }

    @Test func recordsLeavingAndJoiningTheViewFadeInAndOut() {
        // A radio: most of the upcoming records are new to the view.
        let dealt = records(["a", "b", "c", "d", "e", "f"])
        var run = CounterShuffle(dealt: dealt)
        run.order(records(["a", "x", "d", "y", "z", "b", "w"]), at: 1)
        let duration = run.duration ?? 0
        #expect(endsInTheCrate(run))
        #expect(movesSmoothly(run, until: duration + 0.2))
        // The ones that left are gone before filing starts.
        let filing = run.records(at: run.fileAt ?? 0).map(\.id)
        #expect(!filing.contains("c") && !filing.contains("e") && !filing.contains("f"))
    }

    @Test func longQueuesTakeNoLongerThanEight() {
        let twelve = records((0..<12).map { "l\($0)" }, open: 5)
        var run = CounterShuffle(dealt: twelve)
        #expect(abs(run.dealEnd - CounterShuffle.Pace.dealMax) < 1e-9)
        run.order(records((0..<12).map { "l\(11 - $0)" }, open: 5), at: 1)
        let duration = run.duration ?? 0
        #expect(abs(duration - CounterShuffle.longest(orderAt: 1)) < 1e-9)
        #expect(movesSmoothly(run, until: duration + 0.2))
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
        try await Task.sleep(for: .milliseconds(300))
        let run = try #require(model.shuffleRun?.run)
        // Filed back as they were, without waiting out the 8 s.
        #expect(run.landing == run.dealt)
        #expect(!run.changed)
        #expect(run.sortAt == run.dealEnd)
    }

    @Test func theNewOrderIsTakenWhenItComes() async throws {
        let (model, state) = crate(queue: 10)
        model.shuffleCrate()
        let dealt = try #require(model.shuffleRun?.run.dealt)
        var queue = state.queue
        queue[1...].reverse()
        state.queue = queue
        try await Task.sleep(for: .milliseconds(900))
        let run = try #require(model.shuffleRun?.run)
        #expect(run.changed)
        #expect(run.landing?.map(\.item.key) != dealt.map(\.item.key))
        #expect(run.sortAt == run.dealEnd)
    }

    @Test func aSingleRecordIsNotShuffled() {
        let (model, _) = crate(queue: 1)
        model.shuffleCrate()
        #expect(model.shuffleRun == nil)
    }
}
