import Foundation
import Observation

struct HistoryEntry: Codable, Equatable, Identifiable {
    var id: String { title + "|" + artist }
    let title: String
    let artist: String
    /// The exact YouTube video, so the crate can replay it directly.
    /// nil for entries saved before this was tracked.
    var videoId: String?
    let artworkURL: String
    let playedAt: Date
}

/// Recently played tracks — the vinyl crate. Persisted in UserDefaults.
@MainActor
@Observable
final class HistoryStore {
    private(set) var entries: [HistoryEntry] = []

    private static let defaultsKey = "vinylHistory"
    private static let capacity = 24
    /// Off for records made up in tests: they're never written to the defaults.
    private var saves = true

    /// Made-up records (tests, offscreen renders), kept in memory only.
    init(entries: [HistoryEntry]) {
        self.entries = Array(entries.prefix(Self.capacity))
        saves = false
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.defaultsKey),
           let decoded = try? JSONDecoder().decode([HistoryEntry].self, from: data) {
            entries = decoded
        }
    }

    func record(title: String, artist: String, videoId: String?, artworkURL: String) {
        guard !title.isEmpty else { return }
        let videoId = videoId.flatMap { $0.isEmpty ? nil : $0 }
        let entry = HistoryEntry(title: title, artist: artist, videoId: videoId,
                                 artworkURL: artworkURL, playedAt: .now)
        if let first = entries.first, first.id == entry.id {
            // Same record still on top: just fill in its video ID once known.
            if first.videoId == nil, videoId != nil {
                entries[0].videoId = videoId
                save()
            }
            return
        }
        entries.removeAll { $0.id == entry.id }
        entries.insert(entry, at: 0)
        if entries.count > Self.capacity {
            entries.removeLast(entries.count - Self.capacity)
        }
        save()
    }

    /// Remember the video found for an older record (saved without one).
    func setVideoId(_ videoId: String, for entryID: String) {
        guard let index = entries.firstIndex(where: { $0.id == entryID }) else { return }
        entries[index].videoId = videoId
        save()
    }

    private func save() {
        guard saves else { return }
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
    }
}
