import AppKit
import QuartzCore
import SwiftUI
import Testing
import WebKit
@testable import Vinyl33

/// Offscreen renders of a mixtape going to a friend, the whole window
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
        let kept = GiftSamples.mei.record()
        records += [mixtape, kept]
        ShelfStore.shared.stage(records, order: .artist)
        defer { ShelfStore.shared.stage([], order: .artist) }

        for (size, name) in [(Self.large, "1280x720"), (Self.small, "900x580")] {
            for (record, step) in [(mixtape, "1-shelf-send-button"), (kept, "9-shelf-kept")] {
                let state = PlayerState()
                (state.title, state.artist, state.isPlaying, state.artwork) = ("Slow Rotation", "Nova Lane", true, WhatsNewRenderTests.cover)
                (state.position, state.duration, state.fetchedAt) = (292, 332, .now)
                let controller = PlayerController(state: state, bridge: WebBridge(webView: WKWebView(frame: .zero)), history: HistoryStore())
                let hosting = NSHostingView(rootView: VinylView(state: state, history: HistoryStore(), commands: controller, onBrowse: {},
                                                               onChangeMode: { _ in }, initialShowShelf: true, initialShelfPull: record.id)
                    .environment(GiftPost(store: ShelfStore(folder: nil, checksAlbums: false))).environment(\.colorScheme, .dark))
                hosting.frame = CGRect(origin: .zero, size: size)
                let window = NSWindow(contentRect: hosting.frame, styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.appearance = NSAppearance(named: .darkAqua)
                window.contentView = hosting // never ordered front
                hosting.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .seconds(1.2))
                try await save(hosting.layer.flatMap { TourRig.Camera($0, size: size) }, "\(step)-\(name)")
            }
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
            rig.gifts.keepArrival()
            try await rig.settle(0.8)
            try await save(rig.camera(), "5-opened-kept-\(name)")
        }
    }

    /// The opening, moment by moment: each a new arrival, let run until then
    /// and held still for its picture.
    @Test func opening() async throws {
        let end = GiftArrival.Pace.tear + GiftArrival.Pace.spread + GiftArrival.Pace.out
        var moments = (0...11).map { index in
            let moment = end * Double(index) / 11
            return (moment, String(format: "opening-1280x720/%02d-%.2fs", index, moment))
        }
        moments.append((1.15, "4-mailer-half-open-1280x720"))
        for (moment, name) in moments {
            let rig = TourRig(size: Self.large)
            let view = try await land(rig)
            let began = CACurrentMediaTime()
            rig.gifts.arrival?.pull()
            try await Task.sleep(for: .seconds(moment))
            view.root.speed = 0
            view.root.timeOffset = began + moment
            try await save(rig.camera(), name)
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
        let rig = TourRig(size: Self.large)
        try await rig.play()
        rig.gifts.receive([try #require(URL(string: "vinyl33://gift#1.oops"))])
        rig.gifts.start()
        #expect(try await rig.wait { rig.gifts.arrival != nil })
        try await rig.settle(0.8)
        try await save(rig.camera(), "other-lost")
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
            (rig.state.title, rig.state.artist, rig.state.written) = (song.title, song.artist, GiftSamples.mei.card)
            try await rig.settle(1.2)
            try await save(rig.camera(), "6-white-label-playing-\(name)")
        }
    }
}
