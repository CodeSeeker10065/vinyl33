import AppKit
import SwiftUI
import Testing
import WebKit
@testable import Vinyl33

private func release(_ version: String, _ titles: String...) -> WhatsNewRelease {
    WhatsNewRelease(version: version, features: titles.map {
        WhatsNewFeature(version: version, title: $0, text: "Something new.")
    })
}

private let sample = WhatsNewNotes(releases: [
    release("1.1.9", "nine a", "nine b"), release("1.1.11", "eleven"), release("1.1.8"),
    release("1.1.10", "ten a", "ten b"), release("1.2", "two"),
])

// MARK: - What shows at launch

@Suite struct WhatsNewLaunchTests {
    private func shown(seen: String?, current: String, usedBefore: Bool = true) -> [String]? {
        guard case .show(let features) = sample.atLaunch(seen: seen, current: current, usedBefore: usedBefore) else { return nil }
        return features.map(\.title)
    }

    @Test func aFreshInstallShowsNothingAndCountsAsSeen() {
        #expect(sample.atLaunch(seen: nil, current: "1.1.11", usedBefore: false) == .markSeen)
    }

    @Test func someoneFromBeforeTheCrateSeesThisVersionOnly() {
        #expect(shown(seen: nil, current: "1.1.11") == ["eleven"])
        #expect(shown(seen: nil, current: "1.1.10") == ["ten a", "ten b"])
        // Nothing in this version: seen, quietly.
        #expect(sample.atLaunch(seen: nil, current: "1.1.8", usedBefore: true) == .markSeen)
    }

    @Test func theNextVersionShowsItsOwn() {
        #expect(shown(seen: "1.1.10", current: "1.1.11") == ["eleven"])
    }

    @Test func skippedVersionsComeTooNewestFirst() {
        #expect(shown(seen: "1.1.8", current: "1.1.11") == ["eleven", "ten a", "ten b", "nine a", "nine b"])
        #expect(shown(seen: "1.1.9", current: "1.1.10") == ["ten a", "ten b"])
        // Never what's newer than the app itself.
        #expect(shown(seen: "1.0", current: "1.1.9") == ["nine a", "nine b"])
    }

    @Test func versionsCompareAsNumbers() {
        // As text "1.1.9" is after "1.1.10" and "1.1.11".
        #expect(shown(seen: "1.1.9", current: "1.1.11") == ["eleven", "ten a", "ten b"])
        #expect(sample.atLaunch(seen: "1.1.10", current: "1.1.9", usedBefore: true) == .nothing)
        #expect(shown(seen: "1.1.11", current: "1.2.0") == ["two"])
    }

    @Test func theSameOrAnOlderVersionDoesNothing() {
        #expect(sample.atLaunch(seen: "1.1.11", current: "1.1.11", usedBefore: true) == .nothing)
        #expect(sample.atLaunch(seen: "1.2", current: "1.2.0", usedBefore: true) == .nothing)
        #expect(sample.atLaunch(seen: "1.2", current: "1.1.11", usedBefore: true) == .nothing)
    }

    @Test func anUpdateWithNothingNewCountsAsSeen() {
        #expect(sample.atLaunch(seen: "1.1.7", current: "1.1.8", usedBefore: true) == .markSeen)
        // A version nobody listed.
        #expect(sample.atLaunch(seen: "1.2", current: "1.3", usedBefore: true) == .markSeen)
    }

    @Test func theMenuReopensWhatTheUpdateShowed() {
        func titles(_ current: String, _ from: String?) -> [String] {
            sample.featuresToReopen(current: current, updatedFrom: from).map(\.title)
        }
        #expect(titles("1.1.11", "1.1.9") == ["eleven", "ten a", "ten b"])
        #expect(titles("1.1.11", nil) == ["eleven"])
        // This version has nothing: the newest before it that does.
        #expect(WhatsNewNotes(releases: [release("1.0", "one"), release("1.1")])
            .featuresToReopen(current: "1.1", updatedFrom: "1.0").map(\.title) == ["one"])
        #expect(titles("1.1.8", nil).isEmpty)
        #expect(WhatsNewNotes.empty.featuresToReopen(current: "1.1", updatedFrom: nil).isEmpty)
    }
}

// MARK: - Reading and looking up

@Suite struct WhatsNewNotesTests {
    @Test func readsFeaturesPicturesAndActions() throws {
        let notes = try WhatsNewNotes(json: Data("""
        {"releases": [
          {"version": "1.1.9", "features": [
            {"title": "Wall", "text": "Press `⇧⌘W`.", "picture": "wall.jpg", "action": "albumWall"},
            {"title": "Faster", "text": "Quicker."},
            {"title": "Later", "text": "Opens what this app hasn't got.", "action": "timeMachine"}]},
          {"version": "1.1.10", "features": []}]}
        """.utf8))
        #expect(notes.releases.map(\.version) == ["1.1.10", "1.1.9"])
        let features = try #require(notes.release("1.1.9")?.features)
        #expect(features.map(\.title) == ["Wall", "Faster", "Later"])
        #expect(features[0].picture == "wall.jpg" && features[0].action == .albumWall)
        #expect(features[1].picture == nil && features[1].action == nil)
        #expect(features[2].action == nil)
        #expect(features.allSatisfy { $0.version == "1.1.9" })
    }

    @Test func aBrokenOrMissingFileIsNoNotes() {
        #expect(throws: (any Error).self) { try WhatsNewNotes(json: Data("{}".utf8)) }
        #expect(WhatsNewNotes.bundled(in: nil) == .empty)
        #expect(WhatsNewNotes.bundled(in: URL(fileURLWithPath: "/nowhere")) == .empty)
    }

    @Test func looksUpByNumber() {
        #expect(sample.lists("1.2.0") && sample.lists("1.1.8"))
        #expect(!sample.lists("1.1.1") && !sample.lists("1.1.12"))
        #expect(sample.release("1.1.8")?.features.isEmpty == true)
    }

    @Test func sleevesKeepTheirColoursAndNeighboursDiffer() {
        // Numbered from the oldest, so a later release changes nothing.
        let more = WhatsNewNotes(releases: sample.releases + [release("1.3", "three a", "three b")])
        for feature in sample.releases.flatMap(\.features) {
            #expect(more.releases.flatMap(\.features).contains(feature))
        }
        let numbers = more.releases.reversed().flatMap(\.features).map(\.number)
        #expect(numbers == Array(0..<8))
        #expect(SleevePalette.all.count > 1 && PrintedCover.designs > 1)
    }
}

// MARK: - What the app ships

@Suite struct WhatsNewShippedTests {
    let notes = WhatsNewNotes.bundled(in: WhatsNewFiles.folder)

    /// A release can't go out without its entry (an empty one will do).
    @Test func thisVersionIsListed() throws {
        let plist = try #require(NSDictionary(contentsOf: WhatsNewFiles.root.appendingPathComponent("Resources/Info.plist")))
        let version = try #require(plist["CFBundleShortVersionString"] as? String)
        #expect(notes.lists(version), "add \(version) to Resources/WhatsNew/whats-new.json")
    }

    @Test func pastVersionsAreThere() {
        for version in ["1.1.6", "1.1.7", "1.1.9", "1.1.10", "1.1.11", "1.1.12"] {
            #expect(notes.release(version)?.features.isEmpty == false, "\(version)")
        }
        #expect(notes.release("1.1.8")?.features.isEmpty == true)
    }

    /// The next version's entry is in the file early: this one leaves it be.
    @Test func theNextVersionsEntryWaitsForIt() {
        let tour = "Welcome tour"
        #expect(notes.atLaunch(seen: "1.1.11", current: "1.1.11", usedBefore: true) == .nothing)
        #expect(!notes.features(after: "1.1.0", upTo: "1.1.11").contains { $0.title == tour })
        for from in [nil, "1.1.10", "1.1.11"] {
            let reopened = notes.featuresToReopen(current: "1.1.11", updatedFrom: from)
            #expect(!reopened.isEmpty && !reopened.contains { $0.title == tour })
        }
        guard case .show(let new) = notes.atLaunch(seen: "1.1.11", current: "1.1.12", usedBefore: true) else {
            Issue.record("1.1.12 shows nothing")
            return
        }
        #expect(new.contains { $0.title == tour && $0.action == .welcomeTour })
    }

    @Test func everyFeatureIsToldInAFewWords() {
        let features = notes.releases.flatMap(\.features)
        #expect(Set(features.map(\.id)).count == features.count)
        for feature in features {
            #expect(!feature.title.isEmpty && feature.title.count <= 28, "\(feature.title)")
            #expect(!feature.text.isEmpty && feature.text.count <= 130, "\(feature.title)")
            #expect(feature.text.filter { $0 == "`" }.count % 2 == 0, "\(feature.title)")
        }
    }

    @Test func everyActionIsOneTheAppKnows() throws {
        let data = try Data(contentsOf: WhatsNewFiles.folder.appendingPathComponent("whats-new.json"))
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let releases = try #require(json["releases"] as? [[String: Any]])
        for feature in releases.flatMap({ $0["features"] as? [[String: Any]] ?? [] }) {
            guard let action = feature["action"] as? String else { continue }
            #expect(WhatsNewAction(rawValue: action) != nil, "\(action)")
        }
    }

    @Test func everyPictureIsThereAndTheyStaySmall() throws {
        let wanted = Set(notes.releases.flatMap(\.features).compactMap(\.picture))
        let files = try FileManager.default.contentsOfDirectory(at: WhatsNewFiles.folder, includingPropertiesForKeys: [.fileSizeKey])
            .filter { $0.pathExtension != "json" && !$0.lastPathComponent.hasPrefix(".") }
        #expect(Set(files.map(\.lastPathComponent)) == wanted)
        for file in files { #expect(NSImage(contentsOf: file)?.isValid == true, "\(file.lastPathComponent)") }
        let total = try files.reduce(0) { try $0 + ($1.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) }
        #expect(total < 750_000)
    }
}

// MARK: - Remembering

@Suite struct WhatsNewMemoryTests {
    @Test func remembersTheVersionAndWhereItCameFrom() {
        let memory = WhatsNewMemory(defaults: WhatsNewFiles.scratchDefaults())
        #expect(memory.seen == nil)
        memory.markSeen("1.1.9")
        #expect(memory.seen == "1.1.9" && memory.updatedFrom == nil)
        memory.markSeen("1.1.11")
        #expect(memory.seen == "1.1.11" && memory.updatedFrom == "1.1.9")
        // Seen again, or an older copy opened: as it was.
        memory.markSeen("1.1.11")
        memory.markSeen("1.1.10")
        #expect(memory.seen == "1.1.11" && memory.updatedFrom == "1.1.9")
    }

    @Test func knowsAnAppUsedBefore() {
        let files = [URL(fileURLWithPath: "/shelf")]
        let fresh = WhatsNewFiles.scratchDefaults()
        #expect(!WhatsNewMemory.usedBefore(defaults: fresh, files: files, exists: { _ in false }))
        #expect(WhatsNewMemory.usedBefore(defaults: fresh, files: files, exists: { _ in true }))
        for key in ["vinylHistory", "seenRecords", "panelScale.mini"] {
            let used = WhatsNewFiles.scratchDefaults()
            used.set("x", forKey: key)
            #expect(WhatsNewMemory.usedBefore(defaults: used, files: files, exists: { _ in false }), "\(key)")
        }
    }
}

// MARK: - Coming and going

@MainActor @Suite(.serialized) struct WhatsNewModelTests {
    let memory = WhatsNewMemory(defaults: WhatsNewFiles.scratchDefaults())

    private func model(_ version: String = "1.1.11") -> WhatsNewModel {
        WhatsNewModel(version: version, notes: sample, memory: memory, folder: nil)
    }

    /// However slow the machine: the limit is only for what never comes.
    private func wait(until done: () -> Bool) async throws {
        let end = Date.now.addingTimeInterval(60)
        while !done(), Date.now < end { try await Task.sleep(for: .milliseconds(20)) }
        #expect(done())
    }

    @Test func opensByItselfOnceAndOnlyThenCountsAsSeen() async throws {
        memory.markSeen("1.1.9")
        let first = model()
        first.isFullWindow = { true }
        first.start(usedBefore: true)
        #expect(!first.isShown && memory.seen == "1.1.9")
        try await wait { first.isShown }
        #expect(first.features.map(\.title) == ["eleven", "ten a", "ten b"])
        #expect(memory.seen == "1.1.11")
        first.closeAtOnce()

        let second = model()
        second.isFullWindow = { true }
        second.start(usedBefore: true)
        #expect(second.pending == nil)
        #expect(second.canReopen)
    }

    @Test func waitsForTheFullPlayer() async throws {
        memory.markSeen("1.1.10")
        var full = false
        let model = model()
        model.isFullWindow = { full }
        model.start(usedBefore: true)
        try await Task.sleep(for: .seconds(WhatsNewModel.Pace.launch + 0.3))
        model.fullPlayerShown() // some other window came to the front
        #expect(!model.isShown && memory.seen == "1.1.10")
        full = true
        model.fullPlayerShown()
        try await wait { model.isShown }
        #expect(memory.seen == "1.1.11")
        model.closeAtOnce()
    }

    @Test func aFreshInstallStaysShut() {
        let model = model()
        model.start(usedBefore: false)
        #expect(model.pending == nil && !model.isShown && memory.seen == "1.1.11")
    }

    @Test func flipsRoundBothWays() {
        let model = model()
        model.show(sample.features(after: "1.1.9", upTo: "1.1.11"))
        defer { model.closeAtOnce() }
        #expect(model.press(125) && model.index == 1)
        model.tapped(1) // the open record: the next one
        #expect(model.index == 2)
        model.next()
        #expect(model.index == 0)
        #expect(model.press(126) && model.index == 2)
        model.tapped(0) // another in view
        #expect(model.index == 0)
        model.tapped(nil)
        #expect(model.index == 0)
        #expect(!model.press(49)) // space isn't its business
    }

    @Test func oneFeatureHasNowhereToFlip() {
        let model = model()
        model.show(sample.release("1.1.11")?.features ?? [])
        defer { model.closeAtOnce() }
        model.next()
        model.previous()
        #expect(model.index == 0)
    }

    @Test func showMeClosesThenOpensTheFeature() async throws {
        var feature = WhatsNewFeature(version: "1.1.11", title: "Wall", text: "A wall.")
        feature.action = .albumWall
        let model = model()
        model.show([feature])
        model.showMe()
        #expect(model.isLeaving && model.leavingFor == .albumWall && model.request == nil)
        try await wait { !model.isShown }
        #expect(model.request?.action == .albumWall)
        // Only closed: nothing to open.
        let asked = model.request
        model.show([feature])
        #expect(model.press(53) && model.isLeaving)
        try await wait { !model.isShown }
        #expect(model.request == asked)
    }

    @Test func theAlbumWallStaysAwayMeanwhile() async throws {
        let state = PlayerState()
        state.pausedSince = .distantPast
        let wall = AlbumWallModel(state: state, sources: AlbumWallSources(
            home: { nil }, library: { [] },
            recents: { [HistoryEntry(title: "Slow Rotation", artist: "Nova Lane", videoId: nil, artworkURL: "x", playedAt: .now)] }))
        wall.isFullWindow = { true }
        wall.inputIdle = { 999 }
        wall.watchesPointer = false
        var blocked = true
        wall.isBlocked = { blocked }
        wall.evaluate()
        try await Task.sleep(for: .milliseconds(400))
        #expect(!wall.isShown)
        blocked = false
        wall.evaluate()
        try await wait { wall.isShown }
        // And it's sent away when What's New is asked for.
        let model = model()
        model.isFullWindow = { true }
        model.clearStage = { wall.dismiss(); return !wall.isShown }
        model.reopen()
        try await wait { model.isShown }
        #expect(!wall.isShown)
        model.closeAtOnce()
    }

    @Test func theSlideStartsOffAndEndsInItsPlace() {
        let start = CrateSlide.place(arrive: 0, leave: 0, distance: 700)
        #expect(abs(start.x - 700) < 0.5)
        let there = CrateSlide.place(arrive: 1, leave: 0, distance: 700)
        #expect(abs(there.x) < 0.01 && abs(there.tip) < 0.01)
        let gone = CrateSlide.place(arrive: 1, leave: 1, distance: 700)
        #expect(abs(gone.x - 700) < 0.5)
        // A touch past its place on the way, never further.
        let path = (0...100).map { CrateSlide.place(arrive: Double($0) / 100, leave: 0, distance: 700).x }
        #expect(path.min()! < -4 && path.min()! >= -8.01)
    }

    /// The menu, near the update items.
    @Test func theMenuItemIsByTheUpdateItems() throws {
        let app = try #require(MainMenu.build().main.items.first?.submenu)
        let titles = app.items.map(\.title)
        let item = try #require(titles.firstIndex(of: "What's New"))
        #expect(titles[item - 1] == "Check Automatically")
        #expect(app.items[item].action == #selector(AppDelegate.showWhatsNew(_:)))
    }
}

// MARK: - Set aside by "Show me"

/// A crate over a deck that's all closures: the full window, with nothing
/// open on it until a test says so.
@MainActor private final class AsideRig {
    let memory = WhatsNewMemory(defaults: WhatsNewFiles.scratchDefaults())
    let model: WhatsNewModel
    var full = true
    var dialog = false
    /// What "Show me" opened last, as the deck would (tests close it).
    private(set) var opened: WhatsNewAction?

    static let five: [WhatsNewFeature] = (0..<5).map {
        var feature = WhatsNewFeature(version: "1.1.11", title: "\($0)", text: "Something new.")
        feature.action = $0 == 4 ? .shelf : $0 == 3 ? .upNext : .albumWall
        return feature
    }

    init() {
        model = WhatsNewModel(version: "1.1.11", notes: sample, memory: memory, folder: nil)
        model.isFullWindow = { [unowned self] in full }
        model.isInterrupted = { [unowned self] in dialog }
        model.deckIsUp(true)
    }

    /// However slow the machine: the limit is only for what never comes.
    func wait(until done: () -> Bool) async throws {
        let end = Date.now.addingTimeInterval(60)
        while !done(), Date.now < end { try await Task.sleep(for: .milliseconds(10)) }
        #expect(done())
    }

    /// Nothing comes back, though it's had the time to.
    func staysAway(_ seconds: Double = WhatsNewModel.Pace.settle + 0.5) async throws {
        try await Task.sleep(for: .seconds(seconds))
        #expect(!model.isShown && model.isAside)
    }

    /// Opens the crate and presses "Show me" on `index`; `onDeck` is then open.
    func showMe(on index: Int, opening onDeck: WhatsNewModel.OnDeck = .init(upNext: true),
                features: [WhatsNewFeature] = AsideRig.five) async throws {
        model.show(features)
        model.flip(to: index)
        let before = model.request
        model.showMe()
        model.deckHas(onDeck)
        try await wait { model.request != before }
    }

    func closeAll() { model.deckHas(.init()) }
}

@MainActor @Suite struct WhatsNewAsideTests {
    @Test func comesBackByItselfOnTheNextRecordAfterAMoment() async throws {
        let rig = AsideRig()
        try await rig.showMe(on: 3)
        #expect(rig.model.request?.action == .upNext && rig.model.isAside)
        try await rig.staysAway() // Up next is open
        rig.closeAll()
        try await rig.wait { rig.model.isShown }
        #expect(rig.model.index == 4 && rig.model.features == AsideRig.five)
        #expect(rig.model.cameBack && !rig.model.isAside && !rig.model.isLeaving)
        // The whole entrance again: nothing left over from leaving.
        #expect(rig.model.arrive == 0 && rig.model.leave == 0 && rig.model.ringStart == nil)
        rig.model.closeAtOnce()
    }

    @Test func goesRoundPastWhatsBeenLookedAt() async throws {
        // 0, 4, 3 looked at, "Show me" on 3: past 4 and 0, on to 1.
        let rig = AsideRig()
        rig.model.show(AsideRig.five)
        rig.model.previous()
        rig.model.previous()
        #expect(rig.model.index == 3 && rig.model.open?.action == .upNext)
        rig.model.showMe()
        try await rig.wait { rig.model.isShown && rig.model.cameBack }
        #expect(rig.model.index == 1)
        // What was looked at before it was set aside still counts: 2 next...
        rig.model.showMe()
        try await rig.wait { rig.model.isShown && rig.model.index == 2 }
        // ... and that was the last one: this time it's gone for good.
        rig.model.showMe()
        #expect(!rig.model.willComeBack)
        try await rig.wait { !rig.model.isShown }
        #expect(!rig.model.isAside && rig.model.request?.id == 3)
        try await Task.sleep(for: .seconds(WhatsNewModel.Pace.settle + 0.4))
        #expect(!rig.model.isShown)
    }

    @Test func oneRecordOnlyDoesNotComeBack() async throws {
        let rig = AsideRig()
        try await rig.showMe(on: 0, features: [AsideRig.five[0]])
        #expect(!rig.model.isShown && !rig.model.isAside && rig.model.request?.action == .albumWall)
    }

    @Test func anyOtherFeatureToo() async throws {
        let rig = AsideRig()
        try await rig.showMe(on: 4, opening: .init(shelf: true))
        #expect(rig.model.request?.action == .shelf)
        try await rig.staysAway()
        rig.closeAll()
        try await rig.wait { rig.model.isShown }
        #expect(rig.model.index == 1) // 0 and 4 looked at
        rig.model.closeAtOnce()
    }

    @Test func theRecordLandsFirst() async throws {
        let rig = AsideRig()
        try await rig.showMe(on: 3)
        // Play now: Up next closes as the record leaves for the turntable.
        rig.model.deckHas(.init(landing: true))
        try await rig.staysAway()
        rig.closeAll()
        try await rig.wait { rig.model.isShown }
        rig.model.closeAtOnce()
    }

    @Test func whenNothingOpensItComesStraightBack() async throws {
        let rig = AsideRig()
        try await rig.showMe(on: 0, opening: .init())
        try await rig.wait { rig.model.isShown }
        #expect(rig.model.index == 1)
        rig.model.closeAtOnce()
    }

    @Test func waitsOutTheMiniPillNotchOrAMinimisedWindow() async throws {
        let rig = AsideRig()
        try await rig.showMe(on: 3)
        rig.full = false
        rig.model.closeAtOnce() // what every small mode calls
        rig.closeAll()
        try await rig.staysAway()
        // Back, but Up next is open: still not.
        rig.model.deckHas(.init(upNext: true))
        rig.full = true
        rig.model.fullPlayerShown()
        try await rig.staysAway()
        rig.closeAll()
        try await rig.wait { rig.model.isShown }
        #expect(rig.model.index == 4)
        rig.model.closeAtOnce()
        // Nothing open: the full player coming back is enough.
        try await rig.showMe(on: 3)
        rig.full = false
        rig.closeAll()
        try await rig.staysAway()
        rig.full = true
        rig.model.fullPlayerShown()
        try await rig.wait { rig.model.isShown }
        rig.model.closeAtOnce()
    }

    @Test func shrinkingInTheLastMomentStillHoldsItBack() async throws {
        let rig = AsideRig()
        try await rig.showMe(on: 3)
        rig.closeAll() // on its way back
        rig.full = false // nobody says so
        try await rig.staysAway()
        rig.full = true
        rig.model.fullPlayerShown()
        try await rig.wait { rig.model.isShown }
        rig.model.closeAtOnce()
    }

    @Test func shrunkWhileLeavingForAFeatureIsSetAsideToo() async throws {
        let rig = AsideRig()
        rig.model.show(AsideRig.five)
        rig.model.showMe()
        rig.full = false
        rig.model.closeAtOnce()
        #expect(!rig.model.isShown && rig.model.aside?.index == 1 && rig.model.request == nil)
        rig.full = true
        rig.model.fullPlayerShown()
        try await rig.wait { rig.model.isShown }
        rig.model.closeAtOnce()
        #expect(!rig.model.isAside) // shown, then shrunk: over, as before
    }

    @Test func neverPullsThemFromYouTubeMusicOrTheShelf() async throws {
        let rig = AsideRig()
        try await rig.showMe(on: 3)
        rig.model.deckIsUp(false)
        rig.closeAll()
        try await rig.staysAway()
        rig.model.deckHas(.init(shelf: true))
        rig.model.deckIsUp(true)
        try await rig.staysAway()
        rig.model.deckHas(.init(looks: true))
        try await rig.staysAway()
        // Opened when it was already on its way back: it waits again.
        rig.closeAll()
        rig.model.deckHas(.init(shelf: true))
        try await rig.staysAway()
        rig.closeAll()
        try await rig.wait { rig.model.isShown }
        rig.model.closeAtOnce()
    }

    @Test func waitsForADialog() async throws {
        let rig = AsideRig()
        try await rig.showMe(on: 3)
        rig.dialog = true
        rig.closeAll()
        try await rig.staysAway()
        rig.dialog = false
        rig.model.fullPlayerShown() // the window's key again
        try await rig.wait { rig.model.isShown }
        rig.model.closeAtOnce()
    }

    @Test func escAndCloseStillEndIt() async throws {
        let rig = AsideRig()
        try await rig.showMe(on: 3)
        rig.closeAll()
        try await rig.wait { rig.model.isShown }
        #expect(rig.model.press(53))
        try await rig.wait { !rig.model.isShown }
        #expect(!rig.model.isAside)
        try await Task.sleep(for: .seconds(WhatsNewModel.Pace.settle + 0.4))
        #expect(!rig.model.isShown)
        // Afterwards the menu starts from the top again.
        rig.model.reopen()
        try await rig.wait { rig.model.isShown }
        #expect(rig.model.index == 0 && !rig.model.cameBack)
        rig.model.closeAtOnce()
    }

    @Test func theMenuBringsItBackAtOnceOnTheSameRecord() async throws {
        let rig = AsideRig()
        try await rig.showMe(on: 3)
        #expect(rig.model.canReopen)
        rig.model.reopen() // over Up next: the deck closes that
        try await rig.wait { rig.model.isShown }
        #expect(rig.model.index == 4 && rig.model.features == AsideRig.five && !rig.model.isAside)
        rig.model.closeAtOnce()
    }

    @Test func quittingMeanwhileLeavesItToTheMenu() async throws {
        let rig = AsideRig()
        rig.memory.markSeen("1.1.9")
        try await rig.showMe(on: 3)
        let next = WhatsNewModel(version: "1.1.11", notes: sample, memory: rig.memory, folder: nil)
        next.isFullWindow = { true }
        next.deckIsUp(true)
        next.start(usedBefore: true)
        #expect(next.pending == nil && !next.isAside)
        next.reopen()
        try await rig.wait { next.isShown }
        #expect(next.features.map(\.title) == ["eleven", "ten a", "ten b"] && next.index == 0)
        next.closeAtOnce()
    }
}

/// With the real album wall (no network), as the app joins the two.
@MainActor @Suite struct WhatsNewAndTheWallTests {
    private static func rigs(covers: Bool = true, playing: Bool = false) -> (AsideRig, WallRig) {
        let aside = AsideRig(), wall = WallRig(playing: playing, pausedFor: 600, inputIdle: 600)
        if !covers { (wall.state.title, wall.state.artist) = ("", "") }
        aside.model.takeTurns(with: wall.wall)
        return (aside, wall)
    }

    /// "Show me" on the album wall, which comes up.
    private func wallUp(_ aside: AsideRig, _ wall: WallRig) async throws {
        aside.model.show(AsideRig.five)
        aside.model.showMe()
        try await aside.wait { !aside.model.isShown }
        wall.wall.forceShow() // what RootView does with the request
        try await aside.wait { wall.wall.isShown }
        wall.wall.checkPointer()
        try await aside.staysAway()
    }

    /// Back on record 1, once the wall has faded out.
    private func comesBack(_ aside: AsideRig, _ wall: WallRig) async throws {
        #expect(!wall.wall.isShown && wall.wall.isUp && !aside.model.isShown)
        // The wall says when it has gone: the crate isn't back by then.
        var wallWentFirst = false
        let gone = wall.wall.onGone
        wall.wall.onGone = {
            wallWentFirst = !aside.model.isShown
            gone()
        }
        try await aside.wait { aside.model.isShown }
        #expect(wallWentFirst && aside.model.index == 1 && !wall.wall.isUp)
        aside.model.closeAtOnce()
    }

    @Test func aKeyEscOrAClickBetweenCovers() async throws {
        let (aside, wall) = Self.rigs()
        try await wallUp(aside, wall)
        #expect(AlbumWallModel.reaction(to: .keyDown, isRepeat: false, modifiers: []) == .dismissAndSwallow)
        wall.wall.dismiss() // what any key and the background's click call
        try await comesBack(aside, wall)
    }

    @Test func shiftCommandW() async throws {
        let (aside, wall) = Self.rigs()
        try await wallUp(aside, wall)
        // By the keys: the monitor closes it, then the menu item fires.
        wall.wall.dismiss()
        wall.wall.forceShow()
        try await comesBack(aside, wall)
        // By the menu with the mouse.
        let (other, menu) = Self.rigs()
        try await wallUp(other, menu)
        menu.wall.forceShow()
        try await comesBack(other, menu)
    }

    @Test func thePointerLeaving() async throws {
        let (aside, wall) = Self.rigs()
        try await wallUp(aside, wall)
        wall.pointerInside = false
        wall.run(seconds: 1.4)
        try await comesBack(aside, wall)
    }

    @Test func aCoverPickedAndItsSongStarting() async throws {
        let (aside, wall) = Self.rigs()
        try await wallUp(aside, wall)
        wall.wall.choose(WallItem(kind: .song, title: "Slow Rotation", subtitle: "Nova Lane",
                                  artworkURL: "", videoId: "dX3k_QDnzHE"))
        // Cueing: the wall's still up, and so it waits.
        try await aside.staysAway()
        #expect(wall.wall.isShown)
        (wall.state.isPlaying, wall.state.videoId) = (true, "dX3k_QDnzHE")
        try await aside.wait { !wall.wall.isShown }
        try await comesBack(aside, wall)
        #expect(wall.state.isPlaying)
    }

    @Test func aCoverPickedWhoseSongNeverStarts() async throws {
        let (aside, wall) = Self.rigs()
        try await wallUp(aside, wall)
        wall.wall.choose(WallItem(kind: .song, title: "Slow Rotation", subtitle: "Nova Lane",
                                  artworkURL: "", videoId: "dX3k_QDnzHE"))
        try await aside.wait { !wall.wall.isShown } // the wall gives up after 10 s
        try await comesBack(aside, wall)
    }

    @Test func noCoversToShow() async throws {
        let (aside, wall) = Self.rigs(covers: false)
        aside.model.show(AsideRig.five)
        aside.model.showMe()
        try await aside.wait { !aside.model.isShown }
        wall.wall.forceShow()
        try await aside.wait { aside.model.isShown }
        #expect(aside.model.index == 1 && !wall.wall.isShown && !wall.wall.isUp)
        aside.model.closeAtOnce()
    }

    @Test func itWaitsWhileTheWallIsStillLookingForCovers() async throws {
        let (aside, wall) = Self.rigs()
        aside.model.show(AsideRig.five)
        aside.model.showMe()
        try await aside.wait { !aside.model.isShown }
        wall.full = false // holds the wall up on its way, as a slow fetch does
        wall.wall.forceShow()
        wall.wall.forceShow() // asked for twice: the second one counts
        try await aside.staysAway(1.5)
        #expect(wall.wall.isUp && !wall.wall.isShown)
        wall.full = true
        try await aside.wait { wall.wall.isShown }
        wall.wall.dismiss()
        try await comesBack(aside, wall)
    }

    @Test func theIdleWallStaysAwayInTheGap() async throws {
        // A minute since the music stopped, nobody at the Mac: it would come.
        let (aside, wall) = Self.rigs()
        try await aside.showMe(on: 3)
        for _ in 0..<5 {
            wall.wall.evaluate()
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(!wall.wall.isShown && aside.model.isAside)
        aside.closeAll()
        wall.wall.evaluate()
        try await aside.wait { aside.model.isShown }
        wall.wall.evaluate()
        #expect(!wall.wall.isShown)
        // Closed for good: the wall may come by itself again.
        aside.model.closeAtOnce()
        wall.wall.evaluate()
        try await aside.wait { wall.wall.isShown }
        wall.wall.dismiss()
    }

    @Test func theMenuSendsTheWallAwayAndBringsItBack() async throws {
        let (aside, wall) = Self.rigs()
        try await wallUp(aside, wall)
        aside.model.reopen()
        try await aside.wait { aside.model.isShown }
        #expect(!wall.wall.isShown && aside.model.index == 1)
        aside.model.closeAtOnce()
    }
}

// MARK: - Over the deck

/// The real window's view in a window that's never put on screen (no page,
/// no network).
@MainActor @Suite(.serialized) struct WhatsNewOverTheDeckTests {
    let state = PlayerState()

    private func host(_ model: WhatsNewModel, wall: AlbumWallModel? = nil) -> NSWindow {
        _ = NSApplication.shared
        let web = WKWebView(frame: .zero)
        let controller = PlayerController(state: state, bridge: WebBridge(webView: web), history: HistoryStore())
        let wall = wall ?? AlbumWallModel(state: state, sources: AlbumWallSources(
            home: { nil }, library: { [] }, recents: { [] }))
        model.isFullWindow = { true }
        model.takeTurns(with: wall)
        let view = NSHostingView(rootView: RootView(state: state, history: HistoryStore(), commands: controller, webView: web,
                                                    wall: wall, whatsNew: model, tour: WelcomeTour(state: state), onChangeMode: { _ in }))
        view.frame = CGRect(x: 0, y: 0, width: 1280, height: 720)
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view // never ordered front — stays invisible
        view.layoutSubtreeIfNeeded()
        return window
    }

    private func model() -> WhatsNewModel {
        WhatsNewModel(version: "1.1.11", notes: sample,
                      memory: WhatsNewMemory(defaults: WhatsNewFiles.scratchDefaults()), folder: nil)
    }

    /// The view keeps up while waiting. However slow the machine: the limit
    /// is only for what never comes.
    private func wait(_ window: NSWindow, at place: SourceLocation = #_sourceLocation,
                      until done: () -> Bool) async throws {
        let end = Date.now.addingTimeInterval(60)
        while !done(), Date.now < end { try await pass(window) }
        #expect(done(), sourceLocation: place)
    }

    private func pass(_ window: NSWindow) async throws {
        window.contentView?.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(20))
    }

    /// The deck is there: it counts its frames.
    private func deckRuns(_ window: NSWindow, at place: SourceLocation = #_sourceLocation) async throws {
        let before = CratePerf.shared.totalDeckFrames
        try await wait(window, at: place) { CratePerf.shared.totalDeckFrames > before }
    }

    /// It's still there after the time it would have had to fade away.
    private func deckStays(_ window: NSWindow, at place: SourceLocation = #_sourceLocation) async throws {
        for _ in 0..<80 { try await pass(window) }
        try await deckRuns(window, at: place)
    }

    /// The deck isn't there, once it has faded away: not one frame in twenty
    /// passes (it draws in most of them, more on a busy machine).
    private func deckIsGone(_ window: NSWindow, at place: SourceLocation = #_sourceLocation) async throws {
        var frames = CratePerf.shared.totalDeckFrames, quiet = 0
        try await wait(window, at: place) {
            let now = CratePerf.shared.totalDeckFrames
            quiet = now == frames ? quiet + 1 : 0
            frames = now
            return quiet > 20
        }
    }

    @Test func comesInOverTheDeckWithNoSongAndGoesBack() async throws {
        let model = model()
        let window = host(model)
        try await deckIsGone(window) // the app opens on YouTube Music
        model.show(sample.features(after: "1.1.9", upTo: "1.1.11"))
        try await deckRuns(window)
        try await wait(window) { model.arrive == 1 && model.scrim == 1 && model.text == 1 }
        model.close()
        try await wait(window) { !model.isShown }
        try await deckIsGone(window)
        window.close()
    }

    @Test func aSongStartingMeanwhileKeepsTheCrateAndThenTheDeck() async throws {
        let model = model()
        let window = host(model)
        model.show(sample.features(after: "1.1.9", upTo: "1.1.11"))
        try await deckRuns(window)
        (state.title, state.artist, state.isPlaying) = ("Slow Rotation", "Nova Lane", true)
        try await deckRuns(window)
        #expect(model.isShown && !model.isLeaving && state.isPlaying)
        model.close()
        try await wait(window) { !model.isShown }
        try await deckStays(window)
        window.close()
    }
}

/// "Show me" and back, in the same window.
extension WhatsNewOverTheDeckTests {
    private func wallWithACover() -> AlbumWallModel {
        let wall = AlbumWallModel(state: state, sources: AlbumWallSources(
            home: { nil }, library: { [] },
            recents: { [HistoryEntry(title: "Slow Rotation", artist: "Nova Lane", videoId: nil, artworkURL: "", playedAt: .now)] }))
        wall.isFullWindow = { true }
        wall.watchesPointer = false
        return wall
    }

    @Test func theWallAndBackThenCloseGoesToYouTubeMusic() async throws {
        let model = model(), wall = wallWithACover()
        let window = host(model, wall: wall)
        model.show(AsideRig.five)
        try await deckRuns(window)
        model.showMe()
        try await wait(window) { wall.isShown }
        try await deckRuns(window) // it stays on the deck meanwhile
        wall.dismiss()
        try await wait(window) { model.isShown }
        #expect(model.index == 1)
        try await wait(window) { model.arrive == 1 && model.scrim == 1 }
        model.close()
        try await wait(window) { !model.isShown }
        try await deckIsGone(window) // YouTube Music, where it first came in
        window.close()
    }

    @Test func aSongStartedMeanwhileKeepsTheDeck() async throws {
        (state.title, state.artist, state.isPlaying) = ("Golden Hour", "JVKE", true)
        let model = model(), wall = wallWithACover()
        let window = host(model, wall: wall)
        model.show(AsideRig.five)
        try await deckRuns(window)
        model.showMe()
        try await wait(window) { wall.isShown }
        (state.title, state.artist) = ("Slow Rotation", "Nova Lane") // playing on from one to the other
        wall.dismiss()
        try await wait(window) { model.isShown }
        #expect(state.isPlaying)
        model.close()
        try await wait(window) { !model.isShown }
        try await deckStays(window)
        window.close()
    }

    @Test func anEmptyUpNextSaysSoThenItComesBack() async throws {
        state.queueLoaded = true
        let model = model()
        let window = host(model)
        model.show(AsideRig.five)
        model.flip(to: 3)
        try await deckRuns(window)
        model.showMe()
        try await wait(window) { model.onDeck.upNext }
        try await wait(window) { !model.onDeck.upNext }
        try await wait(window) { model.isShown }
        #expect(model.index == 4)
        model.closeAtOnce()
        window.close()
    }

    @Test func upNextWithRecordsStaysOpenUntilClosed() async throws {
        state.queueLoaded = true
        let queue = [QueueItem(key: "a", videoId: "dX3k_QDnzHE", title: "Slow Rotation", artist: "Nova Lane",
                                 duration: "3:20", artwork: "", current: true, autoplay: false)]
        state.queue = queue
        let model = model()
        let window = host(model)
        model.show(AsideRig.five)
        model.flip(to: 3)
        try await deckRuns(window)
        model.showMe()
        try await wait(window) { model.onDeck.upNext }
        for _ in 0..<45 {
            // (The blank page has no queue: its reads would empty this one.)
            state.queue = queue
            window.contentView?.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(model.onDeck.upNext && !model.isShown && model.isAside)
        // The menu: over Up next, which closes.
        model.reopen()
        try await wait(window) { model.isShown && !model.onDeck.upNext }
        #expect(model.index == 4)
        model.closeAtOnce()
        window.close()
    }
}

// MARK: - Where it stands

@Suite struct WhatsNewLayoutTests {
    static let sizes = [CGSize(width: 900, height: 580), CGSize(width: 1120, height: 700), CGSize(width: 1280, height: 720),
                        CGSize(width: 900, height: 1200), CGSize(width: 1920, height: 600), CGSize(width: 1920, height: 1080),
                        CGSize(width: 2560, height: 1440), CGSize(width: 3440, height: 1440)]

    @Test(arguments: sizes, [1, 2, 3, 7, 14])
    func standsClearOfEverythingInTheMiddle(size: CGSize, records: Int) {
        let layout = WhatsNewLayout(size: size, records: records)
        let crate = layout.crateFrame, text = layout.textFrame
        let stage = size.height - WhatsNewLayout.bottomBar
        // Inside the window, above the bottom bar (and its line of hints).
        #expect(text.minX >= 33.9 && crate.maxX <= size.width - 33.9)
        #expect(crate.minY >= 20 && crate.maxY <= stage - 20)
        #expect(text.maxX < crate.minX)
        // The pair in the middle.
        #expect(abs((text.minX + crate.maxX) / 2 - size.width / 2) < 0.5)
        #expect(abs(crate.midY - stage / 2) < 0.5 && abs(text.midY - stage / 2) < 0.5)
        // Clear of the mode switcher and the close pill.
        let switcher = CGRect(x: (size.width - WhatsNewLayout.switcher.width) / 2, y: 0,
                              width: WhatsNewLayout.switcher.width, height: WhatsNewLayout.switcher.height - 0.5)
        let close = WhatsNewLayout.closePill.offsetBy(dx: size.width, dy: 0)
        let left = layout.dividerOutline.map(\.x).min()!, right = layout.dividerOutline.map(\.x).max()!
        let divider = CGRect(x: left, y: crate.minY, width: right - left, height: 80)
        #expect(!divider.intersects(switcher))
        #expect(!divider.intersects(close))
    }
}
