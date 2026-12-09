import Foundation

extension ShelfStore {
    /// Headless snapshot (debug): a made-up shelf, in memory only. Some
    /// covers come from macOS's own user pictures (so the spine colours get
    /// worked out from real images); the rest have none, so the
    /// placeholders show. `deck-shelved` puts the deck's song on it.
    /// Returns the record to pull out, if any.
    static func stageSnapshot(_ view: String, title: String, artist: String) -> String? {
        let pictures = "/Library/User Pictures/"
        func cover(_ name: String) -> String {
            let path = pictures + name + ".heic"
            return FileManager.default.fileExists(atPath: path)
                ? URL(fileURLWithPath: path).absoluteString : ""
        }
        let list: [(String, String, String)] = [
            ("Dreams", "Fleetwood Mac", "Animals/Parrot"),
            ("The Less I Know the Better", "Tame Impala", "Flowers/Dahlia"),
            ("Nights", "Frank Ocean", "Flowers/Yellow Daisy"),
            ("So What", "Miles Davis", "Instruments/Piano"),
            ("Here Comes the Sun", "The Beatles", ""),
            ("Get Lucky", "Daft Punk", "Fun/Medal"),
            ("One More Time", "Daft Punk", ""),
            ("Weird Fishes", "Radiohead", "Flowers/Poppy"),
            ("Karma Police", "Radiohead", ""),
            ("Midnight City", "M83", "Nature/Earth"),
            ("Electric Feel", "MGMT", ""),
            ("Redbone", "Childish Gambino", "Animals/Zebra"),
            ("Alright", "Kendrick Lamar", ""),
            ("Back to Black", "Amy Winehouse", "Flowers/Red Rose"),
            ("Time", "Pink Floyd", ""),
            ("Sunflower", "Rex Orange County", "Flowers/Sunflower"),
            ("Like JENNIE", "JENNIE", "Instruments/Turntable"),
            ("EARFQUAKE", "Tyler, The Creator", ""),
            ("Pink + White", "Frank Ocean", ""),
            ("A Case of You", "Joni Mitchell", "Animals/Penguin"),
            ("La femme d'argent", "Air", ""),
            ("Purple Rain", "Prince & The Revolution", "Flowers/Lotus"),
            ("Jóga", "Björk", ""),
            ("Last Nite", "The Strokes", "Fun/Chalk"),
            ("Style", "Taylor Swift", ""),
            ("Sir Duke", "Stevie Wonder", "Instruments/Guitar"),
        ]
        let now = Date.now
        var records = list.enumerated().map { index, entry in
            ShelfRecord(title: entry.0, artist: entry.1,
                        videoId: index % 3 == 0 ? nil : "fakevid\(index)",
                        artworkURL: entry.2.isEmpty ? "" : cover(entry.2),
                        addedAt: now.addingTimeInterval(-Double(index) * 86_400 * 3))
        }
        // An album (taking in a single of it) and a mixtape.
        let rumours = ["Second Hand News", "Dreams", "Never Going Back Again", "Don't Stop",
                       "Go Your Own Way", "Songbird", "The Chain", "You Make Loving Fun",
                       "I Don't Want to Know", "Oh Daddy", "Gold Dust Woman"]
        records.append(ShelfRecord(
            title: "Rumours", artist: "Fleetwood Mac", videoId: nil, artworkURL: cover("Animals/Parrot"),
            addedAt: now.addingTimeInterval(-3_600), kind: .album,
            tracks: rumours.enumerated().map { i, name in
                ShelfTrack(title: name, artist: "Fleetwood Mac", videoId: "rumours\(i)",
                           duration: "\(2 + i % 3):\(10 + i * 4)")
            },
            collectionId: "MPREb_fakeRumours", playlistId: "OLAK5uy_fakeRumours"))
        records.removeAll { $0.title == "Dreams" } // filed inside the album
        records.append(ShelfRecord(
            title: "Late night drive", artist: "", videoId: nil, artworkURL: cover("Nature/Earth"),
            addedAt: now.addingTimeInterval(-7_200), kind: .mixtape,
            tracks: list.prefix(14).map { ShelfTrack(title: $0.0, artist: $0.1, videoId: nil, duration: "3:30") },
            collectionId: "fake-mixtape"))
        for record in records where !record.artworkURL.isEmpty {
            SpinePalette.shared.prime(fileURL: record.paletteURL)
        }
        switch view {
        case "shelf", "shelf-out", "shelf-recent", "shelf-album-out", "shelf-mixtape-out": break
        case "deck-shelved":
            records = [ShelfRecord(title: title, artist: artist, videoId: nil, artworkURL: "",
                                   addedAt: now)]
        default: records = []
        }
        shared.stage(records, order: view == "shelf-recent" ? .recent : .artist)
        switch view {
        case "shelf-out": return records.first { $0.artist == "JENNIE" }?.id
        case "shelf-album-out": return records.first { $0.kind == .album }?.id
        case "shelf-mixtape-out": return records.first { $0.kind == .mixtape }?.id
        default: return nil
        }
    }
}
