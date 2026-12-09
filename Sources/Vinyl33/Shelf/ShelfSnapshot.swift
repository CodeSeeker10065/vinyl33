import Foundation

extension ShelfStore {
    /// Headless snapshot (debug): a made-up collection for the shelf views.
    /// Some covers come from macOS's own user pictures (so the spine
    /// colours get worked out from real images); the rest have none, so
    /// the placeholders show. Returns the record to pull out, if any.
    static func stageSnapshot(_ view: String) -> String? {
        let pictures = "/Library/User Pictures/"
        func cover(_ name: String) -> String {
            let path = pictures + name + ".heic"
            return FileManager.default.fileExists(atPath: path)
                ? URL(fileURLWithPath: path).absoluteString : ""
        }
        let list: [(String, String, String, String)] = [
            ("Rumours", "Fleetwood Mac", "1977", "Animals/Parrot"),
            ("Currents", "Tame Impala", "2015", "Flowers/Dahlia"),
            ("Blonde", "Frank Ocean", "2016", "Flowers/Yellow Daisy"),
            ("Kind of Blue", "Miles Davis", "1959", "Instruments/Piano"),
            ("Abbey Road", "The Beatles", "1969", ""),
            ("Random Access Memories", "Daft Punk", "2013", "Fun/Medal"),
            ("Discovery", "Daft Punk", "2001", ""),
            ("In Rainbows", "Radiohead", "2007", "Flowers/Poppy"),
            ("OK Computer", "Radiohead", "1997", ""),
            ("Hurry Up, We're Dreaming", "M83", "2011", "Nature/Earth"),
            ("Oracular Spectacular", "MGMT", "2007", ""),
            ("Awaken, My Love!", "Childish Gambino", "2016", "Animals/Zebra"),
            ("To Pimp a Butterfly", "Kendrick Lamar", "2015", ""),
            ("Back to Black", "Amy Winehouse", "2006", "Flowers/Red Rose"),
            ("The Dark Side of the Moon", "Pink Floyd", "1973", ""),
            ("Pony", "Rex Orange County", "2019", "Flowers/Sunflower"),
            ("Ruby", "JENNIE", "2025", "Instruments/Turntable"),
            ("Igor", "Tyler, The Creator", "2019", ""),
            ("Channel Orange", "Frank Ocean", "2012", ""),
            ("Blue", "Joni Mitchell", "1971", "Animals/Penguin"),
            ("Moon Safari", "Air", "1998", ""),
            ("Purple Rain", "Prince & The Revolution", "1984", "Flowers/Lotus"),
            ("Homogenic", "Björk", "1997", ""),
            ("Is This It", "The Strokes", "2001", "Fun/Chalk"),
            ("1989", "Taylor Swift", "2014", ""),
            ("Songs in the Key of Life", "Stevie Wonder", "1976", "Instruments/Guitar"),
            ("Lemonade", "Beyoncé", "2016", ""),
            ("Ys", "Joanna Newsom", "2006", ""),
        ]
        let albums = list.enumerated().map { index, entry in
            ShelfAlbum(title: entry.0, artist: entry.1, year: entry.2,
                       thumbnail: entry.3.isEmpty ? "" : cover(entry.3),
                       browseId: "MPREb_fake\(index)", playlistId: "OLAK5uy_fake\(index)")
        }
        for album in albums where !album.thumbnail.isEmpty {
            SpinePalette.shared.prime(fileURL: album.thumbnail)
        }
        switch view {
        case "shelf-loading": shared.stage(albums: [], status: .loading)
        case "shelf-empty": shared.stage(albums: [], status: .loaded)
        case "shelf-signedout": shared.stage(albums: [], status: .signedOut)
        case "shelf-error": shared.stage(albums: [], status: .failed("HTTP 500"))
        default: shared.stage(albums: albums, status: .loaded)
        }
        return view == "shelf-out" ? "MPREb_fake16" : nil
    }
}
