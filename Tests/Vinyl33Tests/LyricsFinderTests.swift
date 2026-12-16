import AppKit
import Testing
import WebKit
@testable import Vinyl33

/// The order lyrics come in and which are shown. Every answer, and the end
/// of the grace, comes when the test says so: no network, no real waiting.
@MainActor @Suite struct LyricsFinderTests {
    /// A question asked, answered when the test likes.
    @MainActor final class Gate<Answer: Sendable> {
        private var waiting: [CheckedContinuation<Answer, Never>] = []
        private(set) var asked = 0
        func ask() async -> Answer {
            asked += 1
            return await withCheckedContinuation { waiting.append($0) }
        }
        /// Answers the latest question.
        func answer(_ answer: Answer) async {
            for _ in 0..<1000 where waiting.isEmpty { await Task.yield() }
            waiting.popLast()?.resume(returning: answer)
            for _ in 0..<20 { await Task.yield() }
        }
    }

    @MainActor final class Rig {
        let state = PlayerState()
        let page = Gate<WebBridge.LyricsResult>(), timed = Gate<LyricsProvider.Answer>(), grace = Gate<Bool>()
        private(set) var songs: [LyricsSong] = []
        private(set) var finder: LyricsFinder!

        init(on: Bool = true, length: Double = 214) {
            state.isReady = true
            state.syncedLyricsPreferred = on
            finder = LyricsFinder(state: state, sources: .init(
                page: { [page] in await page.ask() },
                timed: { [weak self, timed] song in self?.songs.append(song); return await timed.ask() },
                grace: { [grace] in _ = await grace.ask() }))
            play("Slow Rotation", length: length)
        }

        func play(_ title: String, length: Double) {
            (state.title, state.artist, state.duration) = (title, "Nova Lane", length)
            finder.polled()
        }

        func wait() async { for _ in 0..<20 { await Task.yield() } }
        var shown: String { state.lyricsStatus == .loaded ? state.lyricsText : "\(state.lyricsStatus)" }
        var isTimed: Bool { !state.currentSyncedLines.isEmpty }
    }

    static let page = WebBridge.LyricsResult(status: "ok", lyrics: "page words", source: "Source: Example Lyrics")
    static let none = WebBridge.LyricsResult(status: "none")
    static func hit(_ text: String = "timed words", plain: String? = nil) -> LyricsProvider.Answer {
        .found(.init(lines: [.init(time: 12, text: text)], plain: plain))
    }
    static let plainOnly = LyricsProvider.Answer.found(.init(lines: [], plain: "lrclib plain"))

    // MARK: The best ones win

    @Test func bothAreAskedAtOnce() async {
        let rig = Rig()
        rig.finder.setWanted(true)
        await rig.wait()
        #expect(rig.page.asked == 1 && rig.timed.asked == 1)
        #expect(rig.songs == [.init(title: "Slow Rotation", artist: "Nova Lane", length: 214)])
        #expect(rig.shown == "loading")
    }

    @Test func timedLinesFirstAreShownAtOnceAndStay() async {
        let rig = Rig()
        rig.finder.setWanted(true)
        await rig.timed.answer(Self.hit())
        #expect(rig.isTimed && rig.shown == "timed words" && rig.state.lyricsSource == "LRCLIB · synced")
        await rig.page.answer(Self.page)
        await rig.grace.answer(true)
        #expect(rig.shown == "timed words")
    }

    @Test func pageWordsGiveTimedOnesAShortGrace() async {
        let rig = Rig()
        rig.finder.setWanted(true)
        await rig.page.answer(Self.page)
        #expect(rig.shown == "loading" && rig.grace.asked == 1)
        await rig.timed.answer(Self.hit())
        #expect(rig.shown == "timed words") // the plain ones never showed
    }

    @Test func aDeadLRCLIBNeverHoldsPlainWordsBackPastTheGrace() async {
        let rig = Rig()
        rig.finder.setWanted(true)
        await rig.page.answer(Self.page)
        await rig.grace.answer(true)
        #expect(rig.shown == "page words" && !rig.isTimed && rig.state.lyricsSource == "Source: Example Lyrics")
        await rig.timed.answer(.failed)
        #expect(rig.shown == "page words")
    }

    @Test func lateTimedLinesSwapInOnce() async {
        let rig = Rig()
        rig.finder.setWanted(true)
        await rig.page.answer(Self.page)
        await rig.grace.answer(true)
        await rig.timed.answer(Self.hit())
        #expect(rig.isTimed && rig.shown == "timed words")
        for _ in 0..<3 { rig.finder.polled() }
        await rig.wait()
        #expect(rig.shown == "timed words" && rig.page.asked == 1 && rig.timed.asked == 1)
    }

    @Test func noTimedLinesShowsThePageWithNoGrace() async {
        let rig = Rig()
        rig.finder.setWanted(true)
        await rig.timed.answer(Self.plainOnly)
        #expect(rig.shown == "loading") // the page's words are better
        await rig.page.answer(Self.page)
        #expect(rig.shown == "page words")
    }

    @Test func lrclibsPlainWordsComeLast() async {
        let rig = Rig()
        rig.finder.setWanted(true)
        await rig.page.answer(Self.none)
        await rig.grace.answer(true)
        #expect(rig.shown == "loading") // it may still have some
        await rig.timed.answer(Self.plainOnly)
        #expect(rig.shown == "lrclib plain" && rig.state.lyricsSource == "LRCLIB" && !rig.isTimed)
    }

    @Test func noneAnywhere() async {
        let rig = Rig()
        rig.finder.setWanted(true)
        await rig.page.answer(Self.none)
        await rig.timed.answer(.nothing)
        #expect(rig.shown == "unavailable")
    }

    // MARK: The song's length

    @Test func withNoLengthItWaitsToAsk() async {
        let rig = Rig(length: 0)
        rig.finder.setWanted(true)
        await rig.page.answer(Self.page)
        await rig.grace.answer(true)
        #expect(rig.shown == "page words" && rig.timed.asked == 0) // the page's don't wait
        rig.play("Slow Rotation", length: 214)
        await rig.timed.answer(Self.hit())
        #expect(rig.songs.map(\.length) == [214] && rig.shown == "timed words")
    }

    @Test func noLengthAndNoWordsSaysSo() async {
        let rig = Rig(length: 0)
        rig.finder.setWanted(true)
        await rig.page.answer(Self.none)
        #expect(rig.shown == "loading")
        await rig.grace.answer(true)
        #expect(rig.shown == "unavailable")
        rig.play("Slow Rotation", length: 214)
        await rig.wait()
        #expect(rig.shown == "unavailable" && rig.timed.asked == 1) // no spinner again
        await rig.timed.answer(Self.hit())
        #expect(rig.shown == "timed words")
    }

    @Test func theLastSongsLengthIsntTakenForThisOnes() async {
        let rig = Rig()
        rig.finder.setWanted(true)
        await rig.timed.answer(Self.hit())
        rig.play("Paper Boats", length: 214) // the title is in, the length not yet
        await rig.wait()
        #expect(rig.timed.asked == 1)
        rig.play("Paper Boats", length: 187)
        await rig.wait()
        #expect(rig.songs.map(\.length) == [214, 187])
    }

    @Test func twoSongsAsLongAsEachOtherAreStillAskedAbout() {
        var length = SongLength()
        length.poll(song: "a", length: 200)
        #expect(length.known == 200)
        length.poll(song: "b", length: 200)
        length.poll(song: "b", length: 200)
        #expect(length.known == nil)
        length.poll(song: "b", length: 200)
        #expect(length.known == 200)
    }

    @Test func anAdsLengthIsPutRight() async {
        let rig = Rig(length: 30)
        rig.finder.setWanted(true)
        await rig.timed.answer(Self.hit("the ad's"))
        #expect(rig.shown == "the ad's")
        rig.play("Slow Rotation", length: 214)
        #expect(!rig.isTimed)
        await rig.timed.answer(Self.hit())
        #expect(rig.shown == "timed words" && rig.songs.map(\.length) == [30, 214])
        rig.play("Slow Rotation", length: 215) // rounding: the same song
        await rig.wait()
        #expect(rig.songs.count == 2)
    }

    // MARK: One lookup per song, only while wanted

    @Test func nothingIsAskedUntilLyricsShow() async {
        let rig = Rig()
        rig.finder.polled()
        await rig.wait()
        #expect(rig.page.asked == 0 && rig.timed.asked == 0)
    }

    @Test func aSongHeardBeforeIsntLookedUpAgain() async {
        let rig = Rig()
        rig.finder.setWanted(true)
        await rig.timed.answer(Self.hit())
        await rig.page.answer(Self.page)
        rig.play("Paper Boats", length: 187)
        #expect(rig.shown == "loading" && !rig.isTimed)
        await rig.timed.answer(.nothing)
        await rig.page.answer(Self.page)
        #expect(rig.shown == "page words")
        rig.play("Slow Rotation", length: 214)
        #expect(rig.shown == "timed words") // at once
        rig.play("Paper Boats", length: 187)
        await rig.wait()
        #expect(rig.shown == "page words" && rig.page.asked == 2 && rig.timed.asked == 2)
    }

    @Test func aSongLRCLIBCouldntBeAskedAboutGetsAnotherChance() async {
        let rig = Rig()
        rig.finder.setWanted(true)
        await rig.page.answer(Self.page)
        await rig.timed.answer(.failed)
        rig.finder.polled()
        await rig.wait()
        #expect(rig.timed.asked == 1) // not over and over
        rig.play("Paper Boats", length: 187)
        rig.play("Slow Rotation", length: 214)
        await rig.wait()
        #expect(rig.shown == "loading" || rig.shown == "page words")
        await rig.timed.answer(Self.hit())
        #expect(rig.shown == "timed words")
    }

    @Test func anAnswerForTheLastSongIsDropped() async {
        let rig = Rig()
        rig.finder.setWanted(true)
        await rig.wait()
        rig.play("Paper Boats", length: 187)
        await rig.wait()
        await rig.timed.answer(.nothing) // Paper Boats'
        await rig.timed.answer(Self.hit("the last song's"))
        #expect(!rig.isTimed && rig.shown == "loading")
    }

    @Test func hiddenAndShownAgainPicksUpWhereItWas() async {
        let rig = Rig()
        rig.finder.setWanted(true)
        await rig.wait()
        rig.finder.setWanted(false)
        #expect(rig.shown == "idle")
        await rig.timed.answer(Self.hit())
        #expect(rig.shown == "idle")
        rig.finder.setWanted(true)
        await rig.wait()
        #expect(rig.shown == "timed words" && rig.timed.asked == 1 && rig.page.asked == 1)
    }

    // MARK: The off switch

    @Test func offNeverAsksLRCLIB() async {
        let rig = Rig(on: false)
        rig.finder.setWanted(true)
        await rig.page.answer(Self.page)
        #expect(rig.shown == "page words") // and no grace
        rig.play("Paper Boats", length: 187)
        await rig.page.answer(Self.none)
        #expect(rig.shown == "unavailable" && rig.timed.asked == 0)
    }

    @Test func switchedOffAndOnAgain() async {
        let rig = Rig()
        rig.finder.setWanted(true)
        await rig.timed.answer(Self.hit())
        await rig.page.answer(Self.page)
        rig.state.syncedLyricsPreferred = false
        rig.finder.switchChanged()
        #expect(!rig.isTimed && rig.shown == "page words")
        rig.state.syncedLyricsPreferred = true
        rig.finder.switchChanged()
        await rig.wait()
        #expect(rig.shown == "timed words" && rig.timed.asked == 1 && rig.page.asked == 1)
    }

    @Test func switchedOffMidwayItsAnswerIsDropped() async {
        let rig = Rig()
        rig.finder.setWanted(true)
        await rig.wait()
        rig.state.syncedLyricsPreferred = false
        rig.finder.switchChanged()
        await rig.timed.answer(Self.hit())
        await rig.page.answer(Self.page)
        #expect(rig.shown == "page words")
    }

    // MARK: The notch keeps still between songs

    @Test func theStripStaysFromOneTimedSongToTheNext() async {
        let rig = Rig()
        rig.finder.setWanted(true)
        #expect(!rig.state.showsLyricStrip)
        await rig.timed.answer(Self.hit())
        #expect(rig.state.showsLyricStrip)
        rig.play("Paper Boats", length: 187)
        #expect(rig.state.showsLyricStrip && rig.state.currentLyricIndex() == nil)
        await rig.page.answer(Self.page)
        await rig.grace.answer(true) // slow, but they may still come
        #expect(rig.state.showsLyricStrip)
        await rig.timed.answer(Self.hit())
        #expect(rig.state.showsLyricStrip && rig.isTimed)
        rig.play("Glass Harbour", length: 240)
        await rig.timed.answer(.nothing)
        #expect(!rig.state.showsLyricStrip) // once it's clear there are none
        rig.play("Paper Planes", length: 150)
        #expect(!rig.state.showsLyricStrip) // nor does it come out to look
    }

    @Test func theStripGoesWithTheSwitch() async {
        let rig = Rig()
        rig.finder.setWanted(true)
        await rig.timed.answer(Self.hit())
        rig.state.syncedLyricsPreferred = false
        rig.finder.switchChanged()
        #expect(!rig.state.showsLyricStrip)
    }

    // MARK: The setting and the menus

    @Test func onUnlessSwitchedOff() {
        let defaults = WhatsNewFiles.scratchDefaults()
        let settings = Settings(defaults: defaults)
        #expect(settings.syncedLyricsEnabled)
        defaults.set(false, forKey: "syncedLyricsEnabled") // chosen before this version
        #expect(!settings.syncedLyricsEnabled)
        settings.syncedLyricsEnabled = true
        #expect(settings.syncedLyricsEnabled)
    }

    @Test func theSwitchIsInTheMenuBarAndOnTheSmallPlayers() throws {
        let view = try #require(MainMenu.build().main.items.first { $0.submenu?.title == "View" }?.submenu)
        let item = try #require(view.items.first { $0.title == "Synced Lyrics (LRCLIB)" })
        #expect(item.action == #selector(AppDelegate.toggleSyncedLyrics(_:)))
        #expect(item.toolTip?.contains("lrclib.net") == true)

        let state = PlayerState()
        let controller = PlayerController(state: state, bridge: WebBridge(webView: WKWebView(frame: .zero)), history: HistoryStore())
        let modes = DisplayModeController(state: state, commands: controller, mainWindow: nil, miniShowsLyrics: false)
        for on in [true, false] {
            state.syncedLyricsPreferred = on
            let small = try #require(modes.contextMenu().items.first { $0.title == "Synced Lyrics (LRCLIB)" })
            #expect(small.state == (on ? .on : .off))
        }
    }
}
