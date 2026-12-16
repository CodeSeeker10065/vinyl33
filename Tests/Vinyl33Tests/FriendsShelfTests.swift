import AppKit
import SwiftUI
import Testing
import WebKit
@testable import Vinyl33

/// The shelf over the deck in a window that's never shown.
@MainActor
final class ShelfRig {
    let gifts = GiftPost(store: .shared)
    let hosting: NSHostingView<AnyView>
    private let window: NSWindow
    let size: CGSize

    init(_ size: CGSize = CGSize(width: 1280, height: 720), pulling pulled: String? = nil) {
        _ = NSApplication.shared
        self.size = size
        let state = PlayerState()
        (state.title, state.artist, state.isPlaying) = ("Slow Rotation", "Nova Lane", true)
        (state.position, state.duration, state.fetchedAt, state.artwork) = (292, 332, .now, WhatsNewRenderTests.cover)
        let controller = PlayerController(state: state, bridge: WebBridge(webView: WKWebView(frame: .zero)), history: HistoryStore())
        let gifts = gifts
        gifts.isFullWindow = { true }
        gifts.prefersReducedMotion = { true }
        hosting = NSHostingView(rootView: AnyView(
            ZStack {
                VinylView(state: state, history: HistoryStore(), commands: controller, onBrowse: {}, onChangeMode: { _ in },
                          initialShowShelf: true, initialShelfPull: pulled)
                GiftLayer(gifts: gifts)
            }
            .environment(gifts).environment(\.colorScheme, .dark)))
        hosting.frame = CGRect(origin: .zero, size: size)
        window = NSWindow(contentRect: hosting.frame, styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = hosting // never ordered front
        hosting.layoutSubtreeIfNeeded()
    }

    func camera() -> TourRig.Camera? { hosting.layer.flatMap { TourRig.Camera($0, size: size) } }
}

private let day = Date(timeIntervalSince1970: 1_765_000_000)

@MainActor @Suite struct FriendsStoreTests {
    private final class Folder {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("friends-\(UUID().uuidString)")
        init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        deinit { try? FileManager.default.removeItem(at: url) }

        func records(_ name: String) throws -> [ShelfRecord] {
            try ShelfStore.coder().1.decode([ShelfRecord].self, from: Data(contentsOf: url.appendingPathComponent(name)))
        }
        func write(_ records: [ShelfRecord], to name: String) throws {
            try ShelfStore.coder().0.encode(records).write(to: url.appendingPathComponent(name))
        }
        @MainActor func store() -> ShelfStore { ShelfStore(folder: url, checksAlbums: false) }
    }

    /// The listener's own shelf is on this Mac too.
    @Test func testsNeverTouchTheRealShelf() { #expect(ShelfStore.shared.isInMemory) }

    @Test func itsInItsFileStraightAway() throws {
        let folder = try Folder(), store = folder.store()
        #expect(store.receive(GiftSamples.mei))
        #expect(store.receive(GiftSamples.mei)) // its link again
        #expect(try folder.records("friends.json").map(\.sealed) == [true])
        store.opened(GiftSamples.mei)
        #expect(store.receive(GiftSamples.mei)) // and again: it isn't sealed up
        let reopened = folder.store()
        #expect(reopened.friends.map(\.id) == store.friends.map(\.id) && reopened.friends[0].sealed == nil)
        #expect(reopened.friends[0].gift == GiftSamples.mei.card)
        reopened.remove(reopened.friends[0])
        #expect(folder.store().friends.isEmpty)
    }

    /// Kept on My shelf, as they were at first.
    @Test func onesKeptOnMyShelfMoveOverOnce() throws {
        let folder = try Folder()
        let song = GiftSamples.song(), mixtape = GiftSamples.mixtape(GiftSamples.mei)
        let mei = GiftSamples.mei.record(at: day), chinese = GiftSamples.chinese.record(at: day)
        try folder.write([song, mei, mixtape, chinese], to: "shelf.json")
        try folder.write([chinese], to: "friends.json") // (one got there, then the app was quit)
        for _ in 0..<2 {
            let store = folder.store()
            #expect(store.records == [song, mixtape] && store.friends == [chinese, mei])
            #expect(try folder.records("shelf.json") == [song, mixtape] && folder.records("friends.json") == [chinese, mei])
        }
    }

    /// friends.json can't be written: they stay where they were until it can.
    @Test func noneIsLostWhenTheyCantBeMoved() throws {
        let folder = try Folder(), friends = folder.url.appendingPathComponent("friends.json")
        let mei = GiftSamples.mei.record(at: day), song = GiftSamples.song()
        try folder.write([mei], to: "shelf.json")
        try FileManager.default.createDirectory(at: friends.appendingPathComponent("in the way"), withIntermediateDirectories: true)
        // (A folder there can't be read either, and is moved aside: put back.)
        let store = folder.store()
        try? FileManager.default.removeItem(at: friends)
        try FileManager.default.createDirectory(at: friends.appendingPathComponent("in the way"), withIntermediateDirectories: true)
        #expect(!store.receive(GiftSamples.chinese))
        store.add(song)
        #expect(try folder.records("shelf.json").filter { $0.gift != nil }.map(\.title) == [mei.title, "深夜巴士"])
        try FileManager.default.removeItem(at: friends)
        #expect(store.receive(GiftSamples.chinese)) // tried again
        #expect(try folder.records("shelf.json") == [song] && folder.records("friends.json").count == 2)
    }

    @Test func newestFirstUntilItsChanged() {
        let store = ShelfStore(folder: nil, checksAlbums: false)
        store.stage([GiftSamples.song()], friends: GiftSamples.friends(), order: .artist)
        #expect(store.shown.count == 1 && store.sortOrder == .artist)
        store.source = .friends
        #expect(store.sortOrder == .recent && store.sorted.first?.title == "Happy birthday!!" && store.shown.count == 8)
        store.sortOrder = .artist // by who it's from
        #expect(store.sorted.map { $0.sender ?? "" } == ["", "Grandma Rosalind", "Ines", "Lena", "Noor", "Ravi", "Theo", "阿樂"])
        #expect(store.sorted.map(\.letter) == ["A", "G", "I", "L", "N", "R", "T", "#"])
        store.source = .mine
        #expect(store.sortOrder == .artist)
    }

    // MARK: Exported and imported

    @Test func exportedAndImportedWithTheRest() throws {
        let mine = [GiftSamples.song(), GiftSamples.mixtape(GiftSamples.mei)], friends = GiftSamples.friends()
        let data = try ShelfTransfer.export(mine, friends: friends, at: day)
        let store = ShelfStore(folder: nil, checksAlbums: false)
        #expect(store.importRecords(try ShelfTransfer.records(from: data)) == 10)
        #expect(store.records == mine && store.friends == friends) // the sealed one still sealed
        #expect(store.importRecords(try ShelfTransfer.records(from: data)) == 0)
    }

    /// Vinyl 33⅓ 1.1.12 reads an export: the records it knows, none of them a
    /// friend's with the note gone. (Its own shelf.json never has them in it.)
    @Test func anOlderAppTakesTheRest() throws {
        struct Old: Decodable { var app: String, format: Int, exportedAt: Date, records: [ShelfRecord] }
        let data = try ShelfTransfer.export([GiftSamples.song()], friends: GiftSamples.friends(), at: day)
        let old = try ShelfStore.coder().1.decode(Old.self, from: data)
        #expect(old.format == 1 && old.records == [GiftSamples.song()])
        // With none from friends it's the file it always was.
        #expect(!String(decoding: try ShelfTransfer.export([GiftSamples.song()]), as: UTF8.self).contains("friends"))
    }

    /// Exports and shelf.json files with friends' among the rest.
    @Test func onesAmongTheRestGoToTheirOwnSide() throws {
        let song = GiftSamples.song(), mei = GiftSamples.mei.record(at: day)
        for data in [try ShelfTransfer.export([song, mei], at: day), try ShelfStore.coder().0.encode([song, mei])] {
            let store = ShelfStore(folder: nil, checksAlbums: false)
            #expect(store.importRecords(try ShelfTransfer.records(from: data)) == 2)
            #expect(store.records == [song] && store.friends == [mei])
        }
    }

    /// A file can be written by anyone, as a link can.
    @Test func importedOnesAreCheckedAsLinksAre() throws {
        var bad = GiftSamples.mei.record(at: day)
        bad.tracks?[0].videoId = "');alert(1)"
        bad.tracks?[1].title = String(repeating: "x", count: 5_000)
        bad.gift?.note = String(repeating: "y", count: 5_000)
        var empty = GiftSamples.chinese.record(at: day)
        empty.tracks = nil
        let store = ShelfStore(folder: nil, checksAlbums: false)
        #expect(store.importRecords([bad, empty]) == 1)
        let record = try #require(store.friends.first)
        #expect(record.songs.count == 7 && record.songs[0].title.count == Gift.Room.title && record.gift?.note.count == Gift.Room.note)
        #expect(record.collectionId == Gift(record)?.shelfId)
    }
}

// MARK: - Their side of the shelf

extension SharedShelf {
    @MainActor @Suite struct FriendsShelfTests {
        private func wait(until done: () -> Bool) async throws -> Bool {
            let end = Date.now.addingTimeInterval(60)
            while !done(), Date.now < end { try await Task.sleep(for: .milliseconds(20)) }
            return done()
        }

        private func model() -> ShelfModel {
            ShelfModel(commands: PlayerController(state: PlayerState(), bridge: WebBridge(webView: WKWebView(frame: .zero)), history: HistoryStore()),
                       initialPull: nil, onClose: {})
        }

        @Test func deletingAsksOnce() async throws {
            let friends = GiftSamples.friends()
            ShelfStore.shared.stage([], friends: friends, order: .recent, source: .friends)
            defer { ShelfStore.shared.stage([], order: .artist) }
            let shelf = model()
            shelf.pull(friends[2])
            shelf.askFirst()
            #expect(shelf.isAsking && ShelfStore.shared.friends.count == 8)
            shelf.stopAsking()
            #expect(!shelf.isAsking && shelf.pulled == friends[2])
            shelf.askFirst()
            shelf.putBack()
            shelf.pull(friends[3]) // another one: not asked yet
            #expect(!shelf.isAsking)
            shelf.askFirst()
            shelf.takeOff()
            #expect(try await wait { ShelfStore.shared.friends.count == 7 })
            #expect(!ShelfStore.shared.contains(friends[3]) && shelf.pulled == nil)
        }

        /// While one plays, the keep button is for the song and its album, as ever.
        @Test func theKeepButtonKeepsTheSongAllTheSame() {
            let store = ShelfStore.shared, mei = GiftSamples.mei.record(at: day), song = GiftSamples.song()
            store.stage([], friends: [mei], order: .artist)
            defer { store.stage([], order: .artist) }
            #expect(store.record(title: song.title, artist: song.artist, videoId: song.videoId) == nil)
            store.add(song)
            #expect(store.records == [song] && store.friends == [mei])
            store.remove(song)
            store.add(GiftSamples.album(GiftSamples.long(12)))
            #expect(store.records.map(\.kind) == [.album] && store.friends == [mei])
        }

        @Test func aSealedOneIsOpenedNotPulledOut() {
            let friends = GiftSamples.friends(), shelf = model()
            var opened: [ShelfRecord] = []
            shelf.openParcel = { opened.append($0) }
            shelf.pick(friends[6])
            #expect(opened == [friends[6]] && shelf.pulled == nil)
            shelf.pick(friends[5])
            #expect(opened.count == 1 && shelf.pulled == friends[5])
        }

        /// Its parcel lands, the shelf makes way, and it's back once the
        /// parcel is put away again; not when it's played.
        @Test func theShelfMakesWayAndComesBack() async throws {
            var record = GiftSamples.mei.record(at: day)
            record.sealed = true
            ShelfStore.shared.stage([], friends: [record], order: .recent, source: .friends)
            defer { ShelfStore.shared.stage([], order: .artist) }
            let rig = ShelfRig()
            for plays in [false, true] {
                #expect(try await wait { ShelfFlight.shared.shelfOpen })
                rig.gifts.open(record)
                #expect(try await wait { rig.gifts.arrival?.stage == .sealed && !ShelfFlight.shared.shelfOpen })
                rig.gifts.arrival?.pull()
                #expect(ShelfStore.shared.friends.first?.sealed == nil)
                #expect(try await wait { rig.gifts.arrival?.stage == .open })
                if plays { rig.gifts.playArrival() } else { rig.gifts.close() }
                #expect(try await wait { rig.gifts.isIdle })
            }
            try await Task.sleep(for: .seconds(0.5))
            #expect(!ShelfFlight.shared.shelfOpen)
        }
    }
}
