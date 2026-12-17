import Foundation
import Testing
import WebKit
@testable import Vinyl33

/// "Last Stop", ten made-up songs: "Song 1" is video "songsong001" and so on.
private enum LastStop {
    static func id(_ number: Int) -> String { String(format: "songsong%03d", number) }
    static func clip(_ number: Int) -> String { String(format: "clipclip%03d", number) }
    static let list = "OLAK5uy_madeuplist"

    static func album(_ count: Int = 10, clips: ClosedRange<Int>? = nil, list: String? = list) -> Album {
        Album(id: "MPREb_laststop", title: "Last Stop", artist: "Ida Vale", meta: ["Album"], tracks: (1...count).map {
            let isClip = clips?.contains($0) == true
            return AlbumTrack(title: "Song \($0)", duration: "3:00", videoId: isClip ? clip($0) : id($0),
                              videoType: isClip ? "MUSIC_VIDEO_TYPE_OMV" : "MUSIC_VIDEO_TYPE_ATV")
        }, playlistId: list)
    }

    /// A queue of the album's songs by number (0: somebody else's song).
    static func queue(_ numbers: [Int], playing: Int = 0) -> [QueuedSong] {
        numbers.enumerated().map { spot, number in
            QueuedSong(key: "@\(spot)", ids: [number == 0 ? "otherother\(spot)" : id(number)],
                       title: number == 0 ? "Elsewhere \(spot)" : "Song \(number)",
                       artist: number == 0 ? "Orbit Club" : "Ida Vale", current: spot == playing)
        }
    }
}

/// Which song of the queue a click on the back of the sleeve means.
@Suite struct SleevePickTests {
    /// Where track `number` of the album is found.
    private func spot(_ number: Int, in songs: [QueuedSong], album: Album = LastStop.album(), artist: String = "Ida Vale") -> Int? {
        SleevePick.spot(of: number - 1, in: album, artist: artist, among: songs)
    }

    @Test func theAlbumIsPlaying() {
        let queue = LastStop.queue(Array(1...10))
        #expect(spot(5, in: queue) == 4)
        #expect(spot(1, in: LastStop.queue(Array(1...10), playing: 7)) == 0) // going back
        #expect(spot(11, in: queue) == nil)
    }

    @Test func anyQueueHoldingItWillDo() {
        #expect(spot(5, in: LastStop.queue([0, 0, 3, 0, 5, 0])) == 4)
        #expect(spot(5, in: LastStop.queue([7, 2, 10, 5, 1, 3])) == 3) // shuffled
    }

    @Test func itIsntInTheQueue() {
        #expect(spot(5, in: []) == nil)
        #expect(spot(5, in: LastStop.queue([1])) == nil)
        #expect(spot(60, in: LastStop.queue(Array(1...50)), album: LastStop.album(80)) == nil) // only partly loaded
    }

    /// Put on to play next, and in its place on the album as well: the one
    /// on the album is meant, since that's the one the rest follows.
    @Test func theSameSongTwice() {
        #expect(spot(5, in: LastStop.queue([1, 5, 2, 3, 4, 5, 6, 7])) == 5)
        #expect(spot(10, in: LastStop.queue([1, 10, 8, 9, 10])) == 4) // the last: by what's before it
        // Nothing to tell them apart by: the next to come up, else the last one played.
        #expect(spot(5, in: LastStop.queue([5, 0, 0, 5, 0, 5], playing: 2)) == 3)
        #expect(spot(5, in: LastStop.queue([5, 0, 5, 0, 0], playing: 4)) == 2)
        // The album in there twice.
        #expect(spot(5, in: LastStop.queue(Array(1...10) + Array(1...10), playing: 8)) == 14)
    }

    @Test func itsOtherVersionIsTheSameSong() {
        var queue = LastStop.queue(Array(1...10))
        // YTM has both behind its Song/Video switch.
        queue[4].ids = [LastStop.clip(5), LastStop.id(5)]
        queue[4].title = "Ida Vale - Song 5 (Official Video)"
        #expect(spot(5, in: queue) == 4)
        // Only the other upload of it: by its name.
        queue[4].ids = [LastStop.clip(5)]
        queue[4].title = "Song 5 (2011 Remaster)"
        #expect(spot(5, in: queue) == 4)
        // A kept album, its music videos swapped for the songs; the queue has YTM's own.
        var kept = LastStop.album()
        kept.tracks[4].musicVideoId = LastStop.clip(5)
        queue[4].title = "Something Unreadable"
        #expect(spot(5, in: queue, album: kept) == 4)
    }

    @Test func anotherRecordingIsNot() {
        var queue = LastStop.queue([1, 0, 0])
        queue[1].title = "Song 5 (Live)"
        queue[1].artist = "Ida Vale"
        queue[2].title = "Song 5" // a cover of it
        #expect(spot(5, in: queue) == nil)
    }

    /// Two tracks of one name: never the one for the other.
    @Test func namesakesOnTheAlbumAreKeptApart() {
        var album = LastStop.album()
        (album.tracks[2].title, album.tracks[7].title) = ("Interlude", "Interlude")
        var queue = LastStop.queue(Array(1...10))
        (queue[2].title, queue[7].title) = ("Interlude", "Interlude")
        #expect(spot(8, in: queue, album: album) == 7)
        queue.remove(at: 7)
        #expect(spot(8, in: queue, album: album) == nil)
    }
}

/// The whole click, against a page that acts as YouTube Music's does.
@MainActor @Suite struct SleeveClickTests {
    /// The album playing from song 1, then 5 clicked: 6 to 10 follow, 4 is
    /// still before it, and shuffle and repeat are as they were.
    @Test func jumpsWithinTheAlbumsQueue() async throws {
        let deck = try await Deck(queue: Array(1...10), repeating: "ALL", shuffled: true)
        try await deck.click(5)
        #expect(try await deck.page.queue() == Array(1...10).map(LastStop.id))
        #expect(try await deck.page.playing() == LastStop.id(5))
        #expect(try await deck.page.run("return [started, jumps, store.state.repeatMode, store.state.shuffleEnabled].join()") == "0,1,ALL,true")
        try await deck.click(2) // back
        #expect(try await deck.page.playing() == LastStop.id(2))
        #expect(try await deck.page.run("return String(started)") == "0")
    }

    /// Past what YTM's own panel draws of a long queue, or with the panel empty.
    @Test func aLongQueueIsAllWithinReach() async throws {
        let deck = try await Deck(queue: Array(1...400), album: LastStop.album(400))
        try await deck.click(390)
        #expect(try await deck.page.playing() == LastStop.id(390))
        #expect(try await deck.page.run("return String(started)") == "0")
    }

    /// The right one of two, and the version behind a Song/Video switch.
    @Test func theSameSongTwiceAndTheOtherVersion() async throws {
        let deck = try await Deck(queue: [1, 5, 2, 3, 4, 5, 6])
        try await deck.page.run("store.state.items[5] = wrapped('\(LastStop.clip(5))', store.state.items[5])")
        try await deck.click(5)
        #expect(try await deck.page.run("return String(selected())") == "5")
        #expect(try await deck.page.run("return String(started)") == "0")
    }

    /// One song put on by itself (with autoplay's picks after it, one of
    /// them off this album): the album from there, through YTM's list.
    @Test func aSongNotInTheQueueBringsItsAlbum() async throws {
        let deck = try await Deck(queue: [1], autoplay: [0, 5, 0])
        try await deck.click(5)
        #expect(try await deck.page.queue() == Array(1...10).map(LastStop.id))
        #expect(try await deck.page.playing() == LastStop.id(5))
        #expect(try await deck.page.run("return lastEndpoint") == "\(LastStop.id(5)) \(LastStop.list) MUSIC_VIDEO_TYPE_ATV")
        #expect(deck.controller.mixtape == nil)
    }

    /// YTM's store out of reach: its panel is read and clicked, as the
    /// crate does.
    @Test func fallsBackOnTheQueuePanel() async throws {
        let deck = try await Deck(queue: Array(1...10), autoplay: [0])
        try await deck.page.run("drawPanel(); delete document.querySelector('#queue').queue;")
        #expect(await deck.bridge.fetchPlaying().map(\.ids) == (1...10).map { [LastStop.id($0)] })
        try await deck.click(5)
        #expect(try await deck.page.playing() == LastStop.id(5))
        #expect(try await deck.page.run("return String(started)") == "0")
    }

    /// An album YTM lists by music videos: its list would play those, so
    /// its songs go on one by one, as they do from the shelf.
    @Test func anAlbumOfMusicVideosPlaysItsSongs() async throws {
        let album = LastStop.album(clips: 4...6)
        let deck = try await Deck(queue: [1], album: album)
        try await deck.click(5)
        #expect(try await deck.page.playing() == LastStop.id(5))
        let run = try #require(deck.controller.mixtape)
        #expect(run.index == 4 && run.tracks.count == 10)
        #expect(await until { deck.controller.mixtape?.findsSongs == false })
        #expect(deck.controller.mixtape?.tracks.map(\.videoId) == (1...10).map { LastStop.id($0) })
        // The next song follows, and one clicked now is jumped to on it.
        _ = deck.controller.mixtapeStep(by: 1)
        await deck.controller.commandTask?.value
        #expect(try await deck.page.playing() == LastStop.id(6))
        try await deck.click(9)
        #expect(try await deck.page.playing() == LastStop.id(9))
        #expect(deck.controller.mixtape?.index == 8)
    }

    /// A mixtape (or a friend's record) with the song on it plays on from there.
    @Test func jumpsWithinAMixtape() async throws {
        let deck = try await Deck(queue: [1])
        let tape = ShelfRecord(title: "Tape", artist: "", videoId: nil, artworkURL: "", addedAt: .now, kind: .mixtape,
                               tracks: [1, 5, 3].map { ShelfTrack(title: "Song \($0)", artist: "Ida Vale", videoId: LastStop.id($0), duration: "") },
                               collectionId: "tape")
        deck.controller.playFromShelf(tape)
        await deck.controller.commandTask?.value
        try await deck.click(5)
        #expect(deck.controller.mixtape?.recordId == tape.id && deck.controller.mixtape?.index == 1)
        #expect(try await deck.page.playing() == LastStop.id(5))
        // Not on it: the tape comes off, and the album goes on.
        try await deck.click(7)
        #expect(deck.controller.mixtape == nil)
        #expect(try await deck.page.queue() == Array(1...10).map(LastStop.id))
    }

    /// It came on by itself just before the click: it isn't started over.
    @Test func theSongAlreadyOnIsLeftAlone() async throws {
        let deck = try await Deck(queue: Array(1...10))
        deck.controller.state.isPlaying = true
        try await deck.click(1)
        #expect(try await deck.page.run("return [started, jumps].join()") == "0,0")
    }

    @Test func aKeptAlbumKnowsItsMusicVideos() {
        var record = ShelfRecord(title: "Last Stop", artist: "Ida Vale", videoId: nil, artworkURL: "", addedAt: .now, kind: .album,
                                 tracks: [ShelfTrack(title: "Song 1", artist: "Ida Vale", videoId: LastStop.id(1), duration: "")],
                                 collectionId: "MPREb_laststop", playlistId: LastStop.list)
        #expect(record.asAlbum?.listPlaysSongs == true)
        record.tracks?[0].musicVideoId = LastStop.clip(1)
        #expect(record.asAlbum?.listPlaysSongs == false)
        #expect(LastStop.album(list: nil).listPlaysSongs == false)
    }

    private func until(_ done: () -> Bool) async -> Bool {
        let end = Date.now.addingTimeInterval(60)
        while !done(), Date.now < end { try? await Task.sleep(for: .milliseconds(20)) }
        return done()
    }
}

/// The app's player on a made-up page.
@MainActor private final class Deck {
    let page: FakeMusic
    let bridge: WebBridge
    let controller: PlayerController
    let album: Album

    init(queue: [Int], autoplay: [Int] = [], album: Album = LastStop.album(), repeating: String = "NONE", shuffled: Bool = false) async throws {
        self.album = album
        page = FakeMusic()
        await page.load()
        bridge = WebBridge(webView: page.web)
        controller = PlayerController(state: PlayerState(), bridge: bridge, history: HistoryStore())
        controller.findSong = { title, _ in title.split(separator: " ").last.flatMap { Int($0) }.map(LastStop.id) }
        let songs = { (numbers: [Int]) in "[" + numbers.map { "['\($0 == 0 ? "otherother1" : LastStop.id($0))', 'Song \($0)']" }.joined(separator: ",") + "]" }
        try await page.run("""
            albumSongs = \(songs(Array(1...album.tracks.count)));
            store.state.items = number(\(songs(queue)).map(s => item(...s)));
            store.state.automixItems = number(\(songs(autoplay)).map(s => item(...s)));
            store.state.repeatMode = '\(repeating)'; store.state.shuffleEnabled = \(shuffled);
            select(0);
            """)
    }

    func click(_ number: Int) async throws {
        controller.playAlbumTrack(number - 1, of: album, artist: "Ida Vale")
        // (Opening the album is a second command, put on by the first.)
        var task = controller.commandTask
        while let current = task {
            await current.value
            task = controller.commandTask == current ? nil : controller.commandTask
        }
    }
}

/// A stand-in for YouTube Music: its queue's store, its player, and its
/// router, which (as YTM's own does) jumps to the item an endpoint's number
/// and video belong to, and makes a new queue, with shuffle and repeat off,
/// of any other. Nothing can leave it, and it plays nothing.
@MainActor private final class FakeMusic: NSObject, WKNavigationDelegate {
    let web: WKWebView
    private var loaded: CheckedContinuation<Void, Never>?

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        web = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        web.navigationDelegate = self
    }

    func load() async {
        await withCheckedContinuation { continuation in
            loaded = continuation
            web.loadHTMLString(Self.html, baseURL: URL(string: "https://music.example.org/"))
        }
    }

    @discardableResult
    func run(_ script: String) async throws -> String? {
        try await web.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .page) as? String
    }

    func playing() async throws -> String? { try await run("return playing") }
    func queue() async throws -> [String]? {
        try await run("return store.state.items.map(i => songOf(i).videoId).join()")?.components(separatedBy: ",")
    }

    func webView(_: WKWebView, didFinish _: WKNavigation!) {
        loaded?.resume()
        loaded = nil
    }

    func webView(_: WKWebView, decidePolicyFor _: WKNavigationAction) async -> WKNavigationActionPolicy {
        loaded == nil ? .cancel : .allow
    }

    private static let html = """
    <ytmusic-app></ytmusic-app>
    <ytmusic-player-bar></ytmusic-player-bar>
    <div id="movie_player"></div>
    <ytmusic-player-queue id="queue"><div id="contents"></div><div id="automix-contents"></div></ytmusic-player-queue>
    <script>
    var playing = '', started = 0, jumps = 0, lastEndpoint = '', albumSongs = [], next = 0;
    var store = {
      state: { items: [], automixItems: [], repeatMode: 'NONE', shuffleEnabled: false },
      getState() { return { queue: this.state }; }, dispatch() {}
    };
    document.querySelector('#queue').queue = { store: { store } };
    document.querySelector('#movie_player').getVideoData = () => ({ video_id: playing, title: '' });

    const item = (videoId, title) => ({ playlistPanelVideoRenderer: {
      videoId, title: { runs: [{ text: title }] }, selected: false,
      longBylineText: { runs: [{ text: 'Ida Vale' }, { text: ' \\u2022 ' }, { text: 'Last Stop' }] },
      navigationEndpoint: { watchEndpoint: { videoId, playlistId: 'OLAK5uy_madeuplist' } } } });
    const wrapped = (videoId, other) => {
      const primary = item(videoId, 'Video');
      primary.playlistPanelVideoRenderer.navigationEndpoint.watchEndpoint.index = number_(other);
      return { playlistPanelVideoWrapperRenderer: { primaryRenderer: primary, counterpart: [{ counterpartRenderer: other }] } };
    };
    const songOf = i => i.playlistPanelVideoRenderer || songOf(i.playlistPanelVideoWrapperRenderer.primaryRenderer);
    const number_ = i => songOf(i).navigationEndpoint.watchEndpoint.index;
    const number = items => { items.forEach(i => { songOf(i).navigationEndpoint.watchEndpoint.index = next++; }); return items; };
    const selected = () => store.state.items.findIndex(i => songOf(i).selected);
    const select = spot => {
      store.state.items.forEach((i, at) => { songOf(i).selected = at === spot; });
      playing = songOf(store.state.items[spot]).videoId;
    };
    document.addEventListener('yt-navigate', e => {
      const watch = e.detail.endpoint.watchEndpoint;
      const config = (watch.watchEndpointMusicSupportedConfigs || {}).watchEndpointMusicConfig || {};
      lastEndpoint = [watch.videoId, watch.playlistId, config.musicVideoType].join(' ');
      const spot = store.state.items.findIndex(i => number_(i) === watch.index && songOf(i).videoId === watch.videoId);
      if (spot !== -1) { jumps += 1; select(spot); return; }
      started += 1;
      const songs = watch.playlistId ? albumSongs : [[watch.videoId, 'Song ' + parseInt(watch.videoId.slice(8), 10)]];
      Object.assign(store.state, { items: number(songs.map(s => item(...s))), automixItems: [], repeatMode: 'NONE', shuffleEnabled: false });
      select(store.state.items.findIndex(i => songOf(i).videoId === watch.videoId));
    });
    // The queue as its panel draws it, each song to be clicked.
    const drawPanel = () => {
      for (const [box, items] of [['#contents', store.state.items], ['#automix-contents', store.state.automixItems]]) {
        items.forEach((i, at) => {
          const row = document.createElement('ytmusic-player-queue-item');
          row.data = songOf(i);
          row.innerHTML = '<span class="song-title">' + row.data.title.runs[0].text + '</span>';
          row.querySelector('.song-title').onclick = () => { jumps += 1; select(at); };
          document.querySelector(box).append(row);
        });
      }
    };
    </script>
    """
}
