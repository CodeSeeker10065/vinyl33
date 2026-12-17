import AppKit
@testable import Vinyl33

/// Made-up records for made-up friends.
@MainActor
enum GiftSamples {
    static let mei = Gift(
        card: GiftCard(label: "Songs for the night bus", to: "Mei", from: "Lena",
                       note: "Saved these from the week it wouldn't stop raining. Start with side one, lights off. Call me when you get to number five."),
        songs: [("Paper Lanterns", "Nova Lane"), ("Night Bus Home", "Ida Vale"), ("Tin Roof", "The Quiet Hours"),
                ("Low Tide", "Marlo Finch"), ("Cherry Static", "Velvet Arcade"), ("Postcards", "Juniper Coast"),
                ("Window Seat", "Elio Marsh"), ("Second Cup", "Hazel Park")].enumerated().map {
                    GiftSong(videoId: id($0), title: $1.0, artist: $1.1)
                })

    static let bare = Gift(card: GiftCard(label: "", to: "", from: "", note: ""), songs: Array(mei.songs.prefix(3)))

    static let chinese = Gift(
        card: GiftCard(label: "深夜巴士", to: "小美", from: "阿樂", note: "下雨那個星期存下來的歌。\n關燈再聽。"),
        songs: [GiftSong(videoId: id(0), title: "紙燈籠", artist: "新星巷"), GiftSong(videoId: id(1), title: "夜車回家", artist: "谷愛")])

    /// Long names: about 17 letters, 30, and the most there's room for.
    static let longNames: [(name: String, to: String, from: String)] = [
        ("en-17", "Christopher Wells", "Everybody at home"),
        ("en-30", "Grandma Rosalind & Grandpa Joe", "Alexandra and all of the crew!"),
        ("en-60", "Grandma Rosalind, Grandpa Joe and everyone at the lighthouse", "Alexandra Konstantinopolskaya and the Northern Lighthouse Cr"),
        ("zh-17", "住在海邊小鎮的外婆和外公還有隔壁的", "在城裡上班的阿樂和他的三個好朋友們"),
        ("zh-30", "住在海邊小鎮的外婆和外公還有隔壁的阿姨與所有的貓咪和小狗們", "在城裡上班的阿樂和他的三個好朋友們還有樓下咖啡店的老闆娘呀"),
        ("zh-60", String("住在海邊小鎮的外婆和外公還有隔壁的阿姨與所有的貓咪和小狗們，以及每天早上在碼頭賣魚的叔叔和他那一群吵吵鬧鬧的孩子們與海鷗朋友".prefix(60)),
         String("在城裡上班的阿樂和他的三個好朋友們還有樓下咖啡店的老闆娘，以及每個星期五晚上一起坐夜班巴士回家的所有人和司機先生還有那隻黑貓".prefix(60))),
        ("ko-17", "할머니와 할아버지와 고양이 나비", "서연이와 우리 동네 친구들 모두"),
        ("ko-30", "바닷가 작은 마을의 할머니와 할아버지 그리고 고양이 나비", "서연이와 우리 동네 친구들 그리고 아래층 카페 사장님까지"),
        ("ko-60", String("바닷가 작은 마을의 할머니와 할아버지 그리고 고양이 나비와 매일 아침 부두에서 생선을 파는 아저씨와 아이들과 갈매기 모두에게".prefix(60)),
         String("서연이와 우리 동네 친구들 그리고 아래층 카페 사장님과 금요일 밤마다 같이 심야 버스를 타고 집에 가는 모든 사람들과 기사님".prefix(60))),
    ]

    /// Chinese letters in no order, which don't pack small.
    static func han(_ count: Int, _ start: Int) -> String {
        var seed = UInt32(start)
        return String((0..<count).map { _ in
            seed = seed &* 1_664_525 &+ 1_013_904_223
            return Character(UnicodeScalar(0x4E00 + (seed >> 8) % 20_000)!)
        })
    }

    static func long(_ count: Int) -> Gift {
        let first = ["Paper", "Midnight", "Velvet", "Second", "Copper", "Quiet", "Slow", "Winter", "Cherry", "Hollow", "Golden"]
        let last = ["Lanterns", "Postcards", "Static", "Avenue", "Harbour", "Signal", "Orchard"]
        let names = ["Nova Lane", "Ida Vale", "The Quiet Hours", "Marlo Finch", "Juniper Coast"]
        return Gift(card: mei.card, songs: (0..<count).map {
            GiftSong(videoId: id($0), title: "\(first[$0 % first.count]) \(last[$0 % last.count])", artist: names[$0 % names.count])
        })
    }

    /// Received from several friends, one of them not opened yet.
    static func friends() -> [ShelfRecord] {
        let sent: [(label: String, from: String, note: String, songs: Int)] = [
            ("Paper Lanterns", "Theo", "This one's you all over.", 1),
            ("Last Stop", "Grandma Rosalind", "", 12),
            (mei.card.label, mei.card.from, mei.card.note, 8),
            ("Kitchen dancing", "Ravi", "For the washing up.", 14),
            ("深夜巴士", "阿樂", "關燈再聽。", 2),
            ("", "", "", 3),
            ("Sunday, slowly", "Noor", "No talking until track three.", 9),
            ("Happy birthday!!", "Ines", "Another year, another record.", 6),
        ]
        return sent.enumerated().map { index, one in
            let songs = one.label == mei.card.label ? mei.songs : Array(long(one.songs + index).songs.suffix(one.songs)) // (no two begin the same)
            let card = GiftCard(label: one.label, to: "Mei", from: one.from, note: one.note)
            var record = Gift(card: card, songs: songs).record(at: Date(timeIntervalSince1970: 1_765_000_000 + Double(index) * 86_400 * 3))
            if index == sent.count - 2 { record.sealed = true }
            return record
        }
    }

    /// Shaped like a real one, of no real video.
    static func id(_ index: Int) -> String {
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        var seed = UInt64(index &+ 1) &* 0x9E37_79B9_7F4A_7C15
        return String((0..<11).map { _ in
            seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
            return letters[Int(seed % 64)]
        })
    }

    /// A clipboard of the test's own: the real one is never touched.
    static func clipboard() -> NSPasteboard { NSPasteboard(name: .init("vinyl33-test-\(UUID().uuidString)")) }

    static func mixtape(_ gift: Gift, missing: Set<Int> = []) -> ShelfRecord {
        ShelfRecord(title: gift.card.label, artist: "", videoId: nil, artworkURL: "", addedAt: Date(timeIntervalSince1970: 1_765_000_000),
                    kind: .mixtape, tracks: gift.songs.enumerated().map {
                        ShelfTrack(title: $1.title, artist: $1.artist, videoId: missing.contains($0) ? nil : $1.videoId, duration: "3:42")
                    }, collectionId: "mix-1")
    }

    /// The same songs as one album of one artist's.
    static func album(_ gift: Gift, missing: Set<Int> = []) -> ShelfRecord {
        var record = mixtape(gift, missing: missing)
        (record.kind, record.title, record.artist, record.collectionId) = (.album, "Last Stop", "Ida Vale", "MPREb_madeupalbum")
        return record
    }

    static func song(_ index: Int = 1, missing: Bool = false) -> ShelfRecord {
        let song = mei.songs[index]
        return ShelfRecord(title: song.title, artist: song.artist, videoId: missing ? nil : song.videoId, artworkURL: "",
                           addedAt: Date(timeIntervalSince1970: 1_765_000_000))
    }

    static func press(_ record: ShelfRecord) -> GiftPress {
        GiftPress(record, defaults: WhatsNewFiles.scratchDefaults(), pasteboard: clipboard())
    }

    static func press(_ gift: Gift, missing: Set<Int> = [], defaults: UserDefaults = WhatsNewFiles.scratchDefaults(),
                      clipboard: NSPasteboard? = nil) -> GiftPress {
        GiftPress(mixtape(gift, missing: missing), defaults: defaults, pasteboard: clipboard ?? Self.clipboard())
    }
}

extension TourRig {
    /// The mailer's own view, while there is one.
    var mailer: MailerView? {
        func find(_ view: NSView) -> MailerView? { (view as? MailerView) ?? view.subviews.lazy.compactMap { find($0) }.first }
        return find(hosting)
    }
}
