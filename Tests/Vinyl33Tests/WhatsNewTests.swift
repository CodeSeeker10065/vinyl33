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
        for version in ["1.1.6", "1.1.7", "1.1.9", "1.1.10", "1.1.11"] {
            #expect(notes.release(version)?.features.isEmpty == false, "\(version)")
        }
        #expect(notes.release("1.1.8")?.features.isEmpty == true)
    }

    @Test func everyFeatureIsToldInAFewWords() {
        let features = notes.releases.flatMap(\.features)
        #expect(Set(features.map(\.id)).count == features.count)
        for feature in features {
            #expect(!feature.title.isEmpty && feature.title.count <= 22, "\(feature.title)")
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
        #expect(total < 600_000)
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

    private func wait(_ seconds: Double = 4, until done: () -> Bool) async throws {
        let end = Date.now.addingTimeInterval(seconds)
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

// MARK: - Over the deck

/// The real window's view in a window that's never put on screen (no page,
/// no network).
@MainActor @Suite(.serialized) struct WhatsNewOverTheDeckTests {
    let state = PlayerState()

    private func host(_ model: WhatsNewModel) -> NSWindow {
        _ = NSApplication.shared
        let web = WKWebView(frame: .zero)
        let controller = PlayerController(state: state, bridge: WebBridge(webView: web), history: HistoryStore())
        let wall = AlbumWallModel(state: state, sources: AlbumWallSources(home: { nil }, library: { [] }, recents: { [] }))
        let view = NSHostingView(rootView: RootView(state: state, history: HistoryStore(), commands: controller, webView: web,
                                                    wall: wall, whatsNew: model, onChangeMode: { _ in }))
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

    /// Whether the deck is there: it counts its frames.
    private func deckRuns(_ window: NSWindow) async throws -> Bool {
        let before = CratePerf.shared.totalDeckFrames
        for _ in 0..<20 {
            window.contentView?.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
        return CratePerf.shared.totalDeckFrames > before
    }

    @Test func comesInOverTheDeckWithNoSongAndGoesBack() async throws {
        let model = model()
        let window = host(model)
        #expect(try await !deckRuns(window)) // the app opens on YouTube Music
        model.show(sample.features(after: "1.1.9", upTo: "1.1.11"))
        #expect(try await deckRuns(window))
        #expect(model.arrive == 1 && model.scrim == 1 && model.text == 1)
        model.close()
        try await Task.sleep(for: .seconds(2))
        #expect(!model.isShown)
        #expect(try await !deckRuns(window))
        window.close()
    }

    @Test func aSongStartingMeanwhileKeepsTheCrateAndThenTheDeck() async throws {
        let model = model()
        let window = host(model)
        model.show(sample.features(after: "1.1.9", upTo: "1.1.11"))
        #expect(try await deckRuns(window))
        (state.title, state.artist, state.isPlaying) = ("Slow Rotation", "Nova Lane", true)
        #expect(try await deckRuns(window))
        #expect(model.isShown && !model.isLeaving && state.isPlaying)
        model.close()
        try await Task.sleep(for: .seconds(2))
        #expect(!model.isShown)
        #expect(try await deckRuns(window))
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
