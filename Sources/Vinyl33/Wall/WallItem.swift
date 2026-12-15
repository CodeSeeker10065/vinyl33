import Foundation

/// One cover on the album wall: a song, an album or a list (a mix or a
/// playlist), with what it takes to play it.
struct WallItem: Equatable, Identifiable, Sendable {
    enum Kind: String, Sendable {
        case song, album, playlist
    }

    var kind: Kind
    var title: String
    /// The artist(s), or a list's byline.
    var subtitle: String
    /// Large cover art (already upgraded).
    var artworkURL: String
    var videoId: String? = nil
    /// A song's YTM video type ("MUSIC_VIDEO_TYPE_ATV" …).
    var videoType: String? = nil
    /// A list's ID, or an album's play-in-order list.
    var playlistId: String? = nil
    /// YTM's own play parameters for a list (as its Home play button sends).
    var playParams: String? = nil
    /// An album's browse ID ("MPREb_…").
    var browseId: String? = nil

    var id: String {
        switch kind {
        case .song: "song:" + (videoId ?? Self.songKey(title, subtitle))
        case .album: "album:" + (browseId ?? Self.songKey(title, subtitle))
        case .playlist: "list:" + (playlistId ?? title)
        }
    }

    static func songKey(_ title: String, _ artist: String) -> String {
        (title + "|" + artist).lowercased()
    }

    /// The same song however a source spells it: "Song (feat. B)" by
    /// "A, B" from Home and "Song" by "A & B" from the player are one.
    static func looseSongKey(_ title: String, _ artist: String) -> String {
        let name = loose(title)
        // A title that's all brackets ("(Intro)") keeps them.
        return (name.isEmpty ? title.lowercased() : name) + "|" + loose(primaryArtist(artist))
    }

    /// The same picture at any size: YTM's image hosts differ only in the
    /// size suffix ("=w544-h544-l90-rj"), and video stills in the file name.
    static func coverKey(_ url: String) -> String? {
        guard !url.isEmpty, let parts = URLComponents(string: url), let host = parts.host?.lowercased() else { return nil }
        if host.hasSuffix("ytimg.com") {
            // i.ytimg.com/vi/<videoId>/hqdefault.jpg, /vi_webp/…, sddefault …
            let path = parts.path.split(separator: "/")
            if path.count >= 2, path[0].hasPrefix("vi") { return "still:" + path[1] }
        }
        if host.hasSuffix("googleusercontent.com") || host.hasSuffix("ggpht.com") {
            let path = parts.path
            let base = path.split(separator: "=", maxSplits: 1).first.map(String.init) ?? path
            return "art:" + base
        }
        return "url:" + host + parts.path
    }

    /// Lowercased, accents folded, bracketed extras ("(feat. B)",
    /// "[Official Video]") and " - Remastered 2011" tails dropped, then
    /// letters and digits only.
    static func loose(_ text: String) -> String {
        var s = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        s = s.replacingOccurrences(of: #"[\(\[][^\)\]]*[\)\]]"#, with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\s[-–—]\s.*$"#, with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\s(feat\.?|ft\.?|featuring)\s.*$"#, with: " ", options: .regularExpression)
        let kept = s.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(kept).split(separator: " ").joined(separator: " ")
    }

    /// The first artist of "A, B", "A & B", "A x B", "A feat. B", "A and B".
    static func primaryArtist(_ artist: String) -> String {
        let s = artist.folding(options: [.caseInsensitive], locale: nil)
        let pattern = #"\s*(,|&|\+|/|\s(x|×|and|with|feat\.?|ft\.?|featuring)\s).*$"#
        return s.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
    }

    static func isAlbumId(_ id: String) -> Bool {
        id.range(of: #"^MPREb_[A-Za-z0-9_-]{4,60}$"#, options: .regularExpression) != nil
    }

    /// Spliced into a page script, so only plain tokens ("wAEB", "ggMEgAKPAw%3D%3D").
    static func isValidParams(_ params: String) -> Bool {
        params.range(of: #"^[A-Za-z0-9_%=-]{1,80}$"#, options: .regularExpression) != nil
    }
}

// MARK: - Click routing

/// What a click on a cover does.
enum WallAction: Equatable {
    /// Its exact video, or (nil) found through search, as the crate does.
    case song(videoId: String?, title: String, artist: String)
    /// Looked up (AlbumLookup), then played as the shelf plays an album.
    case album(browseId: String, playlistId: String?)
    /// From its start, through YTM's router.
    case playlist(playlistId: String, params: String?)
    /// Nothing safe to play.
    case none
}

enum WallRoute {
    @MainActor
    static func action(for item: WallItem) -> WallAction {
        switch item.kind {
        case .song:
            if let id = item.videoId {
                return PlayerController.isValidVideoId(id)
                    ? .song(videoId: id, title: item.title, artist: item.subtitle) : .none
            }
            return item.title.isEmpty ? .none : .song(videoId: nil, title: item.title, artist: item.subtitle)
        case .album:
            guard let id = item.browseId, WallItem.isAlbumId(id) else { return .none }
            return .album(browseId: id, playlistId: item.playlistId.flatMap {
                PlayerController.isValidListId($0) ? $0 : nil
            })
        case .playlist:
            guard let id = item.playlistId, PlayerController.isValidListId(id) else { return .none }
            return .playlist(playlistId: id, params: item.playParams.flatMap {
                WallItem.isValidParams($0) ? $0 : nil
            })
        }
    }
}

// MARK: - What the wall shows

enum AlbumWallContent {
    /// Home suggestions first (or, when they failed, the library's albums),
    /// then recently played; each record once, and none that's the centre
    /// sleeve. Once means: not the same ID, not the same song however it's
    /// spelled or whichever video it is (music video or audio track), and
    /// not the same cover picture (a song and its album).
    static func merge(home: [WallItem]?, library: [ShelfRecord], recents: [HistoryEntry],
                      excluding centre: WallItem? = nil, limit: Int = 150) -> [WallItem] {
        var list: [WallItem] = []
        if let home, !home.isEmpty {
            list = home
        } else {
            list = library.compactMap { record in
                guard record.kind == .album, let id = record.collectionId else { return nil }
                return WallItem(kind: .album, title: record.title, subtitle: record.artist,
                                artworkURL: record.artworkURL, playlistId: record.playlistId, browseId: id)
            }
        }
        list += recents.map {
            WallItem(kind: .song, title: $0.title, subtitle: $0.artist, artworkURL: $0.artworkURL,
                     videoId: $0.videoId)
        }
        var seen = Set<String>(), out: [WallItem] = []
        if let centre { seen.formUnion(keys(centre)) }
        for item in list where !item.artworkURL.isEmpty {
            let keys = keys(item)
            guard seen.isDisjoint(with: keys) else { continue }
            seen.formUnion(keys)
            out.append(item)
            if out.count >= limit { break }
        }
        return out
    }

    /// Everything that makes two covers the same record.
    static func keys(_ item: WallItem) -> Set<String> {
        var keys: Set<String> = [item.id]
        if item.kind == .song {
            if let videoId = item.videoId { keys.insert("song:" + videoId) }
            keys.insert("loose:" + WallItem.looseSongKey(item.title, item.subtitle))
        }
        if let cover = WallItem.coverKey(item.artworkURL) { keys.insert(cover) }
        return keys
    }
}

/// Home suggestions are kept this long, then fetched again on the next show.
struct WallSuggestionCache {
    static let lifetime: TimeInterval = 30 * 60
    var items: [WallItem] = []
    var fetchedAt: Date?

    func isStale(at now: Date) -> Bool {
        guard let fetchedAt else { return true }
        return now.timeIntervalSince(fetchedAt) >= Self.lifetime
    }
}

// MARK: - When the wall comes up

enum AlbumWallIdle {
    /// pausedSince after a poll: kept while nothing plays, cleared by playing.
    static func pausedSince(previous: Date?, isPlaying: Bool, now: Date) -> Date? {
        isPlaying ? nil : (previous ?? now)
    }

    /// Full window only, nothing playing for `delay`, and no mouse or key
    /// input for `delay`.
    static func shouldShow(fullWindow: Bool, isPlaying: Bool, pausedSince: Date?,
                           inputIdle: TimeInterval, now: Date,
                           delay: TimeInterval = Settings.albumWallIdleDelay) -> Bool {
        guard fullWindow, !isPlaying, let pausedSince else { return false }
        return now.timeIntervalSince(pausedSince) >= delay && inputIdle >= delay
    }

    /// How far ahead suggestions are fetched: half the wait, at most a
    /// minute (so a short pause to answer the door fetches nothing).
    static func prefetchLead(delay: TimeInterval) -> TimeInterval { min(60, delay / 2) }

    /// Fetch suggestions a little ahead, so they're ready when it shows.
    static func shouldPrefetch(isPlaying: Bool, pausedSince: Date?, now: Date,
                               delay: TimeInterval = Settings.albumWallIdleDelay) -> Bool {
        guard !isPlaying, let pausedSince else { return false }
        return now.timeIntervalSince(pausedSince) >= delay - prefetchLead(delay: delay)
    }
}
