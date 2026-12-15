import AppKit
import Foundation
import Testing
@testable import Vinyl33

private func fixture(_ name: String) throws -> Any {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try JSONSerialization.jsonObject(with: Data(contentsOf: url))
}

// MARK: - Idle logic

@Suite struct AlbumWallIdleTests {
    let now = Date(timeIntervalSinceReferenceDate: 1_000_000)
    let delay = Settings.albumWallIdleDelay

    @Test func delayIsOneMinute() { #expect(delay == 60) }

    @Test func pausedSinceStartsWhenPlaybackStopsAndKeepsItsTime() {
        let first = AlbumWallIdle.pausedSince(previous: nil, isPlaying: false, now: now)
        #expect(first == now)
        let later = AlbumWallIdle.pausedSince(previous: first, isPlaying: false, now: now + 50)
        #expect(later == now) // not moved on by later polls
        #expect(AlbumWallIdle.pausedSince(previous: first, isPlaying: true, now: now + 60) == nil)
    }

    @Test func showsAfterThreeMinutesPausedAndIdle() {
        #expect(AlbumWallIdle.shouldShow(fullWindow: true, isPlaying: false, pausedSince: now - delay,
                                         inputIdle: delay, now: now))
    }

    @Test func neverWhilePlaying() {
        #expect(!AlbumWallIdle.shouldShow(fullWindow: true, isPlaying: true, pausedSince: now - 999,
                                          inputIdle: 999, now: now))
    }

    @Test func notBeforeThreeMinutesPaused() {
        #expect(!AlbumWallIdle.shouldShow(fullWindow: true, isPlaying: false, pausedSince: now - delay + 1,
                                          inputIdle: 999, now: now))
        #expect(!AlbumWallIdle.shouldShow(fullWindow: true, isPlaying: false, pausedSince: nil,
                                          inputIdle: 999, now: now))
    }

    @Test func notWhileTheListenerIsActive() {
        #expect(!AlbumWallIdle.shouldShow(fullWindow: true, isPlaying: false, pausedSince: now - 999,
                                          inputIdle: delay - 1, now: now))
    }

    @Test func onlyInTheFullWindow() {
        #expect(!AlbumWallIdle.shouldShow(fullWindow: false, isPlaying: false, pausedSince: now - 999,
                                          inputIdle: 999, now: now))
    }

    @Test func prefetchesHalfTheWaitAheadAtMostAMinute() {
        #expect(AlbumWallIdle.prefetchLead(delay: 60) == 30)
        #expect(AlbumWallIdle.prefetchLead(delay: 180) == 60)
        let lead = AlbumWallIdle.prefetchLead(delay: delay)
        #expect(!AlbumWallIdle.shouldPrefetch(isPlaying: false, pausedSince: now - delay + lead + 1, now: now))
        #expect(AlbumWallIdle.shouldPrefetch(isPlaying: false, pausedSince: now - delay + lead, now: now))
        #expect(!AlbumWallIdle.shouldPrefetch(isPlaying: true, pausedSince: now - 999, now: now))
    }

    @Test func systemInputIdleIsReadable() {
        // No permission needed; just a number.
        #expect(AlbumWallModel.systemInputIdle() >= 0)
    }
}

// MARK: - Suggestion parsing (recorded and hand-made Home responses)

@MainActor @Suite struct HomeFeedTests {
    @Test func recordedHomeGivesSongsAndMixes() throws {
        let items = HomeFeed.parse(try fixture("home_recorded"))
        #expect(!items.isEmpty)
        let songs = items.filter { $0.kind == .song }
        let lists = items.filter { $0.kind == .playlist }
        #expect(songs.count == 4)
        #expect(lists.count == 4)
        let song = try #require(songs.first)
        #expect(song.videoId == "5F28ye50-Kc")
        #expect(song.videoType == "MUSIC_VIDEO_TYPE_ATV")
        #expect(!song.title.isEmpty && !song.subtitle.isEmpty)
        let mix = try #require(lists.first)
        #expect(mix.playlistId == "RDCLAK5uy_nTbyVypdXPQd00z15bTWjZr7pG-26yyQ4")
        #expect(mix.playParams == "wAEB")
        for item in items {
            #expect(item.artworkURL.hasPrefix("https://"))
            #expect(item.artworkURL.contains("w544-h544"))
        }
    }

    @Test func classifiesByIdNotByShelfTitle() throws {
        let items = HomeFeed.parse(try fixture("home_mixed"))
        #expect(items.map(\.kind) == [.album, .album, .playlist, .song, .song])
        let album = items[0]
        #expect(album.browseId == "MPREb_AbCdEf12345")
        #expect(album.subtitle == "Frank Ocean")
        #expect(album.playlistId == "OLAK5uy_abcdefghijklmnopqrstuvwxyz0123456")
        #expect(items[1].subtitle == "Nobody Linked") // "Single • Nobody Linked"
        #expect(items[2].playlistId == "RDTMAKmixmixmixmixmixmixmixmix")
        #expect(items[3].videoId == "aBcDeFgHiJk")
        #expect(items[3].videoType == "MUSIC_VIDEO_TYPE_OMV")
        #expect(items[4].videoId == "uzS3WG6__G4")
        #expect(items[4].artworkURL == "https://lh3.googleusercontent.com/song1=w544-h544-l90-rj")
    }

    @Test func leavesOutArtistsPodcastsAndUnsafeIds() throws {
        let items = HomeFeed.parse(try fixture("home_mixed"))
        #expect(!items.contains { $0.title == "Some Artist" })
        #expect(!items.contains { $0.title == "A Podcast" })
        #expect(!items.contains { $0.title == "Bad ID" })
        // The same song twice in a shelf is listed once.
        #expect(items.filter { $0.videoId == "uzS3WG6__G4" }.count == 1)
    }

    @Test func emptyOrOddJsonGivesNothing() {
        #expect(HomeFeed.parse([String: Any]()).isEmpty)
        #expect(HomeFeed.parse(["contents": ["musicTwoRowItemRenderer": ["title": 3]]]).isEmpty)
    }

    @Test func sameListIgnoresTheBrowsePrefix() {
        #expect(HomeFeed.sameList("VLRDCLAK5uy_abc", "RDCLAK5uy_abc"))
        #expect(HomeFeed.sameList("RDCLAK5uy_abc", "RDCLAK5uy_abc"))
        #expect(!HomeFeed.sameList("", "RDCLAK5uy_abc"))
        #expect(!HomeFeed.sameList("RDCLAK5uy_abd", "RDCLAK5uy_abc"))
    }
}

// MARK: - Click routing

@MainActor @Suite struct WallRouteTests {
    @Test func songWithItsVideo() {
        let item = WallItem(kind: .song, title: "Nights", subtitle: "Frank Ocean", artworkURL: "x", videoId: "r4l9bFqgMaQ")
        #expect(WallRoute.action(for: item) == .song(videoId: "r4l9bFqgMaQ", title: "Nights", artist: "Frank Ocean"))
    }

    @Test func recentlyPlayedSongWithoutVideoIsSearched() {
        let item = WallItem(kind: .song, title: "Nights", subtitle: "Frank Ocean", artworkURL: "x")
        #expect(WallRoute.action(for: item) == .song(videoId: nil, title: "Nights", artist: "Frank Ocean"))
    }

    @Test func albumIsLookedUp() {
        let item = WallItem(kind: .album, title: "Blonde", subtitle: "Frank Ocean", artworkURL: "x",
                            playlistId: "OLAK5uy_abcdefghijk", browseId: "MPREb_AbCdEf12345")
        #expect(WallRoute.action(for: item) == .album(browseId: "MPREb_AbCdEf12345", playlistId: "OLAK5uy_abcdefghijk"))
    }

    @Test func mixPlaysFromItsList() {
        let item = WallItem(kind: .playlist, title: "Supermix", subtitle: "", artworkURL: "x",
                            playlistId: "RDTMAKmixmix", playParams: "wAEB")
        #expect(WallRoute.action(for: item) == .playlist(playlistId: "RDTMAKmixmix", params: "wAEB"))
    }

    @Test func unsafeIdsPlayNothing() {
        #expect(WallRoute.action(for: WallItem(kind: .song, title: "x", subtitle: "", artworkURL: "x",
                                               videoId: "bad id';")) == .none)
        #expect(WallRoute.action(for: WallItem(kind: .album, title: "x", subtitle: "", artworkURL: "x",
                                               browseId: "UCnotanalbum")) == .none)
        #expect(WallRoute.action(for: WallItem(kind: .playlist, title: "x", subtitle: "", artworkURL: "x",
                                               playlistId: "a'b")) == .none)
        // Odd params are dropped, the list still plays.
        #expect(WallRoute.action(for: WallItem(kind: .playlist, title: "x", subtitle: "", artworkURL: "x",
                                               playlistId: "RDTMAKmixmix", playParams: "x');"))
                == .playlist(playlistId: "RDTMAKmixmix", params: nil))
    }
}

// MARK: - Content order, dedupe and cache

@Suite struct AlbumWallContentTests {
    let home = [
        WallItem(kind: .song, title: "Nights", subtitle: "Frank Ocean", artworkURL: "a", videoId: "r4l9bFqgMaQ"),
        WallItem(kind: .playlist, title: "Mix", subtitle: "", artworkURL: "b", playlistId: "RDTMAKmixmix"),
    ]
    let library = [ShelfRecord(title: "Blonde", artist: "Frank Ocean", videoId: nil, artworkURL: "c",
                               addedAt: .now, kind: .album, collectionId: "MPREb_AbCdEf12345", fromLibrary: true)]
    let recents = [
        HistoryEntry(title: "Nights", artist: "Frank Ocean", videoId: nil, artworkURL: "d", playedAt: .now),
        HistoryEntry(title: "Redbone", artist: "Childish Gambino", videoId: "Kp7eSUU9oy8", artworkURL: "e", playedAt: .now),
        HistoryEntry(title: "No Cover", artist: "X", videoId: nil, artworkURL: "", playedAt: .now),
    ]

    @Test func homeThenRecentsDeduped() {
        let list = AlbumWallContent.merge(home: home, library: library, recents: recents)
        #expect(list.map(\.title) == ["Nights", "Mix", "Redbone"])
    }

    @Test func libraryWhenHomeFailed() {
        let list = AlbumWallContent.merge(home: nil, library: library, recents: recents)
        #expect(list.map(\.title) == ["Blonde", "Nights", "Redbone"])
        #expect(list.first?.browseId == "MPREb_AbCdEf12345")
        #expect(AlbumWallContent.merge(home: [], library: library, recents: []).map(\.kind) == [.album])
    }

    @Test func cacheGoesStaleAfterThirtyMinutes() {
        let t = Date(timeIntervalSinceReferenceDate: 5_000)
        #expect(WallSuggestionCache().isStale(at: t))
        let cache = WallSuggestionCache(items: home, fetchedAt: t)
        #expect(!cache.isStale(at: t + 29 * 60))
        #expect(cache.isStale(at: t + 30 * 60))
    }
}

// MARK: - Layout and drift

@Suite struct WallLayoutTests {
    let layout = WallLayout(size: CGSize(width: 1440, height: 900))

    @Test func columnsAlternate() {
        #expect(WallLayout.driftsUp(column: 0))
        #expect(!WallLayout.driftsUp(column: 1))
        #expect(WallLayout.driftsUp(column: 2))
        let up = layout.slots(column: 0, at: 1)[2].center.y - layout.slots(column: 0, at: 0)[2].center.y
        let down = layout.slots(column: 1, at: 1)[2].center.y - layout.slots(column: 1, at: 0)[2].center.y
        #expect(up < 0 && down > 0)
    }

    @Test func speedsStayCalm() {
        for c in 0..<24 { #expect((14...22).contains(WallLayout.speed(column: c))) }
    }

    @Test func noSeamWhereTheColumnWraps() {
        // Every tile moves by exactly speed × dt between frames, including
        // across the moment a tile leaves one edge and its index rolls over.
        for column in 0..<4 {
            let dt = 1.0 / 60
            for step in 0..<1200 {
                let t = Double(step) * dt
                let a = Dictionary(uniqueKeysWithValues: layout.slots(column: column, at: t).map { ($0.id, $0.center.y) })
                let b = layout.slots(column: column, at: t + dt)
                let moved = b.compactMap { slot in a[slot.id].map { slot.center.y - $0 } }
                #expect(!moved.isEmpty)
                let expected = WallLayout.speed(column: column) * dt * (WallLayout.driftsUp(column: column) ? -1 : 1)
                for m in moved { #expect(abs(Double(m) - expected) < 1e-6) }
            }
        }
    }

    @Test func gridCoversTheWindow() {
        let slots = layout.slots(column: 0, at: 3.3)
        #expect(slots.first!.center.y + layout.cell / 2 <= 0 + 0.001)
        #expect(slots.last!.center.y - layout.cell / 2 >= 900 - 0.001)
        #expect(layout.left - layout.cell / 2 <= 0)
        #expect(layout.left + CGFloat(layout.columns - 1) * layout.pitch + layout.cell / 2 >= 1440)
    }

    @Test func neighboursDiffer() {
        for tile in 0..<20 {
            #expect(WallLayout.itemIndex(column: 0, tile: tile, count: 30) != WallLayout.itemIndex(column: 1, tile: tile, count: 30))
        }
        #expect(WallLayout.itemIndex(column: 3, tile: -7, count: 5) >= 0)
    }
}

// MARK: - Showing it (automatically, and by hand)

@MainActor @Suite(.serialized) struct AlbumWallShowTests {
    /// A wall with no network: no Home suggestions, nothing in the library,
    /// the loaded song in the middle.
    func makeWall(playing: Bool, pausedFor: TimeInterval = 0, inputIdle: TimeInterval = 0)
        -> (AlbumWallModel, PlayerState) {
        let state = PlayerState()
        state.title = "Golden Hour"
        state.artist = "JVKE"
        state.videoId = "PEM0Vs8jf1w"
        state.isPlaying = playing
        state.pausedSince = playing ? nil : .now - pausedFor
        let wall = AlbumWallModel(state: state, sources: AlbumWallSources(
            home: { nil }, library: { [] }, recents: { [] }))
        wall.isFullWindow = { true }
        wall.inputIdle = { inputIdle }
        return (wall, state)
    }

    func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<40 where !condition() { try? await Task.sleep(for: .milliseconds(50)) }
    }

    @Test func comesUpAfterAQuietMinute() async {
        let (wall, state) = makeWall(playing: false, pausedFor: 61, inputIdle: 61)
        wall.evaluate()
        await waitUntil { wall.isShown }
        #expect(wall.isShown && !wall.forced)
        // Music starting some other way still takes it down.
        state.isPlaying = true
        wall.evaluate()
        #expect(!wall.isShown)
    }

    @Test func staysDownWhileActiveOrPlaying() async {
        let (busy, _) = makeWall(playing: false, pausedFor: 61, inputIdle: 30)
        let (playing, _) = makeWall(playing: true, inputIdle: 999)
        busy.evaluate()
        playing.evaluate()
        try? await Task.sleep(for: .milliseconds(400))
        #expect(!busy.isShown && !playing.isShown)
    }

    @Test func forceShowWorksWhilePlayingAndStaysUp() async {
        let (wall, _) = makeWall(playing: true)
        wall.forceShow()
        await waitUntil { wall.isShown }
        #expect(wall.isShown && wall.forced)
        #expect(wall.lastSpun?.videoId == "PEM0Vs8jf1w")
        wall.evaluate()   // the 5 s check, music still playing
        #expect(wall.isShown)
        wall.dismiss()    // any key, a click between covers, the pointer leaving
        #expect(!wall.isShown && !wall.forced)
    }

    @Test func theShortcutPressedAgainClosesRatherThanReopens() async {
        let (wall, _) = makeWall(playing: false)
        wall.forceShow()
        await waitUntil { wall.isShown }
        wall.dismiss()    // the key monitor sees ⇧⌘W first…
        wall.forceShow()  // …then the menu item fires
        try? await Task.sleep(for: .milliseconds(300))
        #expect(!wall.isShown)
    }

    @Test func forcedWallWaitsForTheFullWindowAndLeavesWithIt() async {
        let (wall, _) = makeWall(playing: true)
        var full = false
        wall.isFullWindow = { full }
        wall.forceShow()
        try? await Task.sleep(for: .milliseconds(300))
        #expect(!wall.isShown)
        full = true       // the window came back from the mini player
        await waitUntil { wall.isShown }
        #expect(wall.isShown)
        full = false      // ⌘2
        wall.evaluate()
        #expect(!wall.isShown)
    }

    @Test func lastSpunWhilePlayingJustBringsTheDeckBack() async {
        let (wall, _) = makeWall(playing: true)
        var resumed = false
        wall.resume = { _ in resumed = true }
        wall.forceShow()
        await waitUntil { wall.isShown }
        let before = wall.deckRequests
        wall.chooseLastSpun()
        #expect(!wall.isShown && !resumed && wall.deckRequests == before + 1)
    }

    @Test func choosingWhilePlayingWaitsForTheNewSong() async {
        let (wall, state) = makeWall(playing: true)
        wall.forceShow()
        await waitUntil { wall.isShown }
        let pick = WallItem(kind: .song, title: "Midnight City", subtitle: "M83",
                            artworkURL: "", videoId: "dX3k_QDnzHE")
        wall.choose(pick)
        try? await Task.sleep(for: .milliseconds(400))
        #expect(wall.isShown && wall.cueing == pick)   // old song still playing
        state.videoId = "dX3k_QDnzHE"
        await waitUntil { !wall.isShown }
        #expect(!wall.isShown)
    }
}

@MainActor @Suite struct ShowAlbumWallMenuTests {
    @Test func viewMenuHasShowAlbumWallOnShiftCommandW() throws {
        let main = MainMenu.build().main
        let view = try #require(main.items.first { $0.title == "View" }?.submenu)
        let item = try #require(view.items.first { $0.title == "Show Album Wall" })
        #expect(item.keyEquivalent == "w")
        #expect(item.keyEquivalentModifierMask == [.command, .shift])
        #expect(item.action == #selector(AppDelegate.showAlbumWall(_:)))
    }

    @Test func noOtherItemUsesShiftCommandW() {
        func all(_ menu: NSMenu) -> [NSMenuItem] {
            menu.items.flatMap { [$0] + ($0.submenu.map(all) ?? []) }
        }
        let clashes = all(MainMenu.build().main).filter {
            $0.keyEquivalent.lowercased() == "w"
                && $0.keyEquivalentModifierMask.intersection([.command, .shift, .option, .control])
                    == [.command, .shift]
                || $0.keyEquivalent == "W" && $0.keyEquivalentModifierMask.intersection([.command, .option, .control]) == [.command]
        }
        #expect(clashes.map(\.title) == ["Show Album Wall"])
    }
}
