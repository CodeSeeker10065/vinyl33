import AppKit
import AVFAudio
import Testing
@testable import Vinyl33

@MainActor @Suite struct RecordChangeTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1000)

    @Test func crateLeavesRoomForPlaybackAndAtLeastOneCover() {
        for window: CGFloat in [900, 1120, 1255, 1920] {
            let split = CrateSplit(window: window, preferred: 0)
            let small = split.dragged(by: 3000)
            let big = split.dragged(by: -3000)
            #expect(small < big)
            #expect(small - CrateSplit.searchWidth(in: small) - 25 >= 52 + 8)
            #expect(window - big - CrateSplit.grip - 2 * split.padding >= 580)
            #expect(CrateSplit(window: window, preferred: big).width == big)
        }
        #expect(CrateSplit(window: 900, preferred: 700).width < 700)
        #expect(CrateSplit(window: 1600, preferred: 700).width == 700)
    }

    @Test func onlyDeliberateHorizontalSwipesChangeRecords() {
        #expect(DeckSwipe.direction(CGSize(width: -70, height: 6)) == .next)
        #expect(DeckSwipe.direction(CGSize(width: 80, height: -5)) == .previous)
        #expect(DeckSwipe.direction(CGSize(width: 45, height: 1)) == nil)
        #expect(DeckSwipe.direction(CGSize(width: 75, height: 120)) == nil)
        #expect(DeckSwipe.offset(CGSize(width: 15, height: 1)) > 0)
        #expect(DeckSwipe.offset(CGSize(width: -1500, height: 2)) >= -64)
    }

    @Test func trackpadCommitsOnceOnReleaseAndIgnoresMomentum() throws {
        let target = DeckScroll.ScrollTarget()
        var changes: [RecordDirection] = []
        target.onEnd = { if let direction = $0 { changes.append(direction) } }
        func send(_ phase: CGScrollPhase, _ x: Int32, inside: Bool = true, momentum: Bool = false) throws {
            let event = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                             wheel1: 0, wheel2: x, wheel3: 0))
            event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue))
            if momentum { event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 1) }
            _ = target.track(try #require(NSEvent(cgEvent: event)), inside: inside)
        }
        try send(.began, 40)
        try send(.changed, 60)
        #expect(changes.isEmpty)
        try send(.ended, 0, inside: false)
        #expect(changes.count == 1)
        try send(.began, 90, momentum: true)
        try send(.ended, 0)
        try send(.began, -90)
        try send(.cancelled, 0)
        try send(.began, -90, inside: false)
        try send(.changed, -90)
        try send(.ended, 0)
        #expect(changes.count == 1)
    }

    private func song(_ title: String) -> QueueItem {
        QueueItem(key: title, videoId: title, title: title, artist: "Artist",
                  duration: "3:00", artwork: "", current: false, autoplay: false)
    }

    @Test func adjacentRecordMustBeInTheQueue() {
        let songs = [song("A"), song("B"), song("C")]
        var queue = QueueSnapshot(current: 1, items: songs)
        #expect(queue.neighbor(.previous)?.title == "A")
        #expect(queue.neighbor(.next)?.title == "C")
        queue.current = 0
        #expect(queue.neighbor(.previous) == nil)
        queue.current = 2
        #expect(queue.neighbor(.next) == nil)
        queue.current = -1
        #expect(queue.neighbor(.next) == nil)
    }

    @Test func recordIsInsideTheSleeveForTheWholeExchange() {
        for t in stride(from: 0.0, through: 1.4, by: 0.01) {
            let pose = RecordChangePose(seconds: t)
            if pose.tucked > 0 { #expect(pose.lift == 1) }
            if pose.exchange > 0 && pose.exchange < 1 { #expect(pose.tucked == 1) }
        }
        #expect(RecordChangePose(seconds: 0.35).tucked > 0.49)
        #expect(RecordChangePose(seconds: 0.65).exchange > 0.49)
        #expect(RecordChangePose(seconds: 1.40).lift == 0)
    }

    @Test func previewHoldsUntilThePlayerCatchesUp() {
        let state = PlayerState()
        state.title = "A"
        let change = RecordChange(.next, state: state, offset: -25, now: start)
        change.offer(DeckRecord(song("B"), artwork: NSImage()), at: start + 0.2)
        #expect(change.record(at: start + 0.4, state: state).title == "A")
        #expect(!change.advance(at: start + 0.5, state: state))
        #expect(change.record(at: start + 0.9, state: state).title == "B")
        #expect(!change.advance(at: start + 1.5, state: state))
        state.title = "B"
        #expect(change.advance(at: start + 1.6, state: state))
        #expect(change.preview == nil)
    }

    @Test func slowArtworkAndNoTrackChangeBothHaveABoundedWait() {
        let state = PlayerState()
        state.title = "B"
        state.artworkURL = URL(string: "cover:b")
        state.artwork = NSImage()
        let change = RecordChange(.previous, state: state, offset: 0, now: start)
        state.title = "A"
        state.artworkURL = URL(string: "cover:a")
        #expect(!change.advance(at: start + 0.7, state: state))
        #expect(change.exchangeStart == nil)
        state.artwork = NSImage()
        #expect(!change.advance(at: start + 1, state: state))
        #expect(change.exchangeStart == start + 1)
        #expect(change.advance(at: start + 2, state: state))

        let refused = RecordChange(.previous, state: state, offset: 0, now: start)
        #expect(!refused.advance(at: start + 2, state: state))
        #expect(refused.returning)
        #expect(refused.advance(at: start + 3, state: state))
    }

    @Test func soundSwitchPersistsAndTheCuesDecodeWithoutPlaying() throws {
        let defaults = WhatsNewFiles.scratchDefaults()
        let settings = Settings(defaults: defaults)
        #expect(settings.recordSounds)
        settings.recordSounds = false
        #expect(!Settings(defaults: defaults).recordSounds)
        let forward = RecordSound.wave(.wind(.next))
        let backward = RecordSound.wave(.wind(.previous))
        #expect(forward != backward)
        for wave in [forward, backward, RecordSound.wave(.open)] {
            let audio = try AVAudioPlayer(data: wave)
            #expect(audio.duration >= 0.49 && audio.duration <= 1.01)
        }
    }
}
