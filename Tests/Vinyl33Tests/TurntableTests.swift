import AppKit
import Foundation
import Testing
@testable import Vinyl33

@MainActor @Suite struct TurntableChoiceTests {
    @Test func todaysDeckIsTheDefault() {
        let settings = Settings(defaults: WhatsNewFiles.scratchDefaults())
        #expect(settings.turntable == .original)
    }

    @Test func theChoiceSurvivesARelaunch() {
        let defaults = WhatsNewFiles.scratchDefaults()
        Settings(defaults: defaults).turntable = .walnutSeventies
        // A new Settings on the same defaults is what the next launch sees.
        #expect(Settings(defaults: defaults).turntable == .walnutSeventies)
        #expect(defaults.string(forKey: Settings.turntableKey) == "walnutSeventies")
    }

    @Test func anUnknownSavedDeckFallsBackToTodays() {
        let defaults = WhatsNewFiles.scratchDefaults()
        defaults.set("gramophone", forKey: Settings.turntableKey)
        #expect(Settings(defaults: defaults).turntable == .original)
    }

    @Test func nextGoesThroughEveryDeckAndBack() {
        var seen: [Turntable] = []
        var table = Turntable.original
        for _ in Turntable.allCases {
            seen.append(table)
            table = table.next
        }
        #expect(seen == Turntable.allCases)
        #expect(table == .original)
        #expect(Turntable.allCases == [.original, .silverDJ, .whiteSixties, .walnutSeventies, .suitcase])
    }

    @Test func everyDeckHasAName() {
        #expect(Set(Turntable.allCases.map(\.name)).count == Turntable.allCases.count)
        #expect(Turntable.original.name == "Today's deck")
    }
}

@MainActor @Suite struct TurntableMenuTests {
    private func turntableMenu() throws -> NSMenu {
        let main = MainMenu.build().main
        let view = try #require(main.items.first { $0.title == "View" }?.submenu)
        return try #require(view.items.first { $0.title == "Turntable" }?.submenu)
    }

    @Test func viewHasATurntableMenuWithEveryDeckAndNext() throws {
        let menu = try turntableMenu()
        let titles = menu.items.filter { !$0.isSeparatorItem }.map(\.title)
        #expect(titles == Turntable.allCases.map(\.name) + ["Next Turntable"])
        // No shortcuts: nothing to clash with.
        #expect(menu.items.allSatisfy { $0.keyEquivalent.isEmpty })
    }

    @Test func choosingAndNextChangeTheSavedDeck() throws {
        let menu = try turntableMenu()
        let target = TurntableMenu.Target()
        target.settings = Settings(defaults: WhatsNewFiles.scratchDefaults())

        let silver = try #require(menu.items.first { $0.title == Turntable.silverDJ.name })
        target.choose(silver)
        #expect(target.settings.turntable == .silverDJ)

        target.next(nil)
        #expect(target.settings.turntable == .whiteSixties)
    }

    @Test func theChosenDeckIsTicked() throws {
        let menu = try turntableMenu()
        let target = TurntableMenu.Target()
        target.settings = Settings(defaults: WhatsNewFiles.scratchDefaults())
        target.settings.turntable = .suitcase
        for item in menu.items where item.action == #selector(TurntableMenu.Target.choose(_:)) {
            _ = target.validateMenuItem(item)
            #expect(item.state == (item.title == Turntable.suitcase.name ? .on : .off))
        }
    }
}

/// The lid with a clock the test moves and a schedule it keeps, so no test
/// waits real seconds.
@MainActor @Suite struct DustCoverModelTests {
    @MainActor final class Rig {
        var now = Date(timeIntervalSinceReferenceDate: 1_000_000)
        var bookings: [(wait: TimeInterval, run: @MainActor () -> Void)] = []
        lazy var lid = DustCoverModel(clock: { [unowned self] in self.now },
                                      schedule: { [unowned self] wait, run in self.bookings.append((wait, run)) })

        func pass(_ seconds: TimeInterval) { now += seconds }
        /// Runs the latest booking, as the timer would when it fires.
        func fire() { bookings.last?.run() }
    }

    @Test func openWhilePlaying() {
        let rig = Rig()
        rig.lid.update(isPlaying: true, pausedSince: nil)
        rig.pass(600)
        rig.lid.evaluate()
        #expect(!rig.lid.isDown)
        #expect(rig.lid.phase(at: rig.now) == .open)
        #expect(rig.bookings.isEmpty)
    }

    @Test func stillOpenAt59SecondsStopped() {
        let rig = Rig()
        rig.lid.update(isPlaying: false, pausedSince: rig.now)
        #expect(rig.bookings.map(\.wait) == [60])
        rig.pass(59)
        rig.lid.evaluate()
        #expect(!rig.lid.isDown)
        #expect(rig.lid.phase(at: rig.now) == .open)
    }

    @Test func lowersSlowlyAfterAMinuteThenShuts() {
        let rig = Rig()
        rig.lid.update(isPlaying: false, pausedSince: rig.now)
        rig.pass(60)
        rig.fire()
        #expect(rig.lid.isDown)
        #expect(rig.lid.phase(at: rig.now) == .lowering)
        #expect(rig.lid.phase(at: rig.now + 2.4) == .lowering)
        #expect(rig.lid.phase(at: rig.now + 2.51) == .shut)
    }

    @Test func playLiftsItQuicker() {
        let rig = Rig()
        rig.lid.update(isPlaying: false, pausedSince: rig.now)
        rig.pass(90)
        rig.lid.evaluate()
        #expect(rig.lid.phase(at: rig.now + 3) == .shut)

        rig.pass(30)
        rig.lid.update(isPlaying: true, pausedSince: nil)
        #expect(!rig.lid.isDown)
        #expect(rig.lid.phase(at: rig.now) == .lifting)
        #expect(rig.lid.phase(at: rig.now + 1.1) == .lifting)
        #expect(rig.lid.phase(at: rig.now + 1.21) == .open)
    }

    @Test func aStopThatStartedEarlierCountsFromThen() {
        let rig = Rig()
        rig.lid.update(isPlaying: false, pausedSince: rig.now - 45)
        #expect(rig.bookings.map(\.wait) == [15])
        #expect(!rig.lid.isDown)
        rig.lid.update(isPlaying: false, pausedSince: rig.now - 75)
        #expect(rig.lid.isDown)
    }

    @Test func anOldBookingDoesNothingAfterPlayAndStopAgain() {
        let rig = Rig()
        rig.lid.update(isPlaying: false, pausedSince: rig.now)
        let old = rig.bookings[0].run
        rig.pass(30)
        rig.lid.update(isPlaying: true, pausedSince: nil)
        rig.pass(5)
        rig.lid.update(isPlaying: false, pausedSince: rig.now)
        // The first stop's minute is up, but the music stopped again only 25 s ago.
        rig.pass(25)
        old()
        #expect(!rig.lid.isDown)
        rig.pass(35)
        rig.fire()
        #expect(rig.lid.isDown)
    }

    @Test func untouchedLidIsOpen() {
        let lid = DustCoverModel(clock: { .now }, schedule: { _, _ in })
        #expect(!lid.isDown)
        #expect(lid.phase(at: .now) == .open)
    }
}
