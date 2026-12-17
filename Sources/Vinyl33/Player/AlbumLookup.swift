import Foundation
import Observation

/// One song on the back of a sleeve.
struct AlbumTrack: Equatable, Sendable {
    var title: String
    var duration: String
    /// nil for a track YouTube Music lists but can't play here.
    var videoId: String?
    /// "MUSIC_VIDEO_TYPE_ATV" (the song) or a music video's type: YTM has
    /// to be told which, or it may switch to playing the music videos.
    var videoType: String? = nil
    /// On a kept album: the music video YTM lists it by, when `videoId` is
    /// the song found in its place.
    var musicVideoId: String? = nil

    var ids: Set<String> { Set([videoId, musicVideoId].compactMap { $0 }) }
}

/// The album a song belongs to, as printed on the back of its sleeve.
struct Album: Equatable, Sendable {
    var id: String
    var title: String
    var artist: String
    /// "Album", "1977", "11 songs", "40 minutes" — in YTM's own order.
    var meta: [String]
    var tracks: [AlbumTrack]
    /// The album's own cover (as the page gives it: upgrade before use).
    var cover: String? = nil
    /// Its play-in-order list ("OLAK5uy_…"): YTM plays the album from it.
    var playlistId: String? = nil

    /// YTM's own list plays its songs. Not when it lists any by a music
    /// video (those would play instead): its songs are then put on by hand.
    var listPlaysSongs: Bool {
        playlistId != nil && !tracks.contains { $0.musicVideoId != nil || AlbumLookup.isMusicVideo($0.videoType) }
    }

    /// Where a song sits in the tracklist: by video, else by its title
    /// (the album's copy of a song can be a different upload of it — YTM
    /// even lists live videos as album tracks). A title match also needs
    /// the artist to agree, so a cover version doesn't land on this album.
    func trackIndex(videoId: String?, title: String, artist: String? = nil) -> Int? {
        if let videoId, let index = tracks.firstIndex(where: { $0.videoId == videoId }) {
            return index
        }
        let wanted = Self.plainTitle(title)
        guard !wanted.isEmpty else { return nil }
        if let artist {
            let mine = self.artist.lowercased(), theirs = artist.lowercased()
            guard !theirs.isEmpty, mine.contains(theirs) || theirs.contains(mine) else { return nil }
        }
        return tracks.firstIndex { Self.plainTitle($0.title) == wanted }
    }

    /// The same title, allowing for one side's extra name before a dash
    /// ("不要救我 - Burn Me Down" is "Burn Me Down").
    static func sameTitle(_ a: String, _ b: String) -> Bool {
        let a = plainTitle(a), b = plainTitle(b)
        guard !a.isEmpty, !b.isEmpty else { return false }
        if a == b { return true }
        func tail(_ s: String) -> String {
            s.components(separatedBy: " - ").last?.trimmingCharacters(in: .whitespaces) ?? s
        }
        return tail(a) == b || tail(b) == a
    }

    /// "Dreams (2004 Remaster)" → "dreams", for matching.
    static func plainTitle(_ title: String) -> String {
        title.replacingOccurrences(of: #"\s*[\(\[].*$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
            .lowercased()
    }
}

/// Song → album → tracklist, from YouTube Music's own web API (the same
/// anonymous calls music.youtube.com makes; no sign-in, no cookies). The
/// only thing sent is the video ID, then the album's ID.
enum AlbumLookup {
    enum LookupError: Error { case network, badResponse }

    /// The album's browse ID ("MPREb_…") for a song; nil when the song has
    /// none (a music video, an upload, a single with no album).
    static func albumId(forVideoId videoId: String) async throws -> String? {
        let json = try await post("next", ["videoId": videoId, "isAudioOnly": true])
        return parseAlbumId(json, videoId: videoId)
    }

    /// The album's header and tracklist; nil if the page has no header.
    static func album(browseId: String) async throws -> Album? {
        let json = try await post("browse", ["browseId": browseId])
        return parseAlbum(json, browseId: browseId)
    }

    /// One row of YTM's search results.
    struct SearchHit: Equatable, Sendable {
        /// "Song", "Video", "Album", "Single", "EP", "Artist"…
        var kind: String
        var title: String
        /// The row's second line: "Song • Vash Hsu • 1.7M plays".
        var byline: String
        var videoId: String?
        var videoType: String?
        var browseId: String?
    }

    static func search(_ query: String) async throws -> [SearchHit] {
        parseSearch(try await post("search", ["query": query]))
    }

    static func isMusicVideo(_ videoType: String?) -> Bool {
        guard let videoType else { return false }
        return videoType.hasPrefix("MUSIC_VIDEO_TYPE_") && videoType != "MUSIC_VIDEO_TYPE_ATV"
    }

    /// Two credits for the same artist: one holds the other ("徐暐翔Vash
    /// Hsu" is the channel behind "Vash Hsu"'s songs).
    static func sameArtist(_ a: String, _ b: String) -> Bool {
        let a = a.lowercased(), b = b.lowercased()
        guard !a.isEmpty, !b.isEmpty else { return false }
        if a == b { return true }
        // Short names sit inside too many others ("Ye" in "Kanye").
        guard min(a.count, b.count) >= 3 else { return false }
        return a.contains(b) || b.contains(a)
    }

    /// A search row's byline ("Album • Vash Hsu • 2026") credits this artist.
    static func credits(_ byline: String, _ artist: String) -> Bool {
        byline.components(separatedBy: "•").contains {
            sameArtist($0.trimmingCharacters(in: .whitespaces), artist)
        }
    }

    /// The song upload (YTM's "Song", not its music video) of a track, by
    /// search; nil when there's none to be sure of.
    static func songVersion(title: String, artist: String) async -> String? {
        let wanted = Album.plainTitle(title)
        guard !wanted.isEmpty,
              let hits = try? await search(title + " " + artist) else { return nil }
        return hits.first {
            $0.videoType == "MUSIC_VIDEO_TYPE_ATV" && $0.videoId != nil
                && Album.sameTitle($0.title, title) && credits($0.byline, artist)
        }?.videoId
    }

    /// The artist's full album (or EP) with this song on it, for a song YTM
    /// files only under its single (or a music video, filed nowhere).
    static func fullAlbum(holding title: String, artist: String) async -> Album? {
        guard !Album.plainTitle(title).isEmpty,
              let hits = try? await search(title + " " + artist) else { return nil }
        let albums = hits.filter {
            ($0.kind == "Album" || $0.kind == "EP") && $0.browseId != nil && credits($0.byline, artist)
        }
        for hit in albums.prefix(2) {
            if let album = try? await self.album(browseId: hit.browseId!),
               album.trackIndex(videoId: nil, title: title, artist: artist) != nil {
                return album
            }
        }
        return nil
    }

    private static func post(_ endpoint: String, _ fields: [String: Any]) async throws -> Any {
        guard let url = URL(string: "https://music.youtube.com/youtubei/v1/\(endpoint)?prettyPrint=false")
        else { throw LookupError.badResponse }
        var body = fields
        body["context"] = ["client": ["clientName": "WEB_REMIX",
                                      "clientVersion": "1.20241211.01.00",
                                      "hl": "en"]]
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 8
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("https://music.youtube.com", forHTTPHeaderField: "Origin")
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw LookupError.network
        }
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) else {
            throw LookupError.badResponse
        }
        return json
    }

    // MARK: Parsing (YTM's nesting drifts, so search rather than walk paths)

    static func parseSearch(_ json: Any) -> [SearchHit] {
        topResult(json).map { [$0] + rows(json) } ?? rows(json)
    }

    /// The "Top result" card: often the song itself ("Song • ITZY • 3:12").
    private static func topResult(_ json: Any) -> SearchHit? {
        guard let card = collect("musicCardShelfRenderer", in: json).first,
              let run = ((card["title"] as? [String: Any])?["runs"] as? [Any])?.first as? [String: Any]
        else { return nil }
        let title = run["text"] as? String ?? ""
        guard !title.isEmpty else { return nil }
        let endpoint = run["navigationEndpoint"] as? [String: Any] ?? [:]
        let watch = endpoint["watchEndpoint"] as? [String: Any]
        let browse = endpoint["browseEndpoint"] as? [String: Any]
        let subtitle = card["subtitle"]
        let kind = (((subtitle as? [String: Any])?["runs"] as? [Any])?.first as? [String: Any])?["text"] as? String
        return SearchHit(kind: kind ?? "", title: title, byline: runsText(subtitle),
                         videoId: watch?["videoId"] as? String,
                         videoType: watch.flatMap { firstString(in: $0) { $0.hasPrefix("MUSIC_VIDEO_TYPE_") } },
                         browseId: (browse?["browseId"] as? String).flatMap { $0.hasPrefix("MPREb_") ? $0 : nil })
    }

    private static func rows(_ json: Any) -> [SearchHit] {
        collect("musicResponsiveListItemRenderer", in: json).compactMap { item in
            let columns = (item["flexColumns"] as? [Any] ?? []).compactMap {
                (($0 as? [String: Any])?["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"]
            }
            guard let first = columns.first else { return nil }
            let title = runsText(first)
            guard !title.isEmpty else { return nil }
            let runs = columns.count > 1
                ? ((columns[1] as? [String: Any])?["runs"] as? [Any] ?? []) : []
            let kind = ((runs.first as? [String: Any])?["text"] as? String) ?? ""
            let videoId = (item["playlistItemData"] as? [String: Any])?["videoId"] as? String
                ?? firstWatchVideoId(in: item)
            return SearchHit(kind: kind, title: title,
                             byline: columns.count > 1 ? runsText(columns[1]) : "",
                             videoId: videoId,
                             videoType: firstString(in: item) { $0.hasPrefix("MUSIC_VIDEO_TYPE_") },
                             browseId: firstString(in: item) { $0.hasPrefix("MPREb_") })
        }
    }

    private static func firstWatchVideoId(in item: [String: Any]) -> String? {
        collect("watchEndpoint", in: item).compactMap { $0["videoId"] as? String }.first
    }

    /// The album linked from this song's own entry in the up-next panel —
    /// never from a neighbouring song's.
    static func parseAlbumId(_ json: Any, videoId: String) -> String? {
        let renderers = collect("playlistPanelVideoRenderer", in: json)
        guard let song = renderers.first(where: { $0["videoId"] as? String == videoId })
        else { return nil }
        // Prefer the byline link YTM marks as an album page…
        for endpoint in collect("browseEndpoint", in: song) {
            let configs = endpoint["browseEndpointContextSupportedConfigs"] as? [String: Any]
            let music = configs?["browseEndpointContextMusicConfig"] as? [String: Any]
            let type = music?["pageType"] as? String
            if type == "MUSIC_PAGE_TYPE_ALBUM", let id = endpoint["browseId"] as? String,
               id.hasPrefix("MPREb_") {
                return id
            }
        }
        // …else any album ID under this song's renderer.
        return firstString(in: song) { $0.hasPrefix("MPREb_") }
    }

    static func parseAlbum(_ json: Any, browseId: String) -> Album? {
        guard let header = collect("musicResponsiveHeaderRenderer", in: json).first else { return nil }
        let title = runsText(header["title"])
        guard !title.isEmpty else { return nil }
        let parts = { (key: String) in
            runsText(header[key]).components(separatedBy: "•")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        }
        let subtitle = parts("subtitle")         // Album • 1977
        let second = parts("secondSubtitle")     // 11 songs • 40 minutes
        var artist = runsText(header["straplineTextOne"])
        if artist.isEmpty, subtitle.count > 2 { artist = subtitle[1] } // older layout

        let tracks = collect("musicResponsiveListItemRenderer", in: json).compactMap { item -> AlbumTrack? in
            let flex = (item["flexColumns"] as? [Any])?.first as? [String: Any]
            let flexText = (flex?["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"]
            let name = runsText(flexText)
            guard !name.isEmpty else { return nil }
            let fixed = (item["fixedColumns"] as? [Any])?.first as? [String: Any]
            let fixedText = (fixed?["musicResponsiveListItemFixedColumnRenderer"] as? [String: Any])?["text"]
            let videoId = (item["playlistItemData"] as? [String: Any])?["videoId"] as? String
            let videoType = firstString(in: item) { $0.hasPrefix("MUSIC_VIDEO_TYPE_") }
            return AlbumTrack(title: name, duration: runsText(fixedText), videoId: videoId,
                              videoType: videoType)
        }
        // The header's own "thumbnail" is the cover; its other image
        // ("straplineThumbnail") is the artist's face, so search only there.
        let isImage = { (url: String) in url.hasPrefix("https://lh3.googleusercontent.com/") }
        let cover = header["thumbnail"].flatMap { firstString(in: $0, where: isImage) }
            ?? firstString(in: header.filter { $0.key != "straplineThumbnail" }, where: isImage)
        let playlistId = firstString(in: json) { $0.hasPrefix("OLAK5uy_") }
        return Album(id: browseId, title: title, artist: artist,
                     meta: [subtitle.first, subtitle.count > 1 ? subtitle.last : nil].compactMap { $0 } + second,
                     tracks: tracks,
                     cover: cover,
                     playlistId: playlistId)
    }

    private static func runsText(_ node: Any?) -> String {
        guard let runs = (node as? [String: Any])?["runs"] as? [Any] else { return "" }
        return runs.compactMap { ($0 as? [String: Any])?["text"] as? String }.joined()
    }

    /// Every object stored under `key`, anywhere below `node`, in order.
    private static func collect(_ key: String, in node: Any) -> [[String: Any]] {
        var found: [[String: Any]] = []
        func walk(_ node: Any) {
            if let dict = node as? [String: Any] {
                if let hit = dict[key] as? [String: Any] { found.append(hit) }
                for value in dict.values { walk(value) }
            } else if let array = node as? [Any] {
                array.forEach(walk)
            }
        }
        walk(node)
        return found
    }

    private static func firstString(in node: Any, where match: (String) -> Bool) -> String? {
        if let string = node as? String { return match(string) ? string : nil }
        if let array = node as? [Any] {
            for value in array { if let hit = firstString(in: value, where: match) { return hit } }
        }
        if let dict = node as? [String: Any] {
            // Sorted keys: dictionary order is random, the answer shouldn't be.
            for key in dict.keys.sorted() {
                if let hit = firstString(in: dict[key]!, where: match) { return hit }
            }
        }
        return nil
    }
}

/// What the back of the deck's sleeve shows, for the song playing now.
/// Looked up only once someone turns the sleeve over; both steps cached.
@MainActor
@Observable
final class AlbumBackModel {
    enum Status: Equatable {
        case idle, loading, loaded(Album), noAlbum, failed
    }

    private(set) var status: Status = .idle
    /// The song `status` belongs to.
    private(set) var videoId: String?
    /// The album last shown. Playing on through it (its tracklist, Up
    /// next, the album page) keeps it on the back, without asking again —
    /// some album tracks don't name their album when asked on their own.
    private(set) var lastAlbum: Album?

    /// videoId → album ID (nil: the song has no album).
    @ObservationIgnored private var albumIds: [String: String?] = [:]
    @ObservationIgnored private var albums: [String: Album] = [:]
    @ObservationIgnored private var task: Task<Void, Never>?

    /// Show this song's album (nil: the song isn't known yet).
    func load(videoId: String?, title: String, artist: String) {
        guard videoId != self.videoId || status == .failed || status == .idle else { return }
        task?.cancel() // a lookup for the previous song is no use now
        self.videoId = videoId
        guard let videoId, PlayerController.isValidVideoId(videoId) else {
            status = .idle
            return
        }
        if let album = lastAlbum, album.trackIndex(videoId: videoId, title: title, artist: artist) != nil {
            albumIds[videoId] = .some(album.id)
            status = .loaded(album)
            return
        }
        if let cached = albumIds[videoId] {
            if let albumId = cached, let album = albums[albumId] {
                lastAlbum = album
                status = .loaded(album)
                return
            }
            if cached == nil { status = .noAlbum; return }
        }
        status = .loading
        task = Task { [weak self] in
            let result: Status
            do {
                let albumId: String?
                if let cached = self?.albumIds[videoId] {
                    albumId = cached
                } else {
                    albumId = try await AlbumLookup.albumId(forVideoId: videoId)
                    self?.albumIds[videoId] = .some(albumId)
                }
                var found: Album?
                if let albumId {
                    found = try await AlbumLookup.album(browseId: albumId)
                    if found == nil { throw AlbumLookup.LookupError.badResponse }
                }
                // Filed only under its single, or (a music video) nowhere:
                // the artist's album with it on, if there is one.
                if found.map({ $0.meta.first == "Single" }) ?? true,
                   let full = await AlbumLookup.fullAlbum(holding: title, artist: artist) {
                    found = full
                    self?.albumIds[videoId] = .some(full.id)
                }
                if let found {
                    self?.albums[found.id] = found
                    result = .loaded(found)
                } else {
                    result = .noAlbum
                }
            } catch {
                result = .failed // not cached: the next flip tries again
            }
            guard let self, !Task.isCancelled, self.videoId == videoId else { return }
            if case .loaded(let album) = result { self.lastAlbum = album }
            self.status = result
        }
    }

    /// Snapshot/debug: what this song's back says, without the network.
    func preset(_ album: Album?, for videoId: String) {
        albumIds[videoId] = .some(album?.id)
        if let album { albums[album.id] = album }
    }
}
