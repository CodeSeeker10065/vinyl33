import Foundation
import Observation

struct HistoryEntry: Codable, Equatable, Identifiable {
    var id: String { title + "|" + artist }
    let title: String
    let artist: String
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

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.defaultsKey),
           let decoded = try? JSONDecoder().decode([HistoryEntry].self, from: data) {
            entries = decoded
        }
    }

    func record(title: String, artist: String, artworkURL: String) {
        guard !title.isEmpty else { return }
        let entry = HistoryEntry(title: title, artist: artist,
                                 artworkURL: artworkURL, playedAt: .now)
        guard entries.first?.id != entry.id else { return }
        entries.removeAll { $0.id == entry.id }
        entries.insert(entry, at: 0)
        if entries.count > Self.capacity {
            entries.removeLast(entries.count - Self.capacity)
        }
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
    }
}
