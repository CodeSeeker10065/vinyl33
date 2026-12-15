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

    // The same record from two sources, or twice from one, shows once.

    @Test func sameSongSpelledDifferentlyAndAnotherVideo() {
        // Home: the audio track, artists linked "A, B", "(feat. …)" in the
        // title. Recently played: the music video, the player's "A & B".
        let home = [WallItem(kind: .song, title: "Die With A Smile", subtitle: "Lady Gaga, Bruno Mars",
                             artworkURL: "https://lh3.googleusercontent.com/AAA=w544-h544-l90-rj", videoId: "kPa7bsKwL-c")]
        let recents = [
            HistoryEntry(title: "Die With A Smile (Official Music Video)", artist: "Lady Gaga & Bruno Mars",
                         videoId: "zgaCZOQCpp8", artworkURL: "https://i.ytimg.com/vi/zgaCZOQCpp8/hqdefault.jpg", playedAt: .now),
            HistoryEntry(title: "DIE WITH A SMILE", artist: "Lady Gaga x Bruno Mars",
                         videoId: nil, artworkURL: "https://lh3.googleusercontent.com/BBB=w544-h544", playedAt: .now),
        ]
        let list = AlbumWallContent.merge(home: home, library: [], recents: recents)
        #expect(list.map(\.videoId) == ["kPa7bsKwL-c"])
    }

    @Test func sameVideoUnderAnotherTitle() {
        let home = [WallItem(kind: .song, title: "Nights", subtitle: "Frank Ocean", artworkURL: "https://lh3.googleusercontent.com/N1=w544-h544", videoId: "r4l9bFqgMaQ")]
        let recents = [HistoryEntry(title: "Nights (Live)", artist: "Ocean", videoId: "r4l9bFqgMaQ",
                                    artworkURL: "https://lh3.googleusercontent.com/N2=w544-h544", playedAt: .now)]
        #expect(AlbumWallContent.merge(home: home, library: [], recents: recents).count == 1)
    }

    @Test func aSongAndItsAlbumShareTheCover() {
        // The same picture at two sizes is one cover on the wall.
        let home = [
            WallItem(kind: .album, title: "Blonde", subtitle: "Frank Ocean",
                     artworkURL: "https://lh3.googleusercontent.com/BLONDE=w544-h544-l90-rj", browseId: "MPREb_AbCdEf12345"),
            WallItem(kind: .song, title: "Pink + White", subtitle: "Frank Ocean",
                     artworkURL: "https://lh3.googleusercontent.com/BLONDE=w120-h120-l90-rj", videoId: "uzS3WG6__G4"),
        ]
        #expect(AlbumWallContent.merge(home: home, library: [], recents: []).map(\.kind) == [.album])
        // Video stills: one video, whichever still.
        let stills = [
            HistoryEntry(title: "A", artist: "X", videoId: nil, artworkURL: "https://i.ytimg.com/vi/abcdefghijk/hqdefault.jpg", playedAt: .now),
            HistoryEntry(title: "B", artist: "Y", videoId: nil, artworkURL: "https://i.ytimg.com/vi_webp/abcdefghijk/sddefault.webp", playedAt: .now),
        ]
        #expect(AlbumWallContent.merge(home: nil, library: [], recents: stills).count == 1)
    }

    @Test func repeatsWithinOneSource() {
        let song = WallItem(kind: .song, title: "Redbone", subtitle: "Childish Gambino",
                            artworkURL: "https://lh3.googleusercontent.com/R=w544-h544", videoId: "Kp7eSUU9oy8")
        // Home lists it on two shelves (Quick picks and Listen again).
        #expect(AlbumWallContent.merge(home: [song, song], library: [], recents: []).count == 1)
        let played = (0..<3).map { _ in
            HistoryEntry(title: "Redbone", artist: "Childish Gambino", videoId: "Kp7eSUU9oy8",
                         artworkURL: "https://lh3.googleusercontent.com/R=w544-h544", playedAt: .now)
        }
        #expect(AlbumWallContent.merge(home: nil, library: [], recents: played).count == 1)
    }

    @Test func theCentreSleeveIsNotAlsoOnTheWall() {
        let centre = WallItem(kind: .song, title: "Redbone", subtitle: "Childish Gambino",
                              artworkURL: "https://lh3.googleusercontent.com/R=w544-h544", videoId: "Kp7eSUU9oy8")
        let list = AlbumWallContent.merge(home: home, library: [], recents: recents, excluding: centre)
        #expect(list.map(\.title) == ["Nights", "Mix"])
    }

    @Test func differentRecordsStayApart() {
        let home = [
            WallItem(kind: .song, title: "Nights", subtitle: "Frank Ocean", artworkURL: "https://lh3.googleusercontent.com/1=w544-h544", videoId: "r4l9bFqgMaQ"),
            WallItem(kind: .song, title: "Nights", subtitle: "Avicii", artworkURL: "https://lh3.googleusercontent.com/2=w544-h544", videoId: "aaaaaaaaaaa"),
            WallItem(kind: .song, title: "Nikes", subtitle: "Frank Ocean", artworkURL: "https://lh3.googleusercontent.com/3=w544-h544", videoId: "bbbbbbbbbbb"),
            WallItem(kind: .song, title: "(Intro)", subtitle: "M83", artworkURL: "https://lh3.googleusercontent.com/4=w544-h544", videoId: "ccccccccccc"),
            WallItem(kind: .song, title: "(Outro)", subtitle: "M83", artworkURL: "https://lh3.googleusercontent.com/5=w544-h544", videoId: "ddddddddddd"),
        ]
        #expect(AlbumWallContent.merge(home: home, library: [], recents: []).count == 5)
    }

    @Test func looseKeysAndCoverKeys() {
        #expect(WallItem.looseSongKey("Señorita (feat. X) - Remastered 2011", "Shawn Mendes, Camila Cabello")
                == WallItem.looseSongKey("senorita", "Shawn Mendes & Camila Cabello"))
        #expect(WallItem.primaryArtist("A feat. B") == "a")
        #expect(WallItem.primaryArtist("Simon and Garfunkel") == "simon")   // on both sides alike
        #expect(WallItem.coverKey("https://lh3.googleusercontent.com/X=w60-h60-l90-rj")
                == WallItem.coverKey("https://lh3.googleusercontent.com/X=w544-h544"))
        #expect(WallItem.coverKey("https://yt3.ggpht.com/Y=s120") == WallItem.coverKey("https://yt3.ggpht.com/Y=w544-h544"))
        #expect(WallItem.coverKey("") == nil)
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

    @Test func coversATypicalWallNeeds() {
        #expect(layout.rows == 9 && layout.columns == 11)
        #expect(layout.coversForNoRepeatInAColumn == 9)
        #expect(layout.coversForNoSharedNeighbours == 18)
        #expect(layout.coversForAllDifferent == 99)
    }

    /// Every cover on screen over ten minutes of drift, per column.
    func shown(count: Int, in layout: WallLayout) -> [[(y: CGFloat, item: Int)]] {
        var frames: [[(y: CGFloat, item: Int)]] = []
        for step in stride(from: 0.0, through: 600, by: 0.37) {
            for column in 0..<layout.columns {
                frames.append(layout.slots(column: column, at: step).map {
                    ($0.center.y, layout.itemIndex(column: column, tile: $0.id, count: count))
                })
            }
        }
        return frames
    }

    @Test func aColumnNeverShowsACoverTwiceAtOnce() {
        for count in [9, 12, 18, 30, 60, 99, 150] {
            for column in 0..<layout.columns {
                for t in stride(from: 0.0, through: 600, by: 0.37) {
                    let items = layout.slots(column: column, at: t).map {
                        layout.itemIndex(column: column, tile: $0.id, count: count)
                    }
                    #expect(Set(items).count == items.count, "count \(count) column \(column) t \(t)")
                }
            }
        }
    }

    @Test func neighbouringColumnsNeverShareACover() {
        // Drift speeds differ, so tiles at the same height change over time;
        // with 18+ covers neighbours draw from different groups entirely.
        for count in [18, 30, 60, 99, 150] {
            var perColumn = Array(repeating: Set<Int>(), count: layout.columns)
            for column in 0..<layout.columns {
                for t in stride(from: 0.0, through: 600, by: 1.3) {
                    for slot in layout.slots(column: column, at: t) {
                        perColumn[column].insert(layout.itemIndex(column: column, tile: slot.id, count: count))
                    }
                }
            }
            for column in 1..<layout.columns {
                #expect(perColumn[column].isDisjoint(with: perColumn[column - 1]), "count \(count) columns \(column - 1)/\(column)")
            }
        }
    }

    @Test func everyCoverGetsAPlace() {
        for count in [1, 5, 9, 18, 40, 99, 150] {
            var all = Set<Int>()
            for column in 0..<layout.columns {
                for tile in -40..<40 { all.insert(layout.itemIndex(column: column, tile: tile, count: count)) }
            }
            #expect(all == Set(0..<min(count, 150)), "count \(count)")
        }
        #expect(layout.itemIndex(column: 3, tile: -7, count: 5) >= 0)
    }

    @Test func otherWindowSizesToo() {
        for size in [CGSize(width: 800, height: 500), CGSize(width: 3440, height: 1440), CGSize(width: 1280, height: 1400)] {
            let l = WallLayout(size: size)
            for count in [l.coversForNoSharedNeighbours, l.coversForAllDifferent] {
                for column in 1..<l.columns {
                    let a = Set((-30..<30).map { l.itemIndex(column: column - 1, tile: $0, count: count) })
                    let b = Set((-30..<30).map { l.itemIndex(column: column, tile: $0, count: count) })
                    #expect(a.isDisjoint(with: b))
                }
            }
        }
    }
}

// MARK: - Showing it (automatically, and by hand)

/// A wall with no network: no Home suggestions, nothing in the library, the
/// loaded song in the middle. The pointer is driven by hand
/// (checkPointer(now:)), so no timer races the test.
@MainActor
final class WallRig {
    let state = PlayerState()
    let wall: AlbumWallModel
    var full = true
    var pointerInside = true
    var menuOpen = false
    var inputIdle: TimeInterval = 0

    init(playing: Bool, pausedFor: TimeInterval = 0, inputIdle: TimeInterval = 0) {
        state.title = "Golden Hour"
        state.artist = "JVKE"
        state.videoId = "PEM0Vs8jf1w"
        state.isPlaying = playing
        state.pausedSince = playing ? nil : .now - pausedFor
        self.inputIdle = inputIdle
        wall = AlbumWallModel(state: state, sources: AlbumWallSources(
            home: { nil }, library: { [] }, recents: { [] }))
        wall.watchesPointer = false
        wall.isFullWindow = { [unowned self] in self.full }
        wall.inputIdle = { [unowned self] in self.inputIdle }
        wall.pointerInWindow = { [unowned self] in self.pointerInside }
        wall.pointerLeaveSuspended = { [unowned self] in self.menuOpen }
    }

    func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<40 where !condition() { try? await Task.sleep(for: .milliseconds(50)) }
    }

    /// Up by hand, then the pointer has been over it.
    func forcedAndHovered() async {
        wall.forceShow()
        await waitUntil { wall.isShown }
        wall.checkPointer()
    }

    /// Seconds of the wall's checks (pointer every 0.2 s, the idle check
    /// every 5 s) from `start`, with `move` run before each pointer check.
    func run(seconds: TimeInterval, from start: Date = .now, move: (TimeInterval) -> Void = { _ in }) {
        var t: TimeInterval = 0
        while t <= seconds {
            move(t)
            wall.checkPointer(now: start + t)
            if Int(t * 5) % 25 == 0 { wall.evaluate(now: start + t) }
            t += 0.2
        }
    }
}

@MainActor @Suite(.serialized) struct AlbumWallShowTests {
    @Test func comesUpAfterAQuietMinuteAndMusicStartingLeavesItUp() async {
        let rig = WallRig(playing: false, pausedFor: 61, inputIdle: 61)
        rig.wall.evaluate()
        await rig.waitUntil { rig.wall.isShown }
        #expect(rig.wall.isShown && !rig.wall.forced)
        // Once up, playback isn't asked again: only a way out closes it.
        rig.state.isPlaying = true
        rig.wall.evaluate()
        #expect(rig.wall.isShown)
    }

    @Test func staysDownWhileActiveOrPlaying() async {
        let busy = WallRig(playing: false, pausedFor: 61, inputIdle: 30)
        let playing = WallRig(playing: true, inputIdle: 999)
        busy.wall.evaluate()
        playing.wall.evaluate()
        try? await Task.sleep(for: .milliseconds(400))
        #expect(!busy.wall.isShown && !playing.wall.isShown)
    }

    @Test func forceShowWorksWhilePlayingAndStaysUp() async {
        let rig = WallRig(playing: true)
        rig.wall.forceShow()
        await rig.waitUntil { rig.wall.isShown }
        #expect(rig.wall.isShown && rig.wall.forced)
        #expect(rig.wall.lastSpun?.videoId == "PEM0Vs8jf1w")
        rig.wall.evaluate()
        #expect(rig.wall.isShown)
    }

    @Test func forcedWallWaitsForTheFullWindow() async {
        let rig = WallRig(playing: true)
        rig.full = false
        rig.wall.forceShow()
        try? await Task.sleep(for: .milliseconds(300))
        #expect(!rig.wall.isShown)
        rig.full = true       // back from the mini player
        await rig.waitUntil { rig.wall.isShown }
        #expect(rig.wall.isShown)
    }

    @Test func choosingWhilePlayingWaitsForTheNewSong() async {
        let rig = WallRig(playing: true)
        rig.wall.forceShow()
        await rig.waitUntil { rig.wall.isShown }
        let pick = WallItem(kind: .song, title: "Midnight City", subtitle: "M83",
                            artworkURL: "", videoId: "dX3k_QDnzHE")
        rig.wall.choose(pick)
        try? await Task.sleep(for: .milliseconds(400))
        #expect(rig.wall.isShown && rig.wall.cueing == pick)   // old song still playing
        rig.state.videoId = "dX3k_QDnzHE"
        await rig.waitUntil { !rig.wall.isShown }
        #expect(!rig.wall.isShown)
    }

    @Test func lastSpunWhilePlayingJustBringsTheDeckBack() async {
        let rig = WallRig(playing: true)
        var resumed = false
        rig.wall.resume = { _ in resumed = true }
        rig.wall.forceShow()
        await rig.waitUntil { rig.wall.isShown }
        let before = rig.wall.deckRequests
        rig.wall.chooseLastSpun()
        #expect(!rig.wall.isShown && !resumed && rig.wall.deckRequests == before + 1)
    }
}

// MARK: - Regressions: it closed by itself

@MainActor @Suite(.serialized) struct AlbumWallStaysUpTests {
    /// Bug 1: View > Show Album Wall faded in, then straight back out.
    /// Chosen from the menu, the pointer is in the menu bar (outside the
    /// window) while the menu closes and the wall fades in.
    @Test func showAlbumWallFromTheMenuStaysUp() async {
        let rig = WallRig(playing: true)
        rig.pointerInside = false      // in the menu bar
        rig.menuOpen = true            // the View menu is still tracking
        rig.wall.forceShow()           // the menu item's action
        await rig.waitUntil { rig.wall.isShown }
        #expect(rig.wall.isShown)
        let start = Date.now
        rig.run(seconds: 1, from: start)            // menu closing
        rig.menuOpen = false
        rig.run(seconds: 5, from: start + 1.2)      // pointer still up in the menu bar
        #expect(rig.wall.isShown)
        rig.pointerInside = true                    // back down over the wall
        rig.run(seconds: 30, from: start + 6.4)     // music still playing, 5 s checks
        #expect(rig.wall.isShown)
    }

    /// Bug 2: browsing with the mouse only, the wall closed after a while.
    /// Moving the mouse keeps input idle near zero (the show rule turns
    /// false) and a touch surface sends scroll events.
    @Test func twoMinutesOfMouseMovementLeaveItUp() async {
        for forced in [false, true] {
            let rig = WallRig(playing: false, pausedFor: 61, inputIdle: 61)
            if forced { rig.wall.forceShow() } else { rig.wall.evaluate() }
            await rig.waitUntil { rig.wall.isShown }
            rig.run(seconds: 150) { t in
                rig.inputIdle = 0                       // the mouse is moving
                rig.state.pausedSince = .now            // and playback rules mustn't be asked either
                rig.pointerInside = true
                #expect(AlbumWallModel.reaction(to: .scrollWheel, isRepeat: false, modifiers: []) == .swallow)
            }
            #expect(rig.wall.isShown, "forced: \(forced)")
        }
    }

    @Test func brushingTheWindowEdgeIsNotLeaving() async {
        let rig = WallRig(playing: false)
        await rig.forcedAndHovered()
        let start = Date.now
        // Out over the edge for 0.8 s, back in, out again 0.6 s.
        rig.run(seconds: 3, from: start) { t in
            rig.pointerInside = !((0.4..<1.2).contains(t) || (2.0..<2.6).contains(t))
        }
        #expect(rig.wall.isShown)
    }

    @Test func scrollingDoesNothing() {
        #expect(AlbumWallModel.reaction(to: .scrollWheel, isRepeat: false, modifiers: []) == .swallow)
        #expect(AlbumWallModel.reaction(to: .scrollWheel, isRepeat: false, modifiers: .command) == .swallow)
        #expect(AlbumWallModel.reaction(to: .mouseMoved, isRepeat: false, modifiers: []) == .pass)
    }
}

// MARK: - The ways out

@MainActor @Suite(.serialized) struct AlbumWallDismissTests {
    @Test func anyKey() async {
        #expect(AlbumWallModel.reaction(to: .keyDown, isRepeat: false, modifiers: []) == .dismissAndSwallow)
        #expect(AlbumWallModel.reaction(to: .keyDown, isRepeat: false, modifiers: .command) == .dismissAndPass)
        // A key still repeating from before (⇧⌘W held) doesn't close it.
        #expect(AlbumWallModel.reaction(to: .keyDown, isRepeat: true, modifiers: [.command, .shift]) == .swallow)
        let rig = WallRig(playing: false)
        await rig.forcedAndHovered()
        rig.wall.dismiss()     // what the key monitor calls
        #expect(!rig.wall.isShown)
    }

    @Test func aClickBetweenCovers() async {
        let rig = WallRig(playing: false)
        await rig.forcedAndHovered()
        rig.wall.dismiss()     // the background's tap
        #expect(!rig.wall.isShown)
    }

    @Test func shiftCommandWAgain() async {
        // By the menu with the mouse: the action toggles it off.
        let rig = WallRig(playing: true)
        await rig.forcedAndHovered()
        rig.wall.forceShow()
        #expect(!rig.wall.isShown)
        try? await Task.sleep(for: .milliseconds(300))
        #expect(!rig.wall.isShown)
        // By the keys: the key monitor closes it, then the menu item fires.
        let keys = WallRig(playing: true)
        await keys.forcedAndHovered()
        #expect(AlbumWallModel.reaction(to: .keyDown, isRepeat: false, modifiers: [.command, .shift]) == .dismissAndPass)
        keys.wall.dismiss()
        keys.wall.forceShow()
        try? await Task.sleep(for: .milliseconds(300))
        #expect(!keys.wall.isShown)
    }

    @Test func thePointerLeavingForASecond() async {
        let rig = WallRig(playing: false)
        await rig.forcedAndHovered()
        let start = Date.now
        rig.pointerInside = false
        rig.run(seconds: 0.8, from: start)
        #expect(rig.wall.isShown)
        rig.run(seconds: 0.4, from: start + 1.0)
        #expect(!rig.wall.isShown)
    }

    @Test func leavingIsIgnoredWhileAMenuIsOpenOrTheWindowResizes() async {
        let rig = WallRig(playing: false)
        await rig.forcedAndHovered()
        let start = Date.now
        rig.pointerInside = false
        rig.menuOpen = true
        rig.run(seconds: 10, from: start)
        #expect(rig.wall.isShown)
        // Once the menu (or resize) is over, leaving counts again only after
        // the pointer has been back over the wall.
        rig.menuOpen = false
        rig.run(seconds: 3, from: start + 10.2)
        #expect(rig.wall.isShown)
        rig.pointerInside = true
        rig.wall.checkPointer(now: start + 13.4)
        rig.pointerInside = false
        rig.run(seconds: 1.2, from: start + 13.6)
        #expect(!rig.wall.isShown)
    }

    @Test func windowWatchSuspendsForMenusAndResizes() {
        #expect(WallWindowWatch.suspended(menusOpen: 1, inLiveResize: false, sinceWindowChange: 99))
        #expect(WallWindowWatch.suspended(menusOpen: 0, inLiveResize: true, sinceWindowChange: 99))
        #expect(WallWindowWatch.suspended(menusOpen: 0, inLiveResize: false, sinceWindowChange: 0.3))
        #expect(!WallWindowWatch.suspended(menusOpen: 0, inLiveResize: false, sinceWindowChange: 1))
    }

    @Test func switchingToASmallMode() async {
        let rig = WallRig(playing: true)
        await rig.forcedAndHovered()
        rig.full = false       // ⌘2, ⌘3, ⌘4 or minimised
        rig.wall.checkPointer()
        #expect(!rig.wall.isShown)
    }

    @Test func aCoverClickStartingPlayback() async {
        let rig = WallRig(playing: false)
        var played: WallItem?
        rig.wall.playItem = { played = $0 }
        await rig.forcedAndHovered()
        let pick = WallItem(kind: .song, title: "Midnight City", subtitle: "M83",
                            artworkURL: "", videoId: "dX3k_QDnzHE")
        rig.wall.choose(pick)
        #expect(played == pick && rig.wall.isShown)
        rig.state.isPlaying = true
        rig.state.videoId = "dX3k_QDnzHE"
        await rig.waitUntil { !rig.wall.isShown }
        #expect(!rig.wall.isShown)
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
