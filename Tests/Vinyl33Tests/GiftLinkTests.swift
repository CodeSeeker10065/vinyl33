import Foundation
import Testing
@testable import Vinyl33

/// What's in gift_links.json: links that can be read and what's in them, and
/// links that can't. The web page is tested with the same ones
/// (Tests/site/gift-link.test.mjs).
private struct Vectors: Decodable {
    struct Good: Decodable {
        struct Song: Decodable { var videoId: String, title: String, artist: String }
        struct Contents: Decodable { var card: GiftCard, songs: [Song] }
        var name: String, payload: String, gift: Contents

        var expected: Gift {
            Gift(card: gift.card, songs: gift.songs.map { GiftSong(videoId: $0.videoId, title: $0.title, artist: $0.artist) })
        }
    }
    struct Bad: Decodable { var name: String, payload: String, why: String }
    var good: [Good], bad: [Bad]

    static func load() throws -> Vectors {
        let file = try #require(Bundle.module.url(forResource: "gift_links", withExtension: "json", subdirectory: "Fixtures"))
        return try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: file))
    }
}

@MainActor @Suite struct GiftLinkTests {
    @Test func readsTheSharedLinks() throws {
        let good = try Vectors.load().good
        #expect(good.count > 8)
        for vector in good {
            #expect(try GiftLink.gift(from: vector.payload) == vector.expected, "\(vector.name)")
            // And as either kind of link.
            for start in [GiftLink.page + "#", "vinyl33://gift#", "VINYL33://gift/#"] {
                let url = try #require(URL(string: start + vector.payload))
                #expect(GiftLink.read(url) == .success(vector.expected), "\(vector.name) \(start)")
            }
        }
    }

    @Test func refusesTheSharedBadOnes() throws {
        let bad = try Vectors.load().bad
        #expect(bad.count > 25)
        for vector in bad {
            #expect(throws: vector.why == "newer" ? GiftLink.Failure.newer : .broken, Comment(rawValue: vector.name)) {
                try GiftLink.gift(from: vector.payload)
            }
        }
    }

    @Test func whatGoesOutComesBack() throws {
        for gift in [GiftSamples.mei, GiftSamples.bare, GiftSamples.chinese, GiftSamples.long(30)] {
            #expect(try GiftLink.gift(from: GiftLink.payload(of: gift)) == gift)
            let link = GiftLink.link(for: gift)
            #expect(link.hasPrefix("https://codeseeker10065.github.io/vinyl33/gift/#1."))
            #expect(GiftLink.read(try #require(URL(string: link))) == .success(gift))
        }
    }

    /// Made by this app: the web page's tests read it too. (Packed by another
    /// version of macOS it may come out different, but it must always read.)
    @Test func oneOfOursIsAmongTheShared() throws {
        let ours = try #require(try Vectors.load().good.first { $0.name == "pressed by the app" })
        #expect(ours.expected == GiftSamples.mei)
        #expect(try GiftLink.gift(from: ours.payload) == GiftSamples.mei)
    }

    @Test func onlyPlainCharactersGoInALink() {
        let plain = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.")
        for gift in [GiftSamples.mei, GiftSamples.chinese] {
            #expect(GiftLink.payload(of: gift).allSatisfy(plain.contains))
        }
    }

    @Test func linksThatAreNoRecordAreLeftAlone() throws {
        for other in ["https://music.youtube.com/watch?v=abc#1.a.b", "vinyl33://play#1.a.b", "vinyl33:gift", "file:///tmp/x",
                      "https://codeseeker10065.github.io/vinyl33/#1.a.b", "https://codeseeker10065.github.io.example.com/vinyl33/gift/#1.a.b"] {
            #expect(GiftLink.read(try #require(URL(string: other))) == nil, "\(other)")
        }
        // Ours, with nothing in it.
        #expect(GiftLink.read(try #require(URL(string: "vinyl33://gift"))) == .failure(.broken))
    }

    @Test func aBlockOfNoiseNeverCrashesIt() {
        var seed: UInt64 = 42
        func next() -> UInt64 { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return seed >> 33 }
        let good = Array(GiftLink.payload(of: GiftSamples.mei).utf8)
        for _ in 0..<3_000 {
            var bytes = good
            for _ in 0...(next() % 4) { bytes[Int(next()) % bytes.count] = UInt8(next() % 128) }
            if next() % 3 == 0 { bytes.removeLast(Int(next()) % bytes.count) }
            guard let gift = try? GiftLink.gift(from: String(decoding: bytes, as: UTF8.self)) else { continue }
            #expect(gift == gift.tidied() && !gift.songs.isEmpty && gift.songs.allSatisfy { Gift.isVideoId($0.videoId) })
        }
    }

    @Test func videoIdsAreCheckedStrictly() {
        for good in ["mrZRURcb1cM", "-_aZ09aZ09-"] { #expect(Gift.isVideoId(good)) }
        for bad in ["", "mrZRURcb1c", "mrZRURcb1cMM", "mrZRURcb1c'", "mrZRURcb1c\n", "mrZRURcb/cM", "mrZRURcbécM", "mrZRURcb1c\u{FF2D}"] {
            #expect(!Gift.isVideoId(bad), "\(bad)")
        }
    }

    // MARK: How long they get

    /// The longest a record may be fits in a chat message.
    @Test func linksFitInAMessage() {
        let wordy = Gift(card: GiftCard(label: String("深夜巴士的歌單給最好的朋友聽的唱片一二三四五六七八九十".prefix(30)), to: "小美", from: "阿樂",
                                        note: (0..<140).map { String(UnicodeScalar(0x4E00 + $0 * 37)!) }.joined()),
                         songs: (0..<Gift.maxSongs).map { index in
                             GiftSong(videoId: GiftSamples.id(index), title: (0..<24).map { String(UnicodeScalar(0x5000 + (index * 24 + $0) * 17)!) }.joined(),
                                      artist: (0..<8).map { String(UnicodeScalar(0x6000 + (index * 8 + $0) * 13)!) }.joined())
                         })
        let fitted = GiftLink.fitted(wordy)
        #expect(GiftLink.link(for: fitted).utf8.count <= GiftLink.longest)
        #expect(!fitted.songs.isEmpty && fitted.songs.count < Gift.maxSongs) // fewer go, from the first on
        #expect(fitted.songs == Array(wordy.songs.prefix(fitted.songs.count)))
        // And an ordinary full one keeps all its songs.
        let full = GiftLink.fitted(GiftSamples.long(50))
        #expect(full.songs.count == Gift.maxSongs)
        #expect(GiftLink.link(for: full).utf8.count < GiftLink.longest)
    }

    /// Names as long as they may be take room from the songs, and the link's never too long.
    @Test func longNamesFitToo() throws {
        for (name, to, from) in GiftSamples.longNames {
            var gift = GiftSamples.long(Gift.maxSongs)
            (gift.card.to, gift.card.from) = (to, from)
            let fitted = GiftLink.fitted(gift), link = GiftLink.link(for: fitted)
            #expect(link.utf8.count <= GiftLink.longest && fitted.card == gift.card, "\(name)")
            #expect(fitted.songs.count > 25, "\(name): \(fitted.songs.count)")
            #expect(GiftLink.read(try #require(URL(string: link))) == .success(fitted), "\(name)") // (it comes back whole)
        }
        // The longest real ones, beside the longest of everything else: whole, with one song at least.
        let han = GiftSamples.han
        let full = Gift(card: GiftCard(label: han(30, 1), to: han(60, 2), from: han(60, 3), note: han(140, 4)),
                        songs: [GiftSong(videoId: GiftSamples.id(0), title: han(80, 5), artist: han(60, 6))])
        #expect(GiftLink.fitted(full) == full.tidied() && GiftLink.link(for: full).utf8.count <= GiftLink.longest)
        // Only names with heaps of accents on every letter are too much.
        var seed: UInt32 = 1, heaps = String.UnicodeScalarView()
        for index in 0..<600 {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            heaps.append(index % 10 == 0 ? "a" : UnicodeScalar(0x300 + (seed >> 16) % 0x4F)!)
        }
        var silly = full
        (silly.card.to, silly.card.from) = (String(heaps), String(String(heaps).reversed()))
        #expect(silly.card.to.count == 60 && silly.tidied() == silly)
        let cut = GiftLink.fitted(silly)
        #expect(GiftLink.link(for: cut).utf8.count <= GiftLink.longest && cut.songs == full.songs && cut.card != silly.card)
        #expect(String(heaps).hasPrefix(cut.card.to))
    }

    /// Counted as they're seen, the same as on the page.
    @Test func aNamesLettersAreCountedAsTheyreSeen() {
        let family = "\u{1F469}\u{200D}\u{1F469}\u{200D}\u{1F467}"
        for letter in ["a", "夜", "밤", "\u{1112}\u{1161}\u{11AB}", "e\u{301}", family, "\u{1F1F2}\u{1F1FE}"] {
            #expect(Gift.tidyName(String(repeating: letter, count: 99)).count == Gift.Room.name, "\(letter)")
            #expect(Gift.tidyName(String(repeating: letter, count: 60)) == String(repeating: letter, count: 60))
        }
        #expect(Gift.tidyName("Mei a" + String(repeating: "\u{301}", count: 1_000)) == "Mei")
        #expect(Gift.tidyName("  Mei \n Wong\u{202E} ") == "Mei Wong")
    }

    @Test func theAppAnswersItsLinks() throws {
        let plist = try #require(NSDictionary(contentsOf: WhatsNewFiles.root.appendingPathComponent("Resources/Info.plist")))
        let types = try #require(plist["CFBundleURLTypes"] as? [[String: Any]])
        #expect(types.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] } == [GiftLink.scheme])
        // The page's button opens one of them, and lives where links point.
        let page = try String(contentsOf: WhatsNewFiles.root.appendingPathComponent("site/gift/page.js"), encoding: .utf8)
        #expect(page.contains("'\(GiftLink.scheme)://\(GiftLink.host)#' + payload"))
        let html = try String(contentsOf: WhatsNewFiles.root.appendingPathComponent("site/gift/index.html"), encoding: .utf8)
        #expect(html.contains("content=\"\(GiftLink.page)\""))
    }
}
