import AppKit
import QuartzCore
import SwiftUI
import Testing
import WebKit
@testable import Vinyl33

/// Offscreen renders of a record going to a friend, the whole window
/// composited into a texture (nothing on screen, no web page, no network,
/// made-up songs). Runs only when VINYL33_GIFT_RENDER names a folder:
///   VINYL33_GIFT_RENDER=build/gift swift test --filter GiftRender
@MainActor @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["VINYL33_GIFT_RENDER"] != nil))
struct GiftRenderTests {
    let out = ProcessInfo.processInfo.environment["VINYL33_GIFT_RENDER"] ?? ""
    private static let large = CGSize(width: 1280, height: 720), small = CGSize(width: 900, height: 580)

    /// (A view coming in takes the window's layers back from a camera, whose
    /// picture is then black: taken again.)
    private func save(_ camera: @autoclosure () -> TourRig.Camera?, _ name: String) async throws {
        let file = URL(fileURLWithPath: out).appendingPathComponent(name + ".png")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        for _ in 0..<5 {
            let png = try #require(await camera()?.png())
            try png.write(to: file)
            if png.count > 100_000 { return } // (a black one is far smaller)
        }
        Issue.record("\(name) is black")
    }

    // MARK: The shelf

    @Test func shelf() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("gift-covers-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func cover(_ index: Int) throws -> String {
            let file = folder.appendingPathComponent("\(index).png")
            let tiff = try #require(Self.cover(index).tiffRepresentation)
            try #require(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])).write(to: file)
            SpinePalette.shared.prime(fileURL: file.absoluteString)
            return file.absoluteString
        }
        let singles = [("Paper Lanterns", "Nova Lane"), ("Tin Roof", "The Quiet Hours"), ("Low Tide", "Marlo Finch"),
                       ("Night Bus Home", "Ida Vale"), ("Cherry Static", "Velvet Arcade"), ("Slow Rotation", "Nova Lane"),
                       ("Postcards", "Juniper Coast"), ("Window Seat", "Elio Marsh"), ("Second Cup", "Hazel Park"),
                       ("Soft Landing", "Orbit Club"), ("Blue Hour", "Wren & Co."), ("Kite String", "Posy Lund")]
        var records = try singles.enumerated().map { index, song in
            ShelfRecord(title: song.0, artist: song.1, videoId: "fakevid\(index)", artworkURL: try cover(index),
                        addedAt: .now.addingTimeInterval(-Double(index) * 86_400))
        }
        let mixtape = ShelfRecord(title: GiftSamples.mei.card.label, artist: "", videoId: nil, artworkURL: try cover(14),
                                  addedAt: .now, kind: .mixtape,
                                  tracks: GiftSamples.mei.songs.map {
                                      ShelfTrack(title: $0.title, artist: $0.artist, videoId: $0.videoId, duration: "3:42")
                                  }, collectionId: "fake-mixtape")
        let single = records[3]
        var album = GiftSamples.album(GiftSamples.long(12))
        album.artworkURL = try cover(17)
        var waiting = album // (its songs not in yet)
        (waiting.title, waiting.tracks, waiting.collectionId) = ("Harbour Lights", nil, "not-a-real-one")
        records += [mixtape, album, waiting]
        ShelfStore.shared.stage(records, order: .artist)
        defer { ShelfStore.shared.stage([], order: .artist) }

        for (size, name) in [(Self.large, "1280x720"), (Self.small, "900x580")] {
            for (record, step) in [(mixtape, "1-shelf-send-button"), (single, "1-shelf-song"), (album, "1-shelf-album"),
                                   (waiting, "1-shelf-album-waiting")] {
                try await openShelf(size, pulling: record.id, as: "\(step)-\(name)")
            }
        }
    }

    /// The shelf as it's staged, open over the deck.
    private func openShelf(_ size: CGSize, pulling pulled: String? = nil, as name: String) async throws {
        let rig = ShelfRig(size, pulling: pulled)
        try await Task.sleep(for: .seconds(1.2))
        try await save(rig.camera(), name)
    }

    // MARK: From friends

    @Test func friends() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("gift-covers-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let records = try GiftSamples.friends().enumerated().map { index, record in
            let file = folder.appendingPathComponent("\(index).png")
            let tiff = try #require(Self.cover(index * 5 + 2).tiffRepresentation)
            try #require(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])).write(to: file)
            SpinePalette.shared.prime(fileURL: file.absoluteString)
            var record = record
            record.artworkURL = file.absoluteString
            return record
        }
        let mei = try #require(records.first { $0.title == GiftSamples.mei.card.label })
        defer { ShelfStore.shared.stage([], order: .artist) }
        for (size, name) in [(Self.large, "1280x720"), (Self.small, "900x580")] {
            ShelfStore.shared.stage([], friends: records, order: .recent, source: .friends)
            try await openShelf(size, as: "friends/1-from-friends-\(name)")
            try await openShelf(size, pulling: mei.id, as: "friends/3-pulled-out-\(name)")
            ShelfStore.shared.stage([], friends: records, order: .artist, source: .friends)
            try await openShelf(size, as: "friends/1-from-friends-a-z-\(name)")
            ShelfStore.shared.stage([], order: .recent, source: .friends)
            try await openShelf(size, as: "friends/2-empty-\(name)")

            let rig = TourRig(size: size)
            _ = try await land(rig)
            rig.gifts.arrival?.pull()
            #expect(try await rig.wait { rig.gifts.arrival?.stage == .open })
            try await rig.settle(1)
            try await save(rig.camera(), "friends/4-arrived-\(name)")
        }
    }

    /// A made-up cover.
    private static func cover(_ index: Int) -> NSImage {
        NSImage(size: NSSize(width: 544, height: 544), flipped: false) { rect in
            let hue = CGFloat(index * 37 % 100) / 100
            NSColor(hue: hue, saturation: 0.55, brightness: 0.36, alpha: 1).setFill()
            rect.fill()
            NSColor(hue: (hue + 0.08).truncatingRemainder(dividingBy: 1), saturation: 0.5, brightness: 0.82, alpha: 1).setFill()
            NSBezierPath(ovalIn: NSRect(x: 120 + index * 13 % 200, y: 150, width: 300, height: 300)).fill()
            NSColor(white: 0.95, alpha: 0.9).setFill()
            NSRect(x: 0, y: 96, width: 544, height: 10).fill()
            return true
        }
    }

    // MARK: The keep button's menu

    /// What the real menu has in it when it opens, drawn as a picture (a menu
    /// itself is only ever drawn on the screen).
    @Test func keepMenu() async throws {
        let titles = try await KeepMenu(album: KeepMenu.album).titles()
        let headings = ["This song", "Its album", "Up next", "Send to a Friend"]
        let picture = VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(titles.enumerated()), id: \.offset) { index, title in
                let heading = headings.contains(title)
                if heading, index > 0 { Divider().padding(.horizontal, 10).padding(.vertical, 5) }
                Text(title)
                    .font(.system(size: heading ? 11 : 13, weight: heading ? .semibold : .regular))
                    .foregroundStyle(.white.opacity(heading ? 0.5 : 0.92))
                    .padding(.horizontal, 14)
                    .frame(height: heading ? 19 : 22)
            }
        }
        .padding(.vertical, 6)
        .fixedSize()
        .background(RoundedRectangle(cornerRadius: 9).fill(Color(white: 0.17)))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(0.16), lineWidth: 1))
        .padding(24)
        .background(Color(red: 0.09, green: 0.04, blue: 0.035))
        .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: picture)
        renderer.scale = 2
        let cg = try #require(renderer.cgImage)
        let file = URL(fileURLWithPath: out).appendingPathComponent("0-keep-menu-entries.png")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try #require(NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])).write(to: file)
    }

    // MARK: Pressing it

    @Test func pressing() async throws {
        for (size, name) in [(Self.large, "1280x720"), (Self.small, "900x580")] {
            let rig = TourRig(size: size)
            try await rig.play()
            let press = GiftSamples.press(GiftSamples.mei)
            (press.to, press.from, press.note) = (GiftSamples.mei.card.to, GiftSamples.mei.card.from, GiftSamples.mei.card.note)
            rig.gifts.press(press)
            try await rig.settle(0.8)
            try await save(rig.camera(), "2-pressing-\(name)")
            press.press()
            try await rig.settle(0.6)
            try await save(rig.camera(), "2-pressing-copied-\(name)")

            let chinese = TourRig(size: size), other = GiftSamples.press(GiftSamples.chinese)
            try await chinese.play()
            (other.to, other.from, other.note) = (GiftSamples.chinese.card.to, GiftSamples.chinese.card.from, GiftSamples.chinese.card.note)
            chinese.gifts.press(other)
            try await chinese.settle(0.8)
            try await save(chinese.camera(), "2-pressing-chinese-\(name)")
        }
        // One song, and an album.
        for (size, name) in [(Self.large, "1280x720"), (Self.small, "900x580")] {
            for (record, step) in [(GiftSamples.song(), "song"), (GiftSamples.album(GiftSamples.long(12)), "album")] {
                let rig = TourRig(size: size), press = GiftSamples.press(record)
                try await rig.play()
                (press.to, press.from, press.note) = ("Mei", "Lena", "This one's been going round my head all week. Play it loud.")
                rig.gifts.press(press)
                try await rig.settle(0.8)
                try await save(rig.camera(), "2-pressing-\(step)-\(name)")
            }
        }
        // More songs than a record takes, some not found.
        let rig = TourRig(size: Self.large)
        try await rig.play()
        rig.gifts.findSong = { _, _ in nil }
        let press = GiftSamples.press(GiftSamples.long(38), missing: [4, 11])
        press.label = "The very last night bus home"
        (press.to, press.from) = ("Grandma Rosalind", "Everyone at home")
        press.note = "One\nTwo\nThree\nFour\nFive, the last line of a long list\nSix"
        rig.gifts.press(press)
        try await rig.settle(0.8)
        try await save(rig.camera(), "2-pressing-long-1280x720")
    }

    /// The names: ordinary, long, in Chinese and Korean, and too long for their halves.
    @Test func names() async throws {
        let names = [("short", "Mei", "Lena"), ("long", "Grandma Rosalind", "Everyone at home"), ("chinese", "小美", "阿樂"),
                     ("korean", "할머니와 할아버지", "서연이"), ("too-long", "WWWWWWWWWWWWWWWW", "MMMMMMMMMMMMMMMM"), ("none", "", "")]
        for (size, window) in [(Self.large, "1280x720"), (Self.small, "900x580"), (CGSize(width: 1728, height: 1117), "1728x1117")] {
            for (name, to, from) in names {
                let rig = TourRig(size: size), press = GiftSamples.press(GiftSamples.mei)
                try await rig.play()
                (press.to, press.from, press.note) = (to, from, GiftSamples.mei.card.note)
                rig.gifts.press(press)
                try await rig.settle(0.8)
                try await save(rig.camera(), "names/\(name)-\(window)")
            }
        }
    }

    /// The longest names, everywhere they're seen.
    @Test func longNames() async throws {
        defer { ShelfStore.shared.stage([], order: .artist) }
        for (name, to, from) in GiftSamples.longNames {
            let chinese = name.hasPrefix("zh"), korean = name.hasPrefix("ko")
            var gift = chinese ? GiftSamples.chinese : GiftSamples.mei
            if korean { (gift.card.label, gift.card.note) = ("심야 버스에서 듣는 노래", "비 오던 그 주에 모아 둔 노래야. 불 끄고 들어 줘.") }
            (gift.card.to, gift.card.from) = (to, from)
            #expect(gift == gift.tidied())

            let pressing = TourRig(size: Self.large), press = GiftSamples.press(gift)
            try await pressing.play()
            (press.label, press.to, press.from, press.note) = (gift.card.label, to, from, gift.card.note)
            pressing.gifts.press(press)
            try await pressing.settle(0.8)
            try await save(pressing.camera(), "long/pressing-\(name)")
            press.press()
            try await pressing.settle(0.6)
            try await save(pressing.camera(), "long/copied-\(name)")

            let coming = TourRig(size: Self.large)
            _ = try await land(coming, gift)
            try await save(coming.camera(), "long/mailer-\(name)")
            coming.gifts.arrival?.pull()
            #expect(try await coming.wait { coming.gifts.arrival?.stage == .open })
            try await coming.settle(1)
            try await save(coming.camera(), "long/opened-\(name)")
        }
        // On the shelf, among ordinary ones.
        let friends = GiftSamples.friends(), longs = GiftSamples.longNames.enumerated().map { index, one in
            var gift = GiftSamples.long(index + 2)
            let label = ["Songs for the night bus", "深夜巴士", "심야 버스에서 듣는 노래"][index / 3]
            gift.card = GiftCard(label: index == 2 ? "" : label, to: one.to, from: one.from, note: GiftSamples.mei.card.note)
            var record = gift.record(at: .now.addingTimeInterval(-Double(index) * 86_400))
            record.sealed = index == 5 ? true : nil
            return record
        }
        for (size, name) in [(Self.large, "1280x720"), (Self.small, "900x580")] {
            ShelfStore.shared.stage([], friends: longs + friends, order: .recent, source: .friends)
            try await openShelf(size, as: "long/shelf-\(name)")
            for index in [1, 2, 8] { try await openShelf(size, pulling: longs[index].id, as: "long/pulled-\(GiftSamples.longNames[index].name)-\(name)") }
        }
    }

    /// The hardest names, on the pressing screen; and a full screen.
    @Test func hardTitles() async throws {
        let titles = ["Hi", "Pneumonoultramicroscopicsilico", "The very last night bus home 2", "夜班车上听的歌", "Mei 的深夜巴士 mix", "Party 🎉 time",
                      "심야 버스에서 듣는 노래", "2026", ""]
        for (size, name) in [(Self.large, "1280x720"), (Self.small, "900x580")] {
            for (index, title) in titles.enumerated() {
                let rig = TourRig(size: size), press = GiftSamples.press(GiftSamples.mei)
                try await rig.play()
                (press.label, press.to, press.from) = (title, "Mei", "Lena")
                rig.gifts.press(press)
                try await rig.settle(0.8)
                try await save(rig.camera(), "titles/\(index)-\(name)")
            }
        }
        let rig = TourRig(size: CGSize(width: 1728, height: 1117)), press = GiftSamples.press(GiftSamples.mei)
        try await rig.play()
        (press.to, press.from, press.note) = (GiftSamples.mei.card.to, GiftSamples.mei.card.from, GiftSamples.mei.card.note)
        rig.gifts.press(press)
        try await rig.settle(0.8)
        try await save(rig.camera(), "2-pressing-1728x1117")
    }

    // MARK: Coming in

    @Test func arriving() async throws {
        for (size, name) in [(Self.large, "1280x720"), (Self.small, "900x580")] {
            let rig = TourRig(size: size)
            _ = try await land(rig)
            try await save(rig.camera(), "3-mailer-landed-\(name)")

            rig.gifts.arrival?.pull()
            #expect(try await rig.wait { rig.gifts.arrival?.stage == .open })
            try await rig.settle(1)
            try await save(rig.camera(), "5-opened-\(name)")
        }
    }

    /// The opening, moment by moment: each a new arrival, let run until then
    /// and held still for its picture. Ten of the strip coming off, then the
    /// rest of it.
    @Test func opening() async throws {
        typealias Pace = GiftArrival.Pace
        let end = Pace.tear + Pace.lift + Pace.spread + Pace.out
        let tear = (0..<10).map { Pace.tear * Double($0) / 9 }
        let rest = (1...9).map { Pace.tear + (end - Pace.tear) * Double($0) / 9 }
        var moments = (tear + rest).enumerated().map { index, moment in
            (moment, String(format: "opening-1280x720/%02d-%.2fs", index, moment))
        }
        moments.append((Pace.tear * 0.5, "4-mailer-half-open-1280x720"))
        for (moment, name) in moments {
            let rig = TourRig(size: Self.large)
            let view = try await land(rig)
            let began = CACurrentMediaTime()
            rig.gifts.arrival?.pull()
            view.root.speed = 0 // (held from the start, then put at the moment itself)
            view.root.timeOffset = began + moment
            try await Task.sleep(for: .seconds(min(moment, 1))) // (the words under it fade by the clock)
            try await save(rig.camera(), name)
        }
    }

    /// Held part way by the pointer.
    @Test func pulledByHand() async throws {
        for (size, name) in [(Self.large, "1280x720"), (Self.small, "900x580")] {
            let rig = TourRig(size: size)
            let view = try await land(rig)
            let tab = CGPoint(x: view.mailerFrame.maxX - 20, y: view.mailerFrame.minY + 50)
            view.take(tab)
            view.pull(to: CGPoint(x: tab.x - view.mailerFrame.width * 0.35, y: tab.y))
            try await rig.settle(0.2)
            try await save(rig.camera(), "4-pulled-by-hand-\(name)")
        }
    }

    /// Nothing but a name on it, words in Chinese, and one that's lost.
    @Test func others() async throws {
        for (gift, name) in [(GiftSamples.bare, "bare"), (GiftSamples.chinese, "chinese")] {
            let rig = TourRig(size: Self.large, still: true)
            _ = try await land(rig, gift)
            try await save(rig.camera(), "other-\(name)-landed")
            rig.gifts.arrival?.pull()
            #expect(try await rig.wait { rig.gifts.arrival?.stage == .open })
            try await rig.settle(0.8)
            try await save(rig.camera(), "other-\(name)-opened")
        }
        for (link, name) in [("1.oops", "lost"), ("7.abc.def", "newer")] {
            let rig = TourRig(size: Self.large)
            try await rig.play()
            rig.gifts.receive([try #require(URL(string: "vinyl33://gift#" + link))])
            rig.gifts.start()
            #expect(try await rig.wait { rig.gifts.arrival != nil })
            try await rig.settle(0.8)
            try await save(rig.camera(), "other-\(name)")
        }
    }

    private func land(_ rig: TourRig, _ gift: Gift = GiftSamples.mei) async throws -> MailerView {
        try await rig.play()
        rig.gifts.receive([try #require(URL(string: GiftLink.appLink(for: gift)))])
        rig.gifts.start()
        #expect(try await rig.wait { rig.gifts.arrival?.stage == .sealed })
        try await rig.settle(0.8)
        return try #require(rig.mailer)
    }

    // MARK: On the turntable

    @Test func playing() async throws {
        for (size, name) in [(Self.large, "1280x720"), (Self.small, "900x580")] {
            let rig = TourRig(size: size)
            try await rig.play()
            let song = GiftSamples.mei.songs[1]
            (rig.state.title, rig.state.artist, rig.state.written) = (song.title, song.artist, GiftSamples.mei.record().face)
            try await rig.settle(1.2)
            try await save(rig.camera(), "6-playing-\(name)")
        }
    }
}
