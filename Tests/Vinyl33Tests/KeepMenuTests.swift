import AppKit
import SwiftUI
import Testing
import WebKit
@testable import Vinyl33

/// The keep button's menu as AppKit gets it, never shown.
@MainActor
final class KeepMenu {
    let state = PlayerState()
    let gifts = GiftPost(store: ShelfStore(folder: nil, checksAlbums: false))
    let albumBack = AlbumBackModel()
    private let window: NSWindow

    init(album: Album?, kept: [ShelfRecord] = [], gifts sends: Bool = true) {
        _ = NSApplication.shared
        ShelfStore.shared.stage(kept, order: .artist)
        (state.title, state.artist, state.videoId, state.isPlaying) = ("Night Bus Home", "Ida Vale", GiftSamples.id(1), true)
        albumBack.preset(album, for: GiftSamples.id(1))
        albumBack.load(videoId: state.videoId, title: state.title, artist: state.artist)
        let controller = PlayerController(state: state, bridge: WebBridge(webView: WKWebView(frame: .zero)), history: HistoryStore())
        gifts.findSong = { _, _ in nil }
        let button = KeepButton(state: state, commands: controller, albumBack: albumBack).environment(sends ? gifts : nil)
        let hosting = NSHostingView(rootView: button)
        hosting.frame = CGRect(x: 0, y: 0, width: 120, height: 60)
        window = NSWindow(contentRect: hosting.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting // never ordered front
        hosting.layoutSubtreeIfNeeded()
    }

    /// What's in it once it's opened (SwiftUI fills it in then, a moment later).
    func open() async throws -> NSMenu {
        func find(_ view: NSView) -> NSPopUpButton? {
            (view as? NSPopUpButton) ?? view.subviews.lazy.compactMap { find($0) }.first
        }
        let menu = try #require(window.contentView.flatMap(find)?.menu)
        menu.delegate?.menuWillOpen?(menu)
        let end = Date.now.addingTimeInterval(60)
        while !menu.items.contains(where: { !$0.title.isEmpty }), Date.now < end { try await Task.sleep(for: .milliseconds(20)) }
        return menu
    }

    func titles() async throws -> [String] { try await open().items.map(\.title).filter { !$0.isEmpty } }

    func pick(_ title: String) async throws {
        let menu = try await open()
        menu.performActionForItem(at: try #require(menu.items.firstIndex { $0.title == title }))
    }

    static let album = Album(id: "MPREb_madeupalbum", title: "Last Stop", artist: "Ida Vale", meta: ["Album", "12 songs"],
                             tracks: (0..<12).map { index in
                                 AlbumTrack(title: index == 1 ? "Night Bus Home" : GiftSamples.long(12).songs[index].title,
                                            duration: "3:42", videoId: GiftSamples.id(index))
                             })
}

/// What looks at `ShelfStore.shared`, staged: one at a time.
@Suite(.serialized) enum SharedShelf {}

extension SharedShelf {
    @MainActor @Suite struct KeepMenuTests {
        private func sent(_ titles: [String]) -> [String] {
            titles.firstIndex(of: "Send to a Friend").map { Array(titles[($0 + 1)...]) } ?? []
        }

        @Test func offersTheSongItsAlbumAndUpNext() async throws {
            let menu = KeepMenu(album: KeepMenu.album)
            let titles = try await menu.titles()
            #expect(sent(titles) == ["Send “Night Bus Home”", "Send the whole album “Last Stop” · 12 songs", "Send Up next as a mixtape"])
            // What was there is as it was.
            #expect(titles.prefix(6) == ["This song", "Keep “Night Bus Home”", "Its album", "Keep the whole album “Last Stop” · 12 songs",
                                              "Up next", "Keep Up next as a mixtape"])
        }

        @Test func leavesOutAnAlbumThatIsntThere() async throws {
            let single = try await KeepMenu(album: nil).titles(), without = try await KeepMenu(album: nil, gifts: false).titles()
            #expect(sent(single) == ["Send “Night Bus Home”", "Send Up next as a mixtape"])
            #expect(!without.isEmpty && sent(without).isEmpty)
        }

        @Test func sendsTheSong() async throws {
            let menu = KeepMenu(album: nil)
            try await menu.pick("Send “Night Bus Home”")
            let press = try #require(menu.gifts.pressing)
            #expect(press.label == "Night Bus Home" && press.told == "1 song goes with it" && press.canPress)
            #expect(press.gift.songs == [GiftSong(videoId: GiftSamples.id(1), title: "Night Bus Home", artist: "Ida Vale")])
            #expect(ShelfStore.shared.records.isEmpty) // it needn't be on the shelf, and isn't put there
            menu.gifts.close()
        }

        @Test func sendsTheAlbumKeptOrNot() async throws {
            for kept in [false, true] {
                let album = KeepMenu.album
                let record = ShelfRecord(title: album.title, artist: album.artist, videoId: nil, artworkURL: "", addedAt: .now, kind: .album,
                                         tracks: album.tracks.map { ShelfTrack(title: $0.title, artist: album.artist, videoId: $0.videoId, duration: $0.duration) },
                                         collectionId: album.id)
                let menu = KeepMenu(album: kept ? nil : album, kept: kept ? [record] : [])
                try await menu.pick("Send the whole album “Last Stop” · 12 songs")
                let press = try #require(menu.gifts.pressing)
                #expect(press.label == "Last Stop" && press.told == "All 12 songs go with it" && press.gift.songs.count == 12)
                menu.gifts.close()
            }
            ShelfStore.shared.stage([], order: .artist)
        }
    }
}
