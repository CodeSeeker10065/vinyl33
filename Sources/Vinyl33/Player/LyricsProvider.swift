import Foundation

struct LyricLine: Equatable, Sendable {
    let time: TimeInterval
    let text: String
}

/// The song whose lyrics are wanted, with the player's own length for it.
struct LyricsSong: Equatable, Sendable {
    let title: String
    let artist: String
    let length: TimeInterval
}

/// LRCLIB lookup (https://lrclib.net) — free community lyrics API, no key.
/// The only data sent is track title, artist, and length; one lookup per
/// song (the exact one, then a search if that has no timed lines), and only
/// while something shows lyrics and Synced Lyrics is on (see LyricsFinder).
enum LyricsProvider {
    /// The off switch, in the menu bar and on the small players' menu.
    static let menuTitle = "Synced Lyrics (LRCLIB)"
    static let menuHelp = "Lyrics that follow the song. Sends its title, artist and length to lrclib.net, once per song. Off: nothing is sent."

    struct Hit: Equatable, Sendable {
        let lines: [LyricLine] // empty when only plain lyrics exist
        let plain: String?
    }

    enum Answer: Equatable, Sendable {
        case found(Hit)
        /// Asked, and it has nothing for this recording.
        case nothing
        /// Couldn't be asked (offline, slow, down): worth asking another time.
        case failed
    }

    struct Record: Decodable, Sendable {
        var trackName: String?
        var artistName: String?
        var duration: Double?
        var syncedLyrics: String?
        var plainLyrics: String?
    }

    /// A URL's body and status; nil when it can't be reached.
    typealias Transport = @Sendable (URL) async -> (body: Data, status: Int)?

    /// How far a recording's length may be off the player's and still be it.
    static let lengthTolerance: TimeInterval = 3

    static func fetch(_ song: LyricsSong, over transport: Transport = live) async -> Answer {
        guard song.length > 0, let exact = url("get", [
            "artist_name": song.artist, "track_name": song.title,
            "duration": String(Int(song.length.rounded())),
        ]) else { return .nothing }
        var records: [Record] = []
        switch await get(exact, as: Record.self, over: transport) {
        case .failed: return .failed
        case .nothing: break
        case .got(let record):
            records = [record]
            if let hit = best(of: records, for: song), !hit.lines.isEmpty { return .found(hit) }
        }

        // No timed lines under that exact name and length: look through the
        // song's other entries.
        guard let search = url("search", [
            "artist_name": SongMatch.mainArtist(song.artist), "track_name": SongMatch.searchTitle(song.title),
        ]) else { return .nothing }
        switch await get(search, as: [Record].self, over: transport) {
        case .got(let found): records += found
        case .nothing: break
        case .failed where records.isEmpty: return .failed
        case .failed: break
        }
        return best(of: records, for: song).map(Answer.found) ?? .nothing
    }

    /// The timed lines of this very recording (same song, same length; the
    /// closest one), else the song's plain words.
    static func best(of records: [Record], for song: LyricsSong) -> Hit? {
        func off(_ record: Record) -> TimeInterval { abs((record.duration ?? .infinity) - song.length) }
        let same = records
            .filter { SongMatch.same(title: $0.trackName ?? "", artist: $0.artistName ?? "",
                                     as: song.title, by: song.artist) }
            .sorted { off($0) < off($1) }
        for record in same where off(record) <= lengthTolerance {
            let lines = parseLRC(record.syncedLyrics ?? "")
            if !lines.isEmpty { return Hit(lines: lines, plain: record.plainLyrics) }
        }
        return same.lazy.compactMap(\.plainLyrics)
            .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .map { Hit(lines: [], plain: $0) }
    }

    // MARK: The network

    private enum Got<T> { case got(T), nothing, failed }

    private static func url(_ path: String, _ query: KeyValuePairs<String, String>) -> URL? {
        guard var parts = URLComponents(string: "https://lrclib.net/api/" + path) else { return nil }
        parts.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        // (A bare "+" would be read as a space.)
        let encoded = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        parts.percentEncodedQuery = encoded
        return parts.url
    }

    private static func get<T: Decodable>(_ url: URL, as type: T.Type, over transport: Transport) async -> Got<T> {
        guard let (body, status) = await transport(url) else { return .failed }
        if status == 404 { return .nothing }
        guard status == 200, let value = try? JSONDecoder().decode(type, from: body) else { return .failed }
        return .got(value)
    }

    static let live: Transport = { url in
        var request = URLRequest(url: url)
        request.timeoutInterval = 6
        request.setValue("Vinyl33/0.1 (open-source macOS client)",
                         forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else { return nil }
        return (data, status)
    }

    // MARK: LRC

    /// Parses LRC text: `[mm:ss.xx]line` (multiple time tags per line allowed;
    /// metadata tags like `[ar:...]` are ignored).
    static func parseLRC(_ lrc: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        for raw in lrc.components(separatedBy: .newlines) {
            var rest = Substring(raw)
            var times: [TimeInterval] = []
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                let parts = tag.split(separator: ":")
                if parts.count == 2,
                   let minutes = Double(parts[0]),
                   let seconds = Double(parts[1]) {
                    times.append(minutes * 60 + seconds)
                }
                rest = rest[rest.index(after: close)...]
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            for time in times {
                lines.append(LyricLine(time: time, text: text))
            }
        }
        return lines.sorted { $0.time < $1.time }
    }
}
