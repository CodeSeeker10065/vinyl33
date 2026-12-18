import WebKit

struct TrackSnapshot: Decodable, Sendable {
    var title: String
    var artist: String
    var videoId: String?
    var videoTitle: String?
    var albumArt: String?
    var urlVideoId: String?
    /// LIKE | DISLIKE | INDIFFERENT, or '' with no like control (signed out).
    var likeStatus: String?
    var artworkURL: String
    var isPlaying: Bool
    var position: Double
    var duration: Double
    /// YTM's shuffle 'ON' | 'OFF' and repeat 'NONE' | 'ALL' | 'ONE'
    /// ('' with no such button).
    var shuffle: String?
    var repeatMode: String?
}

enum BridgeResult: Sendable {
    case ok(TrackSnapshot)
    case notReady // page still loading / not signed in / player bar absent
    case failure(String)
}

/// Runs the YTMusicJS payloads directly in the embedded web view — the same
/// same page scripts, executed directly in the embedded web view.
@MainActor
final class WebBridge {
    private weak var webView: WKWebView?

    init(webView: WKWebView) {
        self.webView = webView
    }

    private func eval(_ js: String) async -> String? {
        guard let webView, !webView.isLoading || webView.url != nil else { return nil }
        return (try? await webView.evaluateJavaScript(js)) as? String
    }

    // MARK: State

    func fetchState() async -> BridgeResult {
        guard let raw = await eval(YTMusicJS.state),
              let data = raw.data(using: .utf8) else { return .notReady }
        if raw.contains("\"bridge\":\"notReady\"") { return .notReady }
        do {
            return .ok(try JSONDecoder().decode(TrackSnapshot.self, from: data))
        } catch {
            return .failure("decode failed: \(error)")
        }
    }

    /// A look at which parts of the page are where the scripts expect
    /// (nil: couldn't ask the page).
    func probePage() async -> PageCheck.Report? {
        guard let raw = await eval(YTMusicJS.probe) else { return nil }
        return PageCheck.parse(raw)
    }

    // MARK: Commands

    func playPause() async { _ = await eval(YTMusicJS.playPause) }
    func next() async { _ = await eval(YTMusicJS.next) }
    func resume() async { _ = await eval(YTMusicJS.resume) }
    func previous(queueKey: String? = nil) async {
        // A single click on the preceding queue entry avoids rewinding
        // the same song. Fall back to the player bar if it isn't there.
        if let queueKey, await eval(YTMusicJS.clickQueueItem(key: queueKey)) == "1" { return }
        _ = await eval(YTMusicJS.previous)
    }
    func seek(to seconds: Double) async { _ = await eval(YTMusicJS.seek(to: seconds)) }

    /// Thumbs for the song playing, if it is still `videoId` ('' = any).
    /// False when YTM's button couldn't be clicked or the song moved on.
    func setLike(_ status: PlayerState.LikeStatus, videoId: String) async -> Bool {
        await eval(YTMusicJS.setLike(status.rawValue, videoId: videoId)) == "1"
    }

    /// Crate replay: play this exact video. Tries YTM's in-app router
    /// first (no page reload); falls back to loading the watch page.
    func play(videoId: String, playlistId: String? = nil, videoType: String? = nil) async {
        if let playlistId {
            _ = await eval(YTMusicJS.softPlay(videoId: videoId, playlistId: playlistId,
                                              videoType: videoType ?? "MUSIC_VIDEO_TYPE_ATV"))
        } else {
            _ = await eval(YTMusicJS.softPlay(videoId: videoId))
        }
        for _ in 0..<4 {
            try? await Task.sleep(for: .milliseconds(600))
            if await eval(YTMusicJS.currentVideoId) == videoId { return }
        }
        if let playlistId {
            _ = await eval(YTMusicJS.hardPlay(videoId: videoId, playlistId: playlistId))
        } else {
            _ = await eval(YTMusicJS.hardPlay(videoId: videoId))
        }
    }

    /// A mix or playlist from its start: YTM's router first, confirmed by
    /// the player's list ID; else the watch page for the list. Both must
    /// be validated already.
    func playList(playlistId: String, params: String?) async {
        _ = await eval(YTMusicJS.softPlayList(playlistId: playlistId, params: params))
        for _ in 0..<5 {
            try? await Task.sleep(for: .milliseconds(600))
            if let playing = await eval(YTMusicJS.currentPlaylistId),
               HomeFeed.sameList(playing, playlistId) { return }
        }
        _ = await eval(YTMusicJS.hardPlayList(playlistId: playlistId))
    }

    /// YouTube Music's Home feed, raw (nil: couldn't ask the page).
    func fetchHomeFeed() async -> [WallItem]? {
        guard let webView, webView.url != nil else { return nil }
        guard let raw = try? await webView.callAsyncJavaScript(
            YTMusicJS.homeFeed, arguments: [:], in: nil, contentWorld: .page) as? String,
              let json = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
              json["error"] == nil, let pages = json["pages"] as? [Any] else { return nil }
        let items = HomeFeed.parse(pages)
        return items.isEmpty ? nil : items
    }

    /// Find a song's exact video ID through YTM's search: open the results
    /// (in-app when possible) and read the matching result's watch link.
    /// Nothing is clicked, so a stale or odd page can't start the wrong song.
    func resolveVideoId(title: String, artist: String) async -> String? {
        await showSearch(query: "\(title) \(artist)")
        struct Hit: Decodable { var id: String; var matched: Bool }
        for attempt in 0..<12 {
            try? await Task.sleep(for: .milliseconds(700))
            guard let raw = await eval(YTMusicJS.searchResultVideoId(title: title)),
                  let hit = try? JSONDecoder().decode(Hit.self, from: Data(raw.utf8)),
                  !hit.id.isEmpty else { continue }
            // A title match is taken at once; the plain first result only
            // once the page has had time to render this search's results.
            if hit.matched || attempt >= 3 { return hit.id }
        }
        return nil
    }

    /// Deck search box: open YTM's search results for the user to pick
    /// from. In-app navigation keeps the current song playing; a full page
    /// load is the last resort.
    func showSearch(query: String) async {
        for script in [YTMusicJS.softSearch(query: query),
                       YTMusicJS.searchBoxSearch(query: query)] {
            guard await eval(script) == "1" else { continue }
            for _ in 0..<3 {
                try? await Task.sleep(for: .milliseconds(500))
                if await eval(YTMusicJS.isOnSearchPage) == "1" { return }
            }
        }
        _ = await eval(YTMusicJS.navigateToSearch(query: query))
    }

    // MARK: Queue

    struct QueueCopy: Decodable, Sendable {
        var name: String
        var items: [QueueItem]
    }

    struct LibraryAlbum: Decodable, Sendable {
        var title: String
        var kind: String
        var artist: String
        var browseId: String
        var thumb: String
    }

    struct Library: Decodable, Sendable {
        var signedIn: Bool?
        var items: [LibraryAlbum]?
        var error: String?
    }

    /// The albums saved in the listener's YouTube Music library; nil when
    /// the page couldn't be asked.
    func fetchLibraryAlbums() async -> Library? {
        guard let webView, webView.url != nil else { return nil }
        guard let raw = try? await webView.callAsyncJavaScript(
            YTMusicJS.libraryAlbums, arguments: [:], in: nil, contentWorld: .page) as? String
        else { return nil }
        return try? JSONDecoder().decode(Library.self, from: Data(raw.utf8))
    }

    /// Everything in Up next but autoplay's, for a mixtape.
    func fetchQueueCopy() async -> QueueCopy? {
        guard let raw = await eval(YTMusicJS.queueCopy) else { return nil }
        return try? JSONDecoder().decode(QueueCopy.self, from: Data(raw.utf8))
    }

    /// The "Up next" queue, or nil when it couldn't be read (keep the last).
    func fetchQueue() async -> QueueSnapshot? {
        guard let raw = await eval(YTMusicJS.queue) else { return nil }
        return try? JSONDecoder().decode(QueueSnapshot.self, from: Data(raw.utf8))
    }

    /// Play a song from the queue without disturbing the rest of it; a
    /// fresh play of the video is the last resort.
    func playQueueItem(key: String, videoId: String) async {
        if await clickInQueue(key: key, ids: videoId.isEmpty ? [] : [videoId]) { return }
        if PlayerController.isValidVideoId(videoId) {
            await play(videoId: videoId)
        }
    }

    /// Click a song in YTM's queue, else navigate with its own endpoint.
    /// False when neither brought it on (`ids`: what it may play as; none,
    /// and there's nothing to confirm it by).
    private func clickInQueue(key: String, ids: [String]) async -> Bool {
        for script in [YTMusicJS.clickQueueItem(key: key),
                       YTMusicJS.navigateToQueueItem(key: key)] {
            guard await eval(script) == "1" else { continue }
            if ids.isEmpty { return true }
            for _ in 0..<4 {
                try? await Task.sleep(for: .milliseconds(500))
                if let playing = await eval(YTMusicJS.currentVideoId), ids.contains(playing) { return true }
            }
        }
        return false
    }

    /// Every song of YTM's queue but autoplay's (none when it couldn't be
    /// read).
    func fetchPlaying() async -> [QueuedSong] {
        guard let raw = await eval(YTMusicJS.playing) else { return [] }
        return (try? JSONDecoder().decode([QueuedSong].self, from: Data(raw.utf8))) ?? []
    }

    /// Jump to one of those. False: it didn't take.
    func jump(to song: QueuedSong) async -> Bool {
        guard song.key.hasPrefix("@"), let number = Int(song.key.dropFirst()) else {
            return await clickInQueue(key: song.key, ids: song.ids)
        }
        guard await eval(YTMusicJS.jumpInQueue(to: number)) == "1" else { return false }
        // The queue itself says when it has moved on; the song may take
        // longer to load, and asking again would only start it over.
        for _ in 0..<20 where !Task.isCancelled {
            if await eval(YTMusicJS.isSelectedInQueue(number)) == "1" { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    /// YTM's own shuffle and repeat. False when its button couldn't be
    /// clicked.
    func setShuffle(_ mode: PlayerState.ShuffleMode) async -> Bool {
        await eval(YTMusicJS.setShuffle(mode.rawValue)) == "1"
    }

    /// After a shuffle press: whether YTM's new order is in its store yet.
    func shuffleAnswered() async -> ShuffleOrderWait.Answer {
        switch await eval(YTMusicJS.shuffleAnswered) {
        case "1": .answered
        case "0": .waiting
        default: .unwatched
        }
    }

    func setRepeat(_ mode: PlayerState.RepeatMode) async -> Bool {
        await eval(YTMusicJS.setRepeat(mode.rawValue)) == "1"
    }

    enum QueueEdit { case done, failed, unsupported }

    /// Move a queued song to sit right before another ('' = end of queue).
    func moveQueueItem(key: String, beforeKey: String) async -> QueueEdit {
        Self.queueEdit(await eval(YTMusicJS.moveQueueItem(key: key, beforeKey: beforeKey)))
    }

    func removeQueueItem(key: String) async -> QueueEdit {
        Self.queueEdit(await eval(YTMusicJS.removeQueueItem(key: key)))
    }

    private static func queueEdit(_ raw: String?) -> QueueEdit {
        switch raw {
        case "1": .done
        case "nostore": .unsupported
        default: .failed
        }
    }

    // MARK: Lyrics

    struct LyricsResult: Decodable, Sendable {
        var status: String // ok | none | loading | unavailable
        var lyrics: String?
        var source: String?
    }

    func fetchLyrics() async -> LyricsResult {
        guard await eval(YTMusicJS.openLyricsTab) == "1" else {
            return LyricsResult(status: "unavailable")
        }
        var result = LyricsResult(status: "loading")
        for _ in 0..<5 {
            try? await Task.sleep(for: .milliseconds(600))
            if let raw = await eval(YTMusicJS.readLyrics),
               let data = raw.data(using: .utf8),
               let parsed = try? JSONDecoder().decode(LyricsResult.self, from: data) {
                result = parsed
                if parsed.status != "loading" { break }
            }
        }
        _ = await eval(YTMusicJS.restoreTab)
        return result
    }
}
