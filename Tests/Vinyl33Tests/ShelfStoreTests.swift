import AppKit
import Foundation
import Testing
@testable import Vinyl33

/// A folder of its own per test, gone afterwards (never the real shelf).
private final class TempFolder {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("Vinyl33Tests-\(UUID().uuidString)", isDirectory: true)
    var shelf: URL { url.appendingPathComponent("shelf.json") }

    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }

    func files() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: url.path).sorted()
    }
}

private let day = Date(timeIntervalSince1970: 1_765_000_000)

private func song(_ title: String, _ artist: String, _ videoId: String?, added: Date = day) -> ShelfRecord {
    ShelfRecord(title: title, artist: artist, videoId: videoId,
                artworkURL: "https://lh3.googleusercontent.com/\(title)=w544-h544", addedAt: added)
}

private func album(_ title: String, _ artist: String, id: String, tracks: [(String, String)]) -> ShelfRecord {
    ShelfRecord(title: title, artist: artist, videoId: nil, artworkURL: "", addedAt: day,
                kind: .album,
                tracks: tracks.map { ShelfTrack(title: $0.0, artist: artist, videoId: $0.1, duration: "3:00") },
                collectionId: id, coverChecked: true, songsCheck: ShelfRecord.songsCheckVersion)
}

private func mixtape(_ title: String, id: String) -> ShelfRecord {
    ShelfRecord(title: title, artist: "", videoId: nil, artworkURL: "", addedAt: day, kind: .mixtape,
                tracks: [ShelfTrack(title: "Nights", artist: "Frank Ocean", videoId: "r4l9bFqgMaQ", duration: "5:07")],
                collectionId: id)
}

private let ram = album("Random Access Memories", "Daft Punk", id: "MPREb_ram",
                        tracks: [("Give Life Back to Music", "IluRBvnYMoY"), ("Get Lucky", "h5EofwRzit0")])

// MARK: - On disk

@MainActor @Suite struct ShelfStoreDiskTests {
    @Test func savedRecordsComeBackAsTheyWere() throws {
        let folder = try TempFolder()
        let store = ShelfStore(folder: folder.url, checksAlbums: false)
        let records = [song("Dreams", "Fleetwood Mac", "mrZRURcb1cM"), ram, mixtape("Late night", id: "mix-1")]
        for record in records { store.add(record) }

        let reopened = ShelfStore(folder: folder.url, checksAlbums: false)
        #expect(reopened.records == records)
    }

    @Test func aDamagedFileIsKeptAsideNotWrittenOver() throws {
        let folder = try TempFolder()
        let damaged = Data(#"[{"addedAt":"2026-11-02T09:15:00Z","artist":"Fleetwood Mac","title":"Dre"#.utf8)
        try damaged.write(to: folder.shelf)

        let store = ShelfStore(folder: folder.url, checksAlbums: false)
        #expect(store.records.isEmpty)
        let aside = try #require(try folder.files().first { $0.hasPrefix("shelf.unreadable-") })
        #expect(aside.hasSuffix(".json"))
        #expect(try Data(contentsOf: folder.url.appendingPathComponent(aside)) == damaged)

        // Keeping a song now starts a new shelf; the damaged one is still there.
        store.add(song("So What", "Miles Davis", nil))
        #expect(ShelfStore(folder: folder.url, checksAlbums: false).records.map(\.title) == ["So What"])
        #expect(try Data(contentsOf: folder.url.appendingPathComponent(aside)) == damaged)
    }

    @Test func aShelfSavedByThisVersionLoads() throws {
        let folder = try TempFolder()
        let url = try #require(Bundle.module.url(forResource: "shelf_v1", withExtension: "json",
                                                 subdirectory: "Fixtures"))
        try FileManager.default.copyItem(at: url, to: folder.shelf)

        let records = ShelfStore(folder: folder.url, checksAlbums: false).records
        #expect(records.map(\.title) == ["Dreams", "Random Access Memories", "Late night radio", "So What"])
        #expect(records.map(\.id) == ["mrZRURcb1cM", "album:MPREb_RandomAccess1",
                                      "mixtape:6F1C2B9E-3D4A-4C8B-9A61-2E7F0D5B8C13", "so what|miles davis"])
        #expect(records[0].isSong) // saved before kinds: a song
        #expect(records[1].tracks?[1].musicVideoId == "5NV6Rdv1a3I")
        #expect(records[1].songsCurrent)
        #expect(try folder.files() == ["shelf.json"]) // read, not set aside
    }

    @Test func importedRecordsAreSaved() throws {
        let folder = try TempFolder()
        let store = ShelfStore(folder: folder.url, checksAlbums: false)
        store.add(song("Dreams", "Fleetwood Mac", "mrZRURcb1cM"))

        let added = store.importRecords([song("Dreams", "Fleetwood Mac", "mrZRURcb1cM"), ram])
        #expect(added == 1)
        #expect(ShelfStore(folder: folder.url, checksAlbums: false).records.map(\.title)
                    == ["Dreams", "Random Access Memories"])
        #expect(store.importRecords([ram]) == 0)
    }
}

// MARK: - Export / import

@Suite struct ShelfTransferTests {
    @Test func anExportReadsBack() throws {
        var fromLibrary = album("Discovery", "Daft Punk", id: "MPREb_disc", tracks: [])
        fromLibrary.fromLibrary = true
        let records = [song("Dreams", "Fleetwood Mac", "mrZRURcb1cM"), ram, mixtape("Late night", id: "mix-1")]
        let data = try ShelfTransfer.export(records + [fromLibrary], at: day)

        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["app"] as? String == "Vinyl 33⅓")
        #expect(json["format"] as? Int == ShelfTransfer.format)
        #expect(try ShelfTransfer.records(from: data) == records) // the library's albums aren't exported
    }

    @Test func aPlainShelfFileIsTakenToo() throws {
        let data = try ShelfStore.coder().0.encode([ram])
        #expect(try ShelfTransfer.records(from: data) == [ram])
    }

    @Test func otherFilesAreTurnedAway() throws {
        for text in [#"{"name":"not a shelf"}"#, "[1, 2, 3]", "plain text",
                     #"{"app":"Other","format":1,"exportedAt":"2026-12-01T00:00:00Z","records":[]}"#] {
            #expect(throws: ShelfTransfer.Failure.notAShelf) {
                try ShelfTransfer.records(from: Data(text.utf8))
            }
        }
    }

    @Test func aNewerFormatSaysSo() throws {
        var file = ShelfTransfer.File(app: ShelfTransfer.app, format: ShelfTransfer.format + 1,
                                      exportedAt: day, records: [])
        file.records = [ram]
        let data = try ShelfStore.coder().0.encode(file)
        #expect(throws: ShelfTransfer.Failure.newer(ShelfTransfer.format + 1)) {
            try ShelfTransfer.records(from: data)
        }
    }

    @Test func recordsAlreadyOnAreLeftAsTheyAre() {
        let mine = song("Dreams", "Fleetwood Mac", "mrZRURcb1cM", added: day)
        var theirs = mine
        theirs.addedAt = day.addingTimeInterval(86_400)
        theirs.artworkURL = "elsewhere"
        let (merged, added) = ShelfTransfer.merge([theirs, song("So What", "Miles Davis", nil)], into: [mine])
        #expect(added == 1)
        #expect(merged.map(\.title) == ["Dreams", "So What"])
        #expect(merged[0] == mine)
    }

    @Test func theSameSongWithoutItsVideoIsStillTheSame() {
        let (merged, added) = ShelfTransfer.merge([song("dreams", "Fleetwood Mac", nil)],
                                                  into: [song("Dreams", "Fleetwood Mac", "mrZRURcb1cM")])
        #expect(added == 0)
        #expect(merged.count == 1)
    }

    @Test func aSongOnAShelvedAlbumIsntAddedAgain() {
        let (merged, added) = ShelfTransfer.merge([song("Get Lucky", "Daft Punk", "h5EofwRzit0")], into: [ram])
        #expect(added == 0)
        #expect(merged == [ram])
    }

    @Test func anImportedAlbumTakesInItsSinglesAndNothingElse() {
        let lucky = song("Get Lucky", "Daft Punk", "h5EofwRzit0")
        let dreams = song("Dreams", "Fleetwood Mac", "mrZRURcb1cM")
        let mix = mixtape("Late night", id: "mix-1")
        let (merged, added) = ShelfTransfer.merge([ram], into: [lucky, dreams, mix])
        #expect(added == 1)
        #expect(merged.map(\.id) == [dreams.id, mix.id, ram.id])
    }

    @Test func mixtapesAndAlbumsMatchByTheirOwnId() {
        let (merged, added) = ShelfTransfer.merge(
            [mixtape("Late night", id: "mix-1"), mixtape("Late night", id: "mix-2"), ram],
            into: [mixtape("Late night", id: "mix-1"), ram])
        #expect(added == 1)
        #expect(merged.map(\.id) == ["mixtape:mix-1", "album:MPREb_ram", "mixtape:mix-2"])
    }

    @Test func importedRecordsAreKeptHereNotInTheLibrary() {
        var fromLibrary = album("Discovery", "Daft Punk", id: "MPREb_disc", tracks: [])
        fromLibrary.fromLibrary = true
        let (merged, _) = ShelfTransfer.merge([fromLibrary, song("", "Nobody", nil)], into: [])
        #expect(merged.count == 1) // the untitled one is skipped
        #expect(merged[0].fromLibrary == nil)
    }
}

@MainActor @Suite struct ShelfMenuTests {
    @Test func fileMenuExportsAndImportsTheShelf() throws {
        let main = MainMenu.build().main
        let file = try #require(main.items.first { $0.title == "File" }?.submenu)
        #expect(file.items.map(\.title) == ["Export Shelf…", "Import Shelf…"])
        #expect(file.items.map(\.action) == [#selector(AppDelegate.exportShelf(_:)),
                                             #selector(AppDelegate.importShelf(_:))])
    }
}
