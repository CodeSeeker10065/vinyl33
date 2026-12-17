import AppKit
import Observation

/// A record on its way to a friend (a song, an album or a mixtape): what's
/// being written on it, which of its songs can go, and the link once it's
/// pressed.
@MainActor
@Observable
final class GiftPress {
    let record: ShelfRecord

    var label: String { didSet { written(\.label, oldValue) { Gift.cut($0, Gift.Room.label) } } }
    var to = "" { didSet { written(\.to, oldValue, Gift.cutName) } }
    var from: String { didSet { written(\.from, oldValue, Gift.cutName) } }
    var note = "" { didSet { written(\.note, oldValue) { Gift.cut($0, Gift.Room.note) } } }

    /// The record's first songs (as many as a record takes), with the
    /// videos found for those saved without one.
    private(set) var tracks: [ShelfTrack]
    /// Still looking for some of them.
    private(set) var isLooking = false
    /// The link is on the clipboard, as everything's written now.
    private(set) var isCopied = false

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let pasteboard: NSPasteboard
    static let fromKey = "giftFrom"

    init(_ record: ShelfRecord, defaults: UserDefaults = .standard, pasteboard: NSPasteboard = .general) {
        self.record = record
        self.defaults = defaults
        self.pasteboard = pasteboard
        label = Gift.named(record.title)
        from = Gift.tidyName(defaults.string(forKey: Self.fromKey) ?? "")
        tracks = Array(record.songs.prefix(Gift.maxSongs))
        measure()
    }

    // MARK: What's written

    var card: GiftCard { GiftCard(label: label, to: to, from: from, note: note) }

    private func written(_ field: ReferenceWritableKeyPath<GiftPress, String>, _ before: String, _ cut: (String) -> String) {
        let text = self[keyPath: field], fits = cut(text)
        guard text != before else { return }
        if fits != text {
            self[keyPath: field] = fits
            return // (set again: it comes back through here)
        }
        isCopied = false
        measure()
    }

    // MARK: The songs

    /// What goes: the songs with a known video, as many as the link can carry.
    private(set) var gift = Gift(card: GiftCard(label: "", to: "", from: "", note: ""), songs: [])
    /// Songs, of as many as there's room for, that can't be sent.
    private(set) var notFound = 0

    private func measure() {
        let songs = tracks.map { GiftSong(videoId: $0.videoId ?? "", title: $0.title, artist: $0.artist) }
        let all = Gift(card: card, songs: songs).tidied()
        gift = GiftLink.fitted(all)
        // Of those there's room for: what's past the last that goes isn't missing.
        var going = gift.songs.count, within = tracks.count
        if going < all.songs.count {
            within = 0
            for track in tracks where going > 0 {
                within += 1
                if Gift.isVideoId(track.videoId ?? ""), !Gift.tidy(track.title, Gift.Room.title).isEmpty { going -= 1 }
            }
        }
        notFound = within - gift.songs.count
    }

    var canPress: Bool { !gift.songs.isEmpty && !isLooking }

    /// Looks up the songs saved without their video, as playing them would.
    func findMissing(_ find: @escaping @Sendable (_ title: String, _ artist: String) async -> String?) async {
        let missing = tracks.enumerated().filter { !Gift.isVideoId($0.element.videoId ?? "") }
        guard !missing.isEmpty else { return }
        isLooking = true
        var found: [Int: String] = [:]
        await withTaskGroup(of: (Int, String?).self) { group in
            for (index, track) in missing {
                group.addTask { (index, await find(track.title, track.artist)) }
            }
            for await (index, id) in group { found[index] = id }
        }
        for (index, id) in found { tracks[index].videoId = id }
        isLooking = false
        measure()
    }

    /// How many songs go, plainly.
    var told: String {
        let all = record.songs.count, going = gift.songs.count
        if isLooking { return "Finding \(record.isSong ? "it" : all == 1 ? "its song" : "its songs") on YouTube Music…" }
        if going == 0 {
            return "\(record.isSong ? "This song" : all == 1 ? "Its song" : "None of its songs") \(all == 1 ? "couldn't" : "could") be found on YouTube Music, so there's nothing to press."
        }
        if going == all {
            return switch all {
            case 1: "1 song goes with it"
            case 2: "Both songs go with it"
            default: "All \(all) songs go with it"
            }
        }
        var parts: [String] = []
        if going + notFound < all {
            parts.append("Only the first \(going + notFound) of its \(all) songs fit in a link.")
        }
        if notFound > 0 {
            parts.append("\(notFound) \(parts.isEmpty ? "of its \(all) songs" : "of those") couldn't be found on YouTube Music, so \(going) go\(going == 1 ? "es" : "").")
        }
        return parts.joined(separator: " ")
    }

    // MARK: Pressing it

    func press() {
        guard canPress else { return }
        pasteboard.clearContents()
        isCopied = pasteboard.setString(GiftLink.link(for: gift), forType: .string)
        defaults.set(gift.card.from, forKey: Self.fromKey)
    }
}
