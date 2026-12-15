import Foundation

/// Reads YouTube Music's Home feed into wall items. Shelf titles are
/// localised ("Quick picks", "Mixed for you" …), so items are told apart
/// by their IDs alone: a video is a song, "MPREb_" an album, a list ID a
/// mix or playlist; artists, podcasts and the rest are left out.
@MainActor
enum HomeFeed {
    static func parse(_ json: Any) -> [WallItem] {
        var items: [WallItem] = []
        var seen = Set<String>()
        func add(_ item: WallItem?) {
            guard let item, !seen.contains(item.id) else { return }
            seen.insert(item.id)
            items.append(item)
        }
        func walk(_ node: Any) {
            if let dict = node as? [String: Any] {
                if let two = dict["musicTwoRowItemRenderer"] as? [String: Any] {
                    add(twoRow(two))
                } else if let row = dict["musicResponsiveListItemRenderer"] as? [String: Any] {
                    add(listRow(row))
                } else {
                    for value in dict.values { walk(value) }
                }
            } else if let array = node as? [Any] {
                for value in array { walk(value) }
            }
        }
        walk(json)
        return items
    }

    /// The same list, whether or not it carries the "VL" browse prefix.
    static func sameList(_ a: String, _ b: String) -> Bool {
        func plain(_ id: String) -> String { id.hasPrefix("VL") ? String(id.dropFirst(2)) : id }
        return !a.isEmpty && plain(a) == plain(b)
    }

    // MARK: Items

    /// A card: an album, a mix or playlist, or a song (video).
    private static func twoRow(_ t: [String: Any]) -> WallItem? {
        let title = text(t["title"])
        let cover = thumbnail(t["thumbnailRenderer"])
        guard !title.isEmpty, !cover.isEmpty else { return nil }
        let nav = t["navigationEndpoint"] as? [String: Any]
        let play = playEndpoint(t["thumbnailOverlay"])
        let browseId = (nav?["browseEndpoint"] as? [String: Any])?["browseId"] as? String
        let listPlay = play?["watchPlaylistEndpoint"] as? [String: Any]
        let subtitle = byline(t["subtitle"])

        if let browseId, WallItem.isAlbumId(browseId) {
            return WallItem(kind: .album, title: title, subtitle: subtitle.artist, artworkURL: cover,
                            playlistId: validList(listPlay?["playlistId"]), browseId: browseId)
        }
        if let browseId, browseId.hasPrefix("VL") || browseId.hasPrefix("RD") || browseId.hasPrefix("PL") {
            let id = validList(listPlay?["playlistId"]) ?? validList(String(browseId.dropFirst(browseId.hasPrefix("VL") ? 2 : 0)))
            guard let id else { return nil }
            return WallItem(kind: .playlist, title: title, subtitle: subtitle.text, artworkURL: cover,
                            playlistId: id, playParams: validParams(listPlay?["params"]))
        }
        if browseId == nil, let watch = (nav?["watchEndpoint"] as? [String: Any]) ?? (play?["watchEndpoint"] as? [String: Any]),
           let videoId = validVideo(watch["videoId"]) {
            return WallItem(kind: .song, title: title, subtitle: subtitle.artist, artworkURL: cover,
                            videoId: videoId, videoType: videoType(watch))
        }
        if browseId == nil, let id = validList(listPlay?["playlistId"]) {
            return WallItem(kind: .playlist, title: title, subtitle: subtitle.text, artworkURL: cover,
                            playlistId: id, playParams: validParams(listPlay?["params"]))
        }
        return nil // an artist ("UC…"), a podcast, a mood…
    }

    /// A row (quick picks): normally a song; sometimes an album or list.
    private static func listRow(_ r: [String: Any]) -> WallItem? {
        let columns = (r["flexColumns"] as? [Any] ?? []).compactMap {
            (($0 as? [String: Any])?["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"]
        }
        let title = columns.first.map(text) ?? ""
        let subtitle = columns.count > 1 ? byline(columns[1]) : (text: "", artist: "")
        let cover = thumbnail(r["thumbnail"])
        guard !title.isEmpty, !cover.isEmpty else { return nil }

        let play = playEndpoint(r["overlay"])
        var watch = play?["watchEndpoint"] as? [String: Any]
        if watch == nil, let first = columns.first as? [String: Any],
           let run = (first["runs"] as? [Any])?.first as? [String: Any] {
            watch = (run["navigationEndpoint"] as? [String: Any])?["watchEndpoint"] as? [String: Any]
        }
        let videoId = validVideo(((r["playlistItemData"] as? [String: Any])?["videoId"]))
            ?? validVideo(watch?["videoId"])
        if let videoId {
            return WallItem(kind: .song, title: title, subtitle: subtitle.artist, artworkURL: cover,
                            videoId: videoId, videoType: watch.flatMap(videoType))
        }
        let browseId = ((r["navigationEndpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any])?["browseId"] as? String
        if let browseId, WallItem.isAlbumId(browseId) {
            return WallItem(kind: .album, title: title, subtitle: subtitle.artist, artworkURL: cover,
                            browseId: browseId)
        }
        let listPlay = play?["watchPlaylistEndpoint"] as? [String: Any]
        if let id = validList(listPlay?["playlistId"])
            ?? browseId.flatMap({ $0.hasPrefix("VL") ? validList(String($0.dropFirst(2))) : nil }) {
            return WallItem(kind: .playlist, title: title, subtitle: subtitle.text, artworkURL: cover,
                            playlistId: id, playParams: validParams(listPlay?["params"]))
        }
        return nil
    }

    // MARK: Pieces (YTM's nesting drifts, so each is looked up loosely)

    private static func text(_ node: Any?) -> String {
        guard let runs = (node as? [String: Any])?["runs"] as? [Any] else { return "" }
        return runs.compactMap { ($0 as? [String: Any])?["text"] as? String }.joined()
            .trimmingCharacters(in: .whitespaces)
    }

    /// The whole byline, and its artist: the runs linking to artists, else
    /// the part after the type ("Album • Artist • 2019" → "Artist").
    private static func byline(_ node: Any?) -> (text: String, artist: String) {
        let full = text(node)
        let runs = ((node as? [String: Any])?["runs"] as? [Any] ?? []).compactMap { $0 as? [String: Any] }
        let linked = runs.filter {
            let id = (($0["navigationEndpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any])?["browseId"] as? String
            return id?.hasPrefix("UC") == true
        }.compactMap { $0["text"] as? String }
        if !linked.isEmpty { return (full, linked.joined(separator: ", ")) }
        let parts = full.components(separatedBy: "•").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let types: Set<String> = ["album", "single", "ep", "song", "video", "playlist"]
        if parts.count > 1, types.contains(parts[0].lowercased()) { return (full, parts[1]) }
        return (full, parts.first ?? "")
    }

    /// The largest thumbnail, upgraded to the deck's 544 px.
    private static func thumbnail(_ node: Any?) -> String {
        guard let renderer = (node as? [String: Any])?["musicThumbnailRenderer"] as? [String: Any],
              let thumbs = (renderer["thumbnail"] as? [String: Any])?["thumbnails"] as? [Any],
              let url = (thumbs.last as? [String: Any])?["url"] as? String,
              url.hasPrefix("https://") else { return "" }
        return PlayerController.upgradedArtworkURL(url)
    }

    /// The play button's own endpoint, as YTM's Home sends it.
    private static func playEndpoint(_ overlay: Any?) -> [String: Any]? {
        let content = ((overlay as? [String: Any])?["musicItemThumbnailOverlayRenderer"] as? [String: Any])?["content"] as? [String: Any]
        return (content?["musicPlayButtonRenderer"] as? [String: Any])?["playNavigationEndpoint"] as? [String: Any]
    }

    private static func videoType(_ watch: [String: Any]) -> String? {
        let config = (watch["watchEndpointMusicSupportedConfigs"] as? [String: Any])?["watchEndpointMusicConfig"] as? [String: Any]
        return (config?["musicVideoType"] as? String).flatMap { PlayerController.isValidVideoType($0) ? $0 : nil }
    }

    private static func validVideo(_ value: Any?) -> String? {
        (value as? String).flatMap { PlayerController.isValidVideoId($0) ? $0 : nil }
    }

    private static func validList(_ value: Any?) -> String? {
        (value as? String).flatMap { PlayerController.isValidListId($0) ? $0 : nil }
    }

    private static func validParams(_ value: Any?) -> String? {
        (value as? String).flatMap { WallItem.isValidParams($0) ? $0 : nil }
    }
}
