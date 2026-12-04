import Foundation

struct LyricLine: Equatable, Sendable {
    let time: TimeInterval
    let text: String
}

/// LRCLIB lookup (https://lrclib.net) — free community lyrics API, no key.
/// The only data sent is track title, artist, and duration; called at most
/// once (plus one fuzzy-search retry) per new track, and only while the
/// user has both the lyrics panel open and the SYNC toggle enabled.
enum LyricsProvider {
    struct Hit: Sendable {
        let lines: [LyricLine] // empty when only plain lyrics exist
        let plain: String?
    }

    private struct LRCLibRecord: Decodable {
        let syncedLyrics: String?
        let plainLyrics: String?
        let duration: Double?
    }

    static func fetch(title: String, artist: String, duration: Double) async -> Hit? {
        // Exact lookup first.
        var exact = URLComponents(string: "https://lrclib.net/api/get")!
        exact.queryItems = [
            URLQueryItem(name: "artist_name", value: artist),
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "duration", value: String(Int(duration.rounded()))),
        ]
        if let url = exact.url, let record: LRCLibRecord = await get(url) {
            return hit(from: record)
        }

        // Fuzzy search fallback; prefer a synced result with matching length.
        var search = URLComponents(string: "https://lrclib.net/api/search")!
        search.queryItems = [
            URLQueryItem(name: "artist_name", value: artist),
            URLQueryItem(name: "track_name", value: title),
        ]
        guard let url = search.url, let records: [LRCLibRecord] = await get(url) else {
            return nil
        }
        let durationMatch = { (r: LRCLibRecord) -> Bool in
            duration <= 0 || abs((r.duration ?? -999) - duration) <= 3
        }
        let best = records.first { $0.syncedLyrics?.isEmpty == false && durationMatch($0) }
            ?? records.first { $0.syncedLyrics?.isEmpty == false }
            ?? records.first { $0.plainLyrics?.isEmpty == false && durationMatch($0) }
        return best.flatMap(hit(from:))
    }

    private static func hit(from record: LRCLibRecord) -> Hit? {
        if let lrc = record.syncedLyrics, !lrc.isEmpty {
            let lines = parseLRC(lrc)
            if !lines.isEmpty {
                return Hit(lines: lines, plain: record.plainLyrics)
            }
        }
        if let plain = record.plainLyrics, !plain.isEmpty {
            return Hit(lines: [], plain: plain)
        }
        return nil
    }

    private static func get<T: Decodable>(_ url: URL) async -> T? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 6
        request.setValue("Vinyl33/0.1 (open-source macOS client)",
                         forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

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
