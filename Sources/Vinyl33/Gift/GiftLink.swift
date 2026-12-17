import Compression
import Foundation

/// A pressed record as a link, and back. Everything is after the #, which a
/// browser never sends to the web host.
///
///     1.<words>.<video IDs>
///
/// 1 is the format. The words are base64url of raw DEFLATE of UTF-8 lines:
/// label, to, from, note (its line breaks as carriage returns), then a
/// line for each song, title and artist with a tab between. The video IDs,
/// 11 characters each, follow in the songs' order as they are: they don't
/// compress, and each can be checked on its own. (They also end the link on
/// a letter or digit, so a chat app can't take its last character for
/// punctuation.)
///
/// `site/gift/link.js` reads the same format: change both, and the vectors
/// both are tested with (Tests/Vinyl33Tests/Fixtures/gift_links.json).
enum GiftLink {
    /// The web page's address.
    static let page = "https://codeseeker10065.github.io/vinyl33/gift/"
    static let scheme = "vinyl33"
    static let host = "gift"
    static let format = "1"

    /// The longest link the app makes: some chat apps take messages of 2,000
    /// characters at most (Discord).
    static let longest = 1_900
    /// The most an incoming one may carry, before and after it's unpacked.
    static let mostIn = 4_000
    static let mostOut = 20_000

    enum Failure: Error, Equatable {
        /// Cut short, damaged, or never one of ours.
        case broken
        /// Pressed by a newer Vinyl 33⅓.
        case newer
    }

    // MARK: Out

    static func link(for gift: Gift) -> String { page + "#" + payload(of: gift) }

    /// (The app's own kind of link: what the web page's button opens.)
    static func appLink(for gift: Gift) -> String { "\(scheme)://\(host)#" + payload(of: gift) }

    static func payload(of gift: Gift) -> String {
        let gift = gift.tidied()
        return [format, base64url(deflate(Data(words(of: gift).utf8))), gift.songs.map(\.videoId).joined()]
            .joined(separator: ".")
    }

    static func words(of gift: Gift) -> String {
        let card = gift.card
        return ([card.label, card.to, card.from, card.note.replacingOccurrences(of: "\n", with: "\r")]
            + gift.songs.map { $0.title + "\t" + $0.artist }).joined(separator: "\n")
    }

    /// As many of its songs, from the first on, as a link can carry.
    static func fitted(_ gift: Gift) -> Gift {
        var gift = gift.tidied()
        func isTooLong() -> Bool { link(for: gift).utf8.count > longest }
        while gift.songs.count > 1, isTooLong() { gift.songs.removeLast() }
        // (Every real name fits beside one song. Two with heaps of accents on
        // each letter may not: the longer one loses its end.)
        while isTooLong(), !(gift.card.to + gift.card.from).isEmpty {
            if gift.card.to.utf8.count > gift.card.from.utf8.count { gift.card.to.removeLast() } else { gift.card.from.removeLast() }
        }
        return gift.tidied()
    }

    // MARK: In

    /// The gift in an opened link (the app's own kind, or the web page's
    /// address); nil when it isn't one at all.
    static func read(_ url: URL) -> Result<Gift, Failure>? {
        let ours = url.scheme?.lowercased() == scheme && url.host()?.lowercased() == host
        guard ours || url.absoluteString.hasPrefix(page) else { return nil }
        guard let payload = url.fragment(percentEncoded: true), !payload.isEmpty else { return .failure(.broken) }
        return Result { () throws(Failure) in try gift(from: payload) }
    }

    /// Nothing in it is trusted: not its size, its characters, its video IDs
    /// nor its text.
    static func gift(from payload: String) throws(Failure) -> Gift {
        guard payload.utf8.count <= mostIn else { throw .broken }
        let parts = payload.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts[0] == format else {
            throw parts.count > 1 && (1...3).contains(parts[0].utf8.count) && parts[0].utf8.allSatisfy({ (0x30...0x39).contains($0) })
                && Int(parts[0]).map({ $0 > 1 }) == true ? .newer : .broken
        }
        guard parts.count == 3, let packed = unbase64url(parts[1]), let data = inflate(packed, most: mostOut),
              let text = String(validating: data, as: UTF8.self) else { throw .broken }
        // (By scalars: Swift takes a carriage return and a line feed for one character.)
        let lines = text.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false)
            .map { String(String.UnicodeScalarView($0)) }
        let ids = parts[2]
        guard lines.count > 4, ids.utf8.count == (lines.count - 4) * 11 else { throw .broken }
        let songs = lines.dropFirst(4).enumerated().map { index, line in
            let words = line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
            let start = ids.utf8.index(ids.utf8.startIndex, offsetBy: index * 11)
            let id = String(decoding: ids.utf8[start..<ids.utf8.index(start, offsetBy: 11)], as: UTF8.self)
            return GiftSong(videoId: id, title: String(words[0]), artist: words.count > 1 ? String(words[1]) : "")
        }
        guard songs.allSatisfy({ Gift.isVideoId($0.videoId) }) else { throw .broken }
        let gift = Gift(card: GiftCard(label: lines[0], to: lines[1], from: lines[2],
                                       note: lines[3].replacingOccurrences(of: "\r", with: "\n")),
                        songs: songs).tidied()
        guard !gift.songs.isEmpty else { throw .broken }
        return gift
    }

    // MARK: Packing

    static func base64url(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    static func unbase64url(_ text: String) -> Data? {
        guard !text.isEmpty, text.utf8.allSatisfy({ $0 != 0x2B && $0 != 0x2F && $0 != 0x3D }) else { return nil }
        let plain = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        return Data(base64Encoded: plain + String(repeating: "=", count: (4 - plain.utf8.count % 4) % 4))
    }

    /// Raw DEFLATE (what Apple calls zlib).
    static func deflate(_ data: Data) -> Data {
        run(COMPRESSION_STREAM_ENCODE, data, most: data.count + 1_024) ?? Data()
    }

    /// Nil: damaged, cut short, or bigger than `most` (it stops there,
    /// however much more there would be).
    static func inflate(_ data: Data, most: Int) -> Data? {
        run(COMPRESSION_STREAM_DECODE, data, most: most)
    }

    private static func run(_ operation: compression_stream_operation, _ data: Data, most: Int) -> Data? {
        guard !data.isEmpty else { return nil }
        let out = UnsafeMutablePointer<UInt8>.allocate(capacity: most)
        defer { out.deallocate() }
        return data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Data? in
            guard let source = raw.bindMemory(to: UInt8.self).baseAddress else { return nil }
            var stream = compression_stream(dst_ptr: out, dst_size: most, src_ptr: source, src_size: raw.count, state: nil)
            guard compression_stream_init(&stream, operation, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else { return nil }
            defer { compression_stream_destroy(&stream) }
            (stream.src_ptr, stream.src_size, stream.dst_ptr, stream.dst_size) = (source, raw.count, out, most)
            let status = compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
            guard status == COMPRESSION_STATUS_END, stream.src_size == 0 else { return nil }
            return Data(bytes: out, count: most - stream.dst_size)
        }
    }
}
