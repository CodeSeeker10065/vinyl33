import CryptoKit
import Foundation

/// What's written on a record pressed for a friend.
struct GiftCard: Codable, Equatable, Sendable {
    /// What it's called: its sleeve's big words, and on its label.
    var label: String
    var to: String
    var from: String
    var note: String
}

struct GiftSong: Equatable, Sendable {
    var videoId: String
    var title: String
    var artist: String
}

/// A song, an album or a mixtape pressed for a friend, as its link carries
/// it (`GiftLink`): from then on it's simply a record of so many songs.
struct Gift: Equatable, Sendable {
    var card: GiftCard
    var songs: [GiftSong]

    /// The most songs one takes: a link has to get through chat apps (see
    /// `GiftLink.longest`).
    static let maxSongs = 30

    /// How long each thing written may be (in Unicode scalars, so a letter
    /// can't hide a thousand accents).
    enum Room {
        static let label = 30, note = 140, title = 80, artist = 60
        /// A name may be as long as names are. This is only so a link can't
        /// carry a book in one, in letters as they're seen: 👩‍👩‍👧 is one.
        static let name = 60
        /// The most scalars one of its letters is made of.
        static let letter = 16
        /// Lines in a note.
        static let noteLines = 6
    }

    /// Everything trimmed and cut to fit; songs without a real video or a
    /// title are left out, and any past the last there's room for.
    func tidied() -> Gift {
        Gift(card: GiftCard(label: Self.tidy(card.label, Room.label), to: Self.tidyName(card.to),
                            from: Self.tidyName(card.from), note: Self.tidyNote(card.note)),
             songs: Array(songs.compactMap { song in
                 let title = Self.tidy(song.title, Room.title)
                 guard Self.isVideoId(song.videoId), !title.isEmpty else { return nil }
                 return GiftSong(videoId: song.videoId, title: title, artist: Self.tidy(song.artist, Room.artist))
             }.prefix(Self.maxSongs)))
    }

    /// YouTube's own shape, exactly: it goes into page scripts and addresses.
    static func isVideoId(_ id: String) -> Bool {
        id.utf8.count == 11 && id.utf8.allSatisfy {
            switch $0 {
            case 0x30...0x39, 0x41...0x5A, 0x61...0x7A, 0x2D, 0x5F: true // 0-9 A-Z a-z - _
            default: false
            }
        }
    }

    /// A record's name, to begin its label with. One that's too long loses
    /// what's added in brackets or after a dash, or else its last words.
    static func named(_ title: String) -> String {
        let name = tidy(title, .max)
        guard name.unicodeScalars.count > Room.label else { return name }
        for added in [#"\s*[\(\[（【].*$"#, #"\s+[-–—]\s.*$"#] {
            let plain = name.replacingOccurrences(of: added, with: "", options: .regularExpression)
            if !plain.isEmpty, plain.unicodeScalars.count <= Room.label { return plain }
        }
        let start = cut(name, Room.label)
        guard name.dropFirst(start.count).first?.isWhitespace == false, let space = start.lastIndex(of: " ") else { return start }
        return String(start[..<space])
    }

    // MARK: Text from outside

    /// One line of plain text: no control characters, nothing that turns
    /// the writing direction round, single spaces, `room` scalars at most.
    static func tidy(_ text: String, _ room: Int) -> String {
        cut(words(text.unicodeScalars), room)
    }

    /// The same, a name.
    static func tidyName(_ text: String) -> String { cutName(words(text.unicodeScalars)) }

    /// The same, but a note keeps its line breaks.
    static func tidyNote(_ text: String) -> String {
        let plain = String(String.UnicodeScalarView(text.unicodeScalars.filter { $0 != "\r" }))
        let lines = plain.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false).map { words($0) }
        var kept: [String] = []
        for line in lines where !(line.isEmpty && (kept.last ?? "").isEmpty) { // one blank line at most
            if kept.count < Room.noteLines { kept.append(line) } else { kept[kept.count - 1] += " " + line }
        }
        return cut(kept.joined(separator: "\n"), Room.note)
    }

    private static func words(_ scalars: some Sequence<Unicode.Scalar>) -> String {
        var out = String.UnicodeScalarView()
        for scalar in scalars {
            switch scalar.value {
            case 0xFEFF, 0x202A...0x202E, 0x2066...0x2069: continue
            case 0x2028, 0x2029: out.append(" ")
            default: out.append(scalar.properties.generalCategory == .control ? " " : scalar)
            }
        }
        return String(out).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// A name with no more letters than there's room for.
    static func cutName(_ text: String) -> String {
        let fits = text.prefix(Room.name).prefix { $0.unicodeScalars.count <= Room.letter }
        return fits.endIndex == text.endIndex ? text : fits.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Never through the middle of a character.
    static func cut(_ text: String, _ room: Int) -> String {
        guard text.unicodeScalars.count > room else { return text }
        var out = "", used = 0
        for character in text {
            used += character.unicodeScalars.count
            guard used <= room else { break }
            out.append(character)
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - On the shelf

extension Gift {
    /// The same for the same record however often its link is opened, so it's
    /// only ever on the shelf once.
    var shelfId: String {
        let digest = SHA256.hash(data: Data((GiftLink.words(of: self) + "\n" + songs.map(\.videoId).joined()).utf8))
        return "gift-" + digest.prefix(10).map { String(format: "%02x", $0) }.joined()
    }

    /// A friend's record as it came, to open its parcel again; nil when it
    /// isn't one.
    init?(_ record: ShelfRecord) {
        guard let card = record.gift else { return nil }
        self = Gift(card: card, songs: record.songs.map {
            GiftSong(videoId: $0.videoId ?? "", title: $0.title, artist: $0.artist)
        }).tidied()
        if songs.isEmpty { return nil }
    }

    /// Filed as a mixtape (it plays in its own order) that remembers what
    /// was written on it.
    func record(at date: Date = .now) -> ShelfRecord {
        ShelfRecord(title: card.shelfTitle, artist: "", videoId: nil,
                    artworkURL: songs.first.map { Self.cover(of: $0.videoId) } ?? "",
                    addedAt: date, kind: .mixtape,
                    tracks: songs.map { ShelfTrack(title: $0.title, artist: $0.artist, videoId: $0.videoId, duration: "") },
                    collectionId: shelfId, gift: card)
    }

    static func cover(of videoId: String) -> String { "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg" }
}

extension GiftCard {
    /// A name to file it under, whatever was left blank.
    var shelfTitle: String {
        if !label.isEmpty { return label }
        return from.isEmpty ? "A record for you" : "A record from \(from)"
    }
}
