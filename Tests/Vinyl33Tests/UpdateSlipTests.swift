import AppKit
import SwiftUI
import Testing
import WebKit
@testable import Vinyl33

@MainActor private func wait(_ seconds: Double = 5, _ window: NSWindow? = nil, at place: SourceLocation = #_sourceLocation,
                             until done: () -> Bool) async throws {
    let end = Date.now.addingTimeInterval(seconds)
    while !done(), Date.now < end {
        window?.contentView?.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(done(), sourceLocation: place)
}

/// A made-up newer release, its slip free to hang.
@MainActor private func updates(notes: String = PretendUpdate.notes, installs: Bool = true) -> UpdateChecker {
    let updates = UpdateChecker(pretend: PretendUpdate(version: "9.9", notes: notes, installs: installs))
    updates.slip.isFullWindow = { true }
    updates.slip.deckIsFree(true)
    return updates
}

// MARK: - The release's notes

@Suite struct UpdateReleaseNotesTests {
    @Test func comeWithTheAnswerTheCheckAlreadyGets() throws {
        let json: [String: Any] = ["tag_name": "v1.1.10", "html_url": "https://github.com/x", "body": try releaseBody("1.1.10")]
        #expect(UpdateChecker.release(from: json)?.notes.count == 5)
    }

    @Test func aMissingOrOddBodyIsNoNotes() {
        for body in [nil, 7, NSNull(), ["- **A**: b."], ""] as [Any?] {
            var json: [String: Any] = ["tag_name": "v1.2.0", "html_url": "https://github.com/x"]
            json["body"] = body
            let release = UpdateChecker.release(from: json)
            #expect(release?.version == "1.2.0" && release?.notes.isEmpty == true)
        }
    }

    @Test func theAlertNamesWhatsNew() {
        let page = URL(string: "https://github.com/x")!
        var release = UpdateChecker.Release(version: "1.2.0", page: page)
        let plain = UpdateChecker.alertText(release, current: "1.1.10", installs: true)
        #expect(plain == "You have 1.1.10. Vinyl 33⅓ can download the new version, install it and relaunch; the music stops while it does.")
        release.notes = [UpdateNote(title: "One", line: "First."), UpdateNote(title: "Two", line: "Second.")]
        #expect(UpdateChecker.alertText(release, current: "1.1.10", installs: true) == plain + "\n\nWhat's new:\n• One\n• Two")
        #expect(UpdateChecker.alertText(release, current: "1.1.10", installs: false)
                == "You have 1.1.10. The release page has the new version to download.\n\nWhat's new:\n• One\n• Two")
    }

    @Test @MainActor func theHeading() {
        #expect(UpdateSlipView.title(4) == "4 new things to try")
        #expect(UpdateSlipView.title(1) == "One new thing to try")
        #expect(UpdateSlipView.title(0) == "A new version is ready")
    }
}

// MARK: - The made-up release

@MainActor @Suite struct PretendUpdateTests {
    @Test func readsTheHook() throws {
        func asked(_ value: String?, notes: String? = nil) -> PretendUpdate? {
            var env = ["VINYL33_SNAPSHOT_UPDATE": value].compactMapValues { $0 }
            env["VINYL33_SNAPSHOT_UPDATE_NOTES"] = notes
            return PretendUpdate.asked(env)
        }
        #expect(asked(nil) == nil && asked("") == nil)
        let plain = try #require(asked("1.2.0"))
        #expect(plain.release.version == "1.2.0" && plain.installs && plain.step == nil && plain.release.notes.count == 4)
        #expect(asked("1.2.0,manual")?.installs == false)
        #expect(asked("1.2.0,installing")?.step == .checking)
        #expect(asked("1.2.0,0.4")?.step == .downloading(0.4))
        let file = Bundle.module.url(forResource: "release-1.1.6", withExtension: "md", subdirectory: "Fixtures")
        #expect(asked("1.2.0", notes: file?.path)?.release.notes.count == 3)
    }

    /// The live test's Install: the pill's progress, and nothing else.
    @Test func installingItOnlyPlaysTheProgress() async throws {
        let updates = updates()
        #expect(updates.installable != nil)
        updates.install()
        #expect(updates.installStep == .downloading(nil) && updates.pill != nil)
        var seen: [String] = []
        try await wait(12) {
            if let step = updates.installStep.map(UpdateChecker.label), seen.last != step { seen.append(step) }
            return updates.installStep == nil
        }
        #expect(seen.contains("Downloading 50%") && seen.last == "Installing…")
        #expect(updates.available?.version == "9.9") // on offer again
    }

    @Test func checkingAsksNobodyAndHidingIsntRemembered() async {
        let before = UserDefaults.standard.string(forKey: "dismissedUpdateVersion")
        let updates = updates()
        #expect(await updates.check() == .some(updates.available))
        updates.dismissPill()
        #expect(updates.pill == nil)
        #expect(UserDefaults.standard.string(forKey: "dismissedUpdateVersion") == before)
    }
}

// MARK: - Coming out and folding away

@MainActor @Suite struct UpdateSlipTests {
    @Test func neverByItself() async throws {
        let updates = updates()
        _ = await updates.check()
        try await Task.sleep(for: .milliseconds(200))
        #expect(!updates.slip.isShown && updates.pill != nil)
    }

    @Test func thePillOpensAndFoldsIt() async throws {
        let updates = updates(), slip = updates.slip
        updates.update()
        #expect(slip.isOpen)
        updates.update()
        #expect(!slip.isOpen && slip.isShown) // folding
        // Again while it folds: out it comes anew.
        updates.update()
        #expect(slip.isOpen && slip.fold == 0 && slip.times == 2)
        try await Task.sleep(for: .seconds(UpdateSlip.Pace.fold + 0.2))
        #expect(slip.isOpen)
        updates.update()
        let folding = Date.now
        try await wait { !slip.isShown }
        #expect(abs(Date.now.timeIntervalSince(folding) - UpdateSlip.Pace.fold) < 0.25)
    }

    @Test func escFoldsItAndOtherKeysDont() {
        let slip = updates().slip
        #expect(!slip.press(53)) // not out: not its business
        slip.open()
        #expect(!slip.press(49) && !slip.press(125) && slip.isOpen)
        #expect(slip.press(53) && !slip.isOpen)
        #expect(!slip.press(53))
    }

    @Test func aClickOutsideFoldsIt() {
        let slip = updates().slip
        slip.open()
        slip.frame = CGRect(x: 200, y: 46, width: 360, height: 400)
        slip.pillFrame = CGRect(x: 206, y: 10, width: 130, height: 28)
        slip.clicked(CGPoint(x: 300, y: 200))
        slip.clicked(CGPoint(x: 250, y: 20)) // the pill's own button sees to it
        #expect(slip.isOpen)
        slip.clicked(CGPoint(x: 900, y: 300))
        #expect(!slip.isOpen)
    }

    @Test func hidingThePillHidesIt() {
        let updates = updates()
        updates.update()
        updates.dismissPill()
        #expect(!updates.slip.isShown && updates.pill == nil)
        // From the menu it still comes, with its pill, and both go again.
        updates.checkFromMenu()
        #expect(updates.slip.isOpen && updates.pill != nil)
        updates.slip.closeAtOnce()
        #expect(updates.pill == nil)
    }

    @Test func onlyOverTheDeckInTheFullPlayer() {
        // (Elsewhere the menu's alert comes, as before.)
        let slip = updates().slip
        slip.deckIsFree(false) // YouTube Music, the wall or What's New
        #expect(!slip.canHang)
        slip.open()
        #expect(!slip.isShown)
        slip.deckIsFree(true)
        slip.isFullWindow = { false } // mini, pill, notch, minimised
        #expect(!slip.canHang)
        slip.open()
        #expect(!slip.isShown)
        slip.isFullWindow = { true }
        slip.open()
        #expect(slip.isOpen)
        slip.closeAtOnce() // what leaving the full player calls
        #expect(!slip.isShown)
    }

    @Test func notWhileItInstalls() {
        let updates = updates()
        updates.install()
        updates.update()
        #expect(!updates.slip.isShown)
    }

    @Test func whenItCantInstallItself() {
        let updates = updates(installs: false)
        #expect(updates.installable == nil)
        updates.update() // the slip, not straight to the page
        #expect(updates.slip.isOpen)
        updates.install()
        #expect(!updates.installing)
    }

    @Test func theIdleWallStaysAwayMeanwhile() async throws {
        let slip = updates().slip
        let rig = WallRig(playing: false, pausedFor: 600, inputIdle: 600)
        var aside = false
        rig.wall.isHeldBack = { aside }
        slip.holdsBack(rig.wall)
        slip.open()
        rig.wall.evaluate()
        try await Task.sleep(for: .milliseconds(400))
        #expect(!rig.wall.isShown)
        slip.closeAtOnce()
        aside = true // What's New, set aside, still counts
        rig.wall.evaluate()
        try await Task.sleep(for: .milliseconds(400))
        #expect(!rig.wall.isShown)
        aside = false
        rig.wall.evaluate()
        try await wait { rig.wall.isShown }
        rig.wall.dismiss()
    }

    @Test func theSwing() {
        let start = SlipSwing.pose(swing: 0, fold: 0), end = SlipSwing.pose(swing: 1, fold: 0)
        #expect(start.angle == -88 && start.opacity == 0)
        #expect(abs(end.angle) < 0.01 && end.opacity == 1)
        // A little past upright on the way, once.
        let path = (0...200).map { SlipSwing.pose(swing: Double($0) / 200, fold: 0).angle }
        #expect(path.max()! > 5 && path.max()! <= 7)
        let top = path.firstIndex(of: path.max()!)!
        #expect(path[...top] == ArraySlice(path[...top].sorted()) && path[top...] == ArraySlice(path[top...].sorted(by: >)))
        let gone = SlipSwing.pose(swing: 1, fold: 1)
        #expect(abs(gone.angle + 80) < 0.5 && gone.opacity < 0.01)
    }
}

// MARK: - On the deck

extension WhatsNewOverTheDeckTests {
    /// The real window's view in a window that's never put on screen (no
    /// page, no network). In here to take turns with the tests that count the
    /// deck's frames.
    @MainActor @Suite struct UpdateSlipOnTheDeckTests {
        let state = PlayerState()

        @MainActor private struct Rig {
            let window: NSWindow
            let updates: UpdateChecker
            let whatsNew: WhatsNewModel
            let wall: AlbumWallModel
            var slip: UpdateSlip { updates.slip }
        }

        /// On the deck (a song's playing), the pill up.
        private func rig(notes: String = PretendUpdate.notes, size: CGSize = CGSize(width: 1280, height: 720)) async throws -> Rig {
            _ = NSApplication.shared
            let updates = UpdateChecker(pretend: PretendUpdate(version: "9.9", notes: notes))
            let web = WKWebView(frame: .zero)
            let controller = PlayerController(state: state, bridge: WebBridge(webView: web), history: HistoryStore())
            let wall = AlbumWallModel(state: state, sources: AlbumWallSources(
                home: { nil }, library: { [] },
                recents: { [HistoryEntry(title: "Slow Rotation", artist: "Nova Lane", videoId: nil, artworkURL: "", playedAt: .now)] }))
            wall.isFullWindow = { true }
            wall.watchesPointer = false
            let whatsNew = WhatsNewModel(version: "9.8", notes: .empty,
                                         memory: WhatsNewMemory(defaults: WhatsNewFiles.scratchDefaults()), folder: nil)
            whatsNew.isFullWindow = { true }
            whatsNew.takeTurns(with: wall)
            updates.slip.isFullWindow = { true }
            updates.slip.holdsBack(wall)
            let view = NSHostingView(rootView: RootView(
                state: state, history: HistoryStore(), commands: controller, webView: web, wall: wall,
                whatsNew: whatsNew, updates: updates, onChangeMode: { _ in }))
            view.frame = CGRect(origin: .zero, size: size)
            let window = NSWindow(contentRect: view.frame, styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = view // never ordered front — stays invisible
            view.layoutSubtreeIfNeeded()
            #expect(!updates.slip.canHang) // the app opens on YouTube Music
            (state.title, state.artist, state.isPlaying) = ("Slow Rotation", "Nova Lane", true)
            try await wait(5, window) { updates.slip.canHang }
            return Rig(window: window, updates: updates, whatsNew: whatsNew, wall: wall)
        }

        @Test func swingsDownUnderThePillClearOfTheBottomBar() async throws {
            for (notes, size) in [(PretendUpdate.notes, CGSize(width: 1280, height: 720)),
                                  (UpdateSlipRenderTests.notes(12), CGSize(width: 1280, height: 720)),
                                  (UpdateSlipRenderTests.notes(12), UpdateSlipRenderTests.minimum),
                                  ("", UpdateSlipRenderTests.minimum)] {
                state.isPlaying = false
                let rig = try await rig(notes: notes, size: size)
                rig.updates.update()
                try await wait(5, rig.window) { rig.slip.swing == 1 && rig.slip.frame.height > 0 }
                let slip = rig.slip.frame, pill = rig.slip.pillFrame
                #expect(slip.width == UpdateSlipView.width)
                #expect(slip.minY > pill.maxY && slip.minY < pill.maxY + 14 && abs(slip.minX - pill.minX) < 10)
                #expect(slip.maxY <= size.height - 88 - 12 && slip.maxX < size.width)
                // As tall as what's on it, or as there's room for.
                #expect(notes.isEmpty ? slip.height < 260 : slip.height > 380)
                rig.slip.closeAtOnce()
                rig.window.close()
            }
        }

        @Test func somethingElseOnTheDeckSendsItAwayAndTheOtherWayRound() async throws {
            state.queueLoaded = true
            let rig = try await rig()
            rig.updates.update()
            try await wait(5, rig.window) { rig.slip.swing == 1 }
            // Up next.
            NotificationCenter.default.post(name: .vinyl33DemoOpenCrate, object: nil)
            try await wait(5, rig.window) { !rig.slip.isShown && rig.whatsNew.onDeck.upNext }
            // The pill over Up next: that closes.
            rig.updates.update()
            try await wait(5, rig.window) { !rig.whatsNew.onDeck.upNext && rig.whatsNew.onDeck.slip }
            #expect(rig.slip.isOpen)
            // The album wall, by hand.
            rig.wall.forceShow()
            try await wait(5, rig.window) { rig.wall.isShown && !rig.slip.isShown }
            #expect(!rig.slip.canHang)
            rig.wall.dismiss()
            try await wait(5, rig.window) { rig.slip.canHang }
            // What's New.
            rig.updates.update()
            #expect(rig.slip.isOpen)
            rig.whatsNew.show([WhatsNewFeature(version: "9.8", title: "A", text: "B.")])
            try await wait(5, rig.window) { !rig.slip.isShown }
            #expect(rig.whatsNew.isShown && !rig.slip.canHang)
            rig.whatsNew.closeAtOnce()
            rig.window.close()
        }

        @Test func whatsNewSetAsideWaitsForItToFold() async throws {
            let rig = try await rig()
            rig.whatsNew.show((0..<2).map {
                var feature = WhatsNewFeature(version: "9.8", title: "\($0)", text: "B.")
                feature.action = .albumWall
                return feature
            })
            rig.whatsNew.showMe()
            try await wait(5, rig.window) { rig.wall.isShown }
            rig.wall.dismiss()
            try await wait(5, rig.window) { rig.slip.canHang }
            rig.updates.update()
            try await wait(5, rig.window) { rig.slip.swing == 1 }
            for _ in 0..<15 { rig.window.contentView?.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(100)) }
            #expect(rig.slip.isOpen && rig.whatsNew.isAside && !rig.whatsNew.isShown)
            rig.updates.update()
            try await wait(5, rig.window) { rig.whatsNew.isShown }
            #expect(rig.whatsNew.index == 1)
            rig.whatsNew.closeAtOnce()
            rig.window.close()
        }
    }
}
