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
