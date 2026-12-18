import AppKit
import Foundation
import Testing
@testable import Vinyl33

/// View ▸ Vinyl Looks: Mix of the ticked looks, or One look for every record.
@MainActor
struct VinylLookChoiceTests {
    private let typical: Set<VinylLook> = [.translucent, .marble, .splatter, .glitter, .halo]
    private let titles = (0..<60).map { "Song number \($0)" }
    private let colors = CoverColors(base: VinylTone(hue: 0.55, saturation: 0.6, brightness: 0.7),
                                     second: VinylTone(hue: 0.1, saturation: 0.6, brightness: 0.8),
                                     third: nil)

    private func looks(_ choice: VinylLookChoice) -> [VinylLook?] {
        titles.map { VinylPressing.make(colors: colors, title: $0, mix: choice.looks, picture: nil)?.look }
    }

    /// Settings over a store kept in memory. Writing these keys to real
    /// defaults, even a scratch suite, was seen to upset the What's New and
    /// tour tests that run alongside on a real deck (they wait for it to go
    /// quiet), so nothing here touches real defaults.
    private func freshSettings() -> (Settings, UserDefaults) {
        let defaults = MemoryDefaults(suiteName: nil)!
        return (Settings(defaults: defaults), defaults)
    }

    @Test func startsAsTheMixOfEveryLook() {
        let choice = VinylLookChoice(mode: "", ticked: "", one: "")
        #expect(choice.mode == .mix)
        #expect(choice.looks == Set(VinylLook.allCases))
        #expect(choice.one == VinylLookChoice.defaultOne)
    }

    @Test func pickingOneLookPressesEveryRecordInIt() {
        var choice = VinylLookChoice()
        choice.setMix(typical)
        choice.pick(.marble)
        #expect(choice.mode == .one)
        #expect(choice.looks == [.marble])
        #expect(looks(choice).allSatisfy { $0 == .marble })
        // Each song keeps its own colours and its own swirl.
        let a = VinylPressing.make(colors: colors, title: titles[0], mix: choice.looks, picture: nil)
        let b = VinylPressing.make(colors: colors, title: titles[1], mix: choice.looks, picture: nil)
        #expect(a?.base == colors.base)
        #expect(a?.seed != b?.seed)
    }

    @Test func aGreyscaleCoverIsPressedInTheOneLookToo() {
        var choice = VinylLookChoice()
        choice.pick(.splatter)
        let pressing = VinylPressing.make(colors: .greyscale, title: "Grey", mix: choice.looks, picture: nil)
        #expect(pressing?.look == .splatter)
    }

    @Test func classicBlackAsTheOneLookIsAllBlack() {
        var choice = VinylLookChoice()
        choice.pick(.black)
        #expect(choice.colored)
        #expect(looks(choice).allSatisfy { $0 == nil })
    }

    @Test func backToMixGivesEveryRecordItsOldLookAndTheTicks() {
        var choice = VinylLookChoice()
        choice.setMix(typical)
        let before = looks(choice)
        choice.pick(.glow)
        choice.mode = .mix
        #expect(choice.ticked == typical)
        #expect(looks(choice) == before)
        // And One look again remembers its look.
        choice.mode = .one
        #expect(choice.looks == [.glow])
    }

    @Test func pickingALookTurnsColourBackOn() {
        var choice = VinylLookChoice()
        choice.setMix([.black]) // Black in the mix: colour off, ticks kept
        #expect(!choice.colored)
        #expect(choice.ticked == Set(VinylLook.allCases))
        choice.mode = .one
        #expect(choice.shownOne == .black)
        choice.pick(.halo)
        #expect(choice.colored)
        #expect(choice.shownOne == .halo)
    }

    @Test func theLastTickedLookStays() {
        var choice = VinylLookChoice()
        choice.setMix([.marble])
        let refused = !choice.toggle(.marble)
        #expect(refused)
        #expect(choice.ticked == [.marble])
        let added = choice.toggle(.halo)
        #expect(added)
        #expect(choice.ticked == [.marble, .halo])
    }

    @Test func tickingALookFromOneLookBringsTheMixBack() {
        var choice = VinylLookChoice()
        choice.setMix(typical)
        choice.pick(.marble)
        let ticked = choice.toggle(.starburst)
        #expect(ticked)
        #expect(choice.mode == .mix)
        #expect(choice.ticked == typical.union([.starburst]))
    }

    @Test func theMixIsStoredApartFromTheOneLook() {
        let (settings, defaults) = freshSettings()
        var choice = settings.vinylLookChoice
        choice.setMix(typical)
        settings.vinylLookChoice = choice
        let storedMix = defaults.string(forKey: Settings.vinylLooksKey)
        choice.pick(.starburst)
        settings.vinylLookChoice = choice
        #expect(defaults.string(forKey: Settings.vinylLooksKey) == storedMix)
        #expect(defaults.string(forKey: Settings.vinylLookModeKey) == "one")
        #expect(defaults.string(forKey: Settings.vinylOneLookKey) == "starburst")
        #expect(settings.vinylLookChoice.looks == [.starburst])
        settings.vinylLookChoice.mode = .mix
        #expect(settings.vinylLookChoice.looks == typical)
        #expect(settings.vinylLookChoice.one == .starburst)
    }

    @Test func onlyWhatChangedIsStored() {
        let (settings, defaults) = freshSettings()
        settings.vinylLookChoice.pick(.marble)
        // The mix was never touched: still "every look", nothing stored.
        #expect(defaults.string(forKey: Settings.vinylLooksKey) == nil)
        #expect(defaults.object(forKey: Settings.coloredVinylKey) == nil)
    }

    @Test func theWheelTurnsTheShortWayRound() {
        let n = VinylLook.allCases.count
        #expect(OneLookWheelFace.wrapped(1) == 1)
        #expect(OneLookWheelFace.wrapped(n - 1) == -1)
        #expect(OneLookWheelFace.wrapped(-(n - 2)) == 2)
        #expect(OneLookWheelFace.mod(-1) == n - 1)
    }

    @Test func theMiddleIsStrongestAndTheEndsFaint() {
        #expect(OneLookWheelFace.strength(0) == 1)
        #expect(OneLookWheelFace.strength(1) == 0.5)
        #expect(abs(OneLookWheelFace.strength(-2) - 0.2) < 0.0001)
        #expect(OneLookWheelFace.strength(2.6) == 0)
    }
}

/// UserDefaults that never reach the real defaults (the reads and writes
/// Settings makes).
private final class MemoryDefaults: UserDefaults, @unchecked Sendable {
    private var values: [String: Any] = [:]

    override func object(forKey defaultName: String) -> Any? { values[defaultName] }
    override func string(forKey defaultName: String) -> String? { values[defaultName] as? String }
    override func bool(forKey defaultName: String) -> Bool { values[defaultName] as? Bool ?? false }
    override func set(_ value: Any?, forKey defaultName: String) { values[defaultName] = value }
    override func set(_ value: Bool, forKey defaultName: String) { values[defaultName] = value }
    override func removeObject(forKey defaultName: String) { values[defaultName] = nil }
}
