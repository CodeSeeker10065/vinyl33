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
    /// then recently played; each record once.
    static func merge(home: [WallItem]?, library: [ShelfRecord], recents: [HistoryEntry],
                      limit: Int = 90) -> [WallItem] {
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
        var seenIds = Set<String>(), seenSongs = Set<String>(), out: [WallItem] = []
        for item in list where !item.artworkURL.isEmpty {
            let songKey = item.kind == .song ? WallItem.songKey(item.title, item.subtitle) : nil
            if seenIds.contains(item.id) { continue }
            if let songKey, seenSongs.contains(songKey) { continue }
            seenIds.insert(item.id)
            if let songKey { seenSongs.insert(songKey) }
            out.append(item)
            if out.count >= limit { break }
        }
        return out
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
