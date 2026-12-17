import AppKit
import SwiftUI
import Testing
@testable import Vinyl33

/// A record's name broken into lines and stretched over its sleeve.
@MainActor @Suite struct BigWordsTests {
    struct Fixture: Decodable {
        struct Case: Decodable {
            var text: String
            var height: Double
            var most: Int?
            var crop: Double?
            var breaks: Bool?
            var lines: [Line]

            var shape: BigWords.Shape { .init(height: height, most: most ?? 6, crop: crop ?? 0.05, breaks: breaks ?? true) }
        }
        struct Line: Decodable {
            var text: String
            var numbers: [Double] = []

            init(from decoder: Decoder) throws {
                var all = try decoder.unkeyedContainer()
                text = try all.decode(String.self)
                while !all.isAtEnd { numbers.append(try all.decode(Double.self)) }
            }
        }
        var letters: [String: [Double]]
        var cases: [Case]

        func measure(_ text: String) -> BigWords.Measured {
            let all = text.map { letters[String($0)] ?? [] }
            guard let first = all.first, let last = all.last, all.allSatisfy({ $0.count == 7 }) else { return .init(widths: [0, 0, 0]) }
            var measured = BigWords.Measured(widths: [0, 0, 0], left: first[3], right: last[4], top: -9, bottom: -9)
            for one in all {
                for k in 0..<3 { measured.widths[k] += one[k] }
                measured.top = max(measured.top, one[5])
                measured.bottom = max(measured.bottom, one[6])
            }
            return measured
        }
    }

    private static func fixture() throws -> Fixture {
        let url = try #require(Bundle.module.url(forResource: "big_words", withExtension: "json", subdirectory: "Fixtures"))
        return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
    }

    /// The web page is held to the same ones (`Tests/site/big-words.test.mjs`).
    @Test func titlesAreLaidOutAsTheWebPageLaysThemOut() throws {
        let fixture = try Self.fixture()
        #expect(fixture.cases.count > 30)
        for one in fixture.cases {
            let lines = BigWords.lay(one.text, one.shape, measure: fixture.measure)
            #expect(lines.map(\.text) == one.lines.map(\.text))
            for (line, other) in zip(lines, one.lines) {
                let numbers = [line.x, line.y, line.size, line.width, line.stretch]
                let off = zip(numbers, other.numbers).map { abs($0 - $1) }.max() ?? 1
                #expect(off < 1e-5, "\(one.text): \(line), not \(other)")
            }
        }
    }

    private static let titles = [
        "Hi", "I", "Rain", "2026", "Songs for the night bus", "The very last night bus home", "Pneumonoultramicroscopicsilico",
        String(repeating: "W", count: 30), String(repeating: "夜", count: 30), "深夜巴士", "Mei 的深夜巴士 mix", "🎉🎂", "Party 🎉 time",
        "심야 버스에서 듣는 노래", "Één liedje à côté", "أغاني الحافلة", "Песни ночного автобуса", "a b c d e f g h i j k l m n o",
    ]

    /// With the real letters: every line over the sleeve from side to side,
    /// and no letter lost over an edge.
    @Test func realLettersFillTheSleeve() throws {
        for title in Self.titles {
            let art = BigWordsArt(title, .init(height: 0.915))
            let last = try #require(art.lines.last, "\(title)")
            #expect(last.y <= 0.915 * 1.05 + 0.001 && last.y > 0.8, "\(title)")
            for line in art.lines {
                #expect(line.width >= 62 && line.width <= 125 && line.stretch > 0.71 && line.stretch < 1.34, "\(title): \(line)")
                #expect(line.y - line.size * 0.6 > -0.001, "\(title): \(line)")
            }
            // Drawn: its ink is on both edges.
            let side = 200
            let context = try #require(CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                                 space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.translateBy(x: 0, y: CGFloat(side))
            context.scaleBy(x: 1, y: -1)
            art.draw(in: context, width: CGFloat(side))
            let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
            let inked = (0..<side).filter { x in (0..<side).contains { y in pixels[y * side * 4 + x * 4 + 3] > 60 } }
            if title == "I" { continue } // (as tall as the sleeve: that's as wide as it goes)
            #expect(try #require(inked.first) <= 8 && #require(inked.last) >= side - 9, "\(title): \(inked.first ?? -1) to \(inked.last ?? -1)")
        }
    }

    @Test func nothingToWriteIsNothing() {
        #expect(BigWordsArt("", .init(height: 1)).lines.isEmpty && BigWordsArt("  ", .init(height: 1)).lines.isEmpty)
    }

    /// A record with no name says who it's from instead.
    @Test func aRecordWithNoName() {
        func title(_ from: String) -> String { GiftFace(card: GiftCard(label: "", to: "Mei", from: from, note: ""), songs: 1).title }
        #expect(title("Lena") == "A record from Lena" && title("") == "A record for you")
    }

    @Test func whoItsFromAndFor() {
        func face(_ to: String, _ from: String, _ songs: Int = 8) -> GiftFace { GiftFace(card: GiftCard(label: "", to: to, from: from, note: ""), songs: songs) }
        #expect(face("Mei", "Lena").names == "Lena for Mei" && face("Mei", "").names == "For Mei")
        #expect(face("", "Lena").names == "From Lena" && face("", "").names == "For you")
        #expect(face("", "").count == "8 songs" && face("", "", 1).count == "1 song")
    }

    /// The sleeve fills the window's height, and what's written beside it
    /// stays clear of it and of the window's edge.
    @Test func thePressingScreenFitsAnyWindow() {
        let sizes = [(900, 580), (1280, 720), (1280, 800), (1440, 900), (1728, 1117), (1920, 1080), (2560, 1440), (3440, 1440)]
        for (width, height) in sizes {
            let plan = GiftPressView.Plan(CGSize(width: width, height: height))
            #expect(plan.sleeve == CGFloat(height), "\(width) × \(height)")
            #expect(plan.x >= plan.sleeve + 30 && plan.x + plan.column <= CGFloat(width) - 20, "\(width) × \(height): \(plan)")
            #expect(plan.discX + plan.disc > plan.sleeve && plan.discX + plan.disc < plan.x, "\(width) × \(height)") // its record looks out
        }
        let tall = GiftPressView.Plan(CGSize(width: 900, height: 1000))
        #expect(tall.sleeve < 700 && tall.x >= tall.sleeve + 30)
    }

    /// A title is laid out when it changes, not each time it's drawn or the
    /// window's a little bigger.
    @Test func aTitleIsLaidOutOnce() {
        let title = "Laid out once \(UUID().uuidString.prefix(8))"
        func draw(_ side: CGFloat) { _ = ImageRenderer(content: BigWordsView(title, width: side, height: side * 0.915)).cgImage }
        let before = BigWordsArt.count
        for side in [300, 300, 410, 411.5, 720] as [CGFloat] { draw(side) }
        #expect(BigWordsArt.count == before + 1)
    }
}

/// The fonts that come with the app.
@MainActor @Suite struct GiftFacesTests {
    private func family(_ font: NSFont, _ letter: String) -> String {
        let letters = letter as CFString
        return CTFontCopyFamilyName(CTFontCreateForString(font, letters, CFRange(location: 0, length: CFStringGetLength(letters)))) as String
    }

    @Test func theyreReadFromTheAppsOwnFiles() throws {
        let faces = GiftFaces.shared
        #expect(faces.isWhole)
        for letter in ["A", "é", "ế", "7", "⅓"] { #expect(family(faces.font(20, 900), letter) == "V33 Archivo", "\(letter)") }
        // Big Chinese is the app's, small Chinese the Mac's.
        #expect(family(faces.font(20, 900), "夜") == "V33 Noto Sans SC")
        #expect(family(faces.font(20, 600), "夜").hasPrefix("PingFang") || family(faces.font(20, 600), "夜").hasPrefix("."))
        // Installed nowhere: nothing else on the Mac sees them.
        #expect(!(CTFontManagerCopyAvailableFontFamilyNames() as? [String] ?? []).contains { $0.hasPrefix("V33") })
    }

    @Test func itsLettersComeInAnyWidthAndWeight() {
        func width(_ weight: CGFloat, _ width: CGFloat) -> CGFloat {
            ("SONGS" as NSString).size(withAttributes: [.font: GiftFaces.shared.font(100, weight, width: width)]).width
        }
        #expect(width(900, 62) < width(900, 80) && width(900, 80) < width(900, 100) && width(900, 100) < width(900, 125))
        #expect(width(500, 100) < width(700, 100) && width(700, 100) < width(900, 100))
    }

    /// No files, or not fonts at all: the Mac's own takes their place, and
    /// everything's still laid out and drawn.
    @Test func withoutTheFilesTheMacsOwnFontDoes() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("fonts-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("not a font".utf8).write(to: folder.appendingPathComponent("V33Archivo.ttf"))
        for faces in [GiftFaces(folder: nil), GiftFaces(folder: folder), GiftFaces(folder: folder.appendingPathComponent("nowhere"))] {
            #expect(!faces.isWhole)
            #expect(faces.font(20, 600).pointSize == 20)
            for title in ["Songs for the night bus", "深夜巴士", "Hi"] {
                let art = BigWordsArt(title, .init(height: 0.915), faces: faces)
                #expect(!art.lines.isEmpty && art.lines.allSatisfy { $0.size > 0 && $0.size.isFinite && $0.stretch.isFinite })
            }
        }
        // Only the Chinese one missing.
        let real = try #require(GiftFaces.folder)
        try FileManager.default.removeItem(at: folder.appendingPathComponent("V33Archivo.ttf"))
        try FileManager.default.copyItem(at: real.appendingPathComponent("V33Archivo.ttf"), to: folder.appendingPathComponent("V33Archivo.ttf"))
        let latin = GiftFaces(folder: folder)
        #expect(family(latin.font(20, 900), "A") == "V33 Archivo" && family(latin.font(20, 900), "夜") != "V33 Noto Sans SC")
    }

    @Test func longWordsAreWrittenSmaller() {
        let faces = GiftFaces.shared
        func width(_ words: String, _ size: CGFloat) -> CGFloat {
            (words as NSString).size(withAttributes: [.font: faces.font(size, 900)]).width
        }
        #expect(faces.size("Mei", 900, fitting: 100, upTo: 25) == 25)
        for words in ["Grandma Rosalind", String(repeating: "W", count: 16)] {
            let size = faces.size(words, 900, fitting: 100, upTo: 25)
            #expect(size < 25 && width(words, size) <= 101)
        }
        // On a spine they keep their height, and get narrower.
        let narrow = faces.narrowed("Paper Lanterns", 14, 900, fitting: 100)
        #expect(narrow.pointSize == 14 && ("Paper Lanterns" as NSString).size(withAttributes: [.font: narrow]).width <= 101)
        // The longest note, in its card.
        let note = String(repeating: "Wednesday ", count: 14)
        let size = faces.size(note, 600, fitting: CGSize(width: 306, height: 178), upTo: 24, least: 10, spacing: 0.13)
        #expect(size > 12 && size < 24)
    }

    /// Their licence goes wherever they go.
    @Test func theirLicencesAreBesideThem() throws {
        let app = try #require(GiftFaces.folder), page = app.appendingPathComponent("../../site/gift/fonts").standardizedFileURL
        for name in ["Archivo-OFL.txt", "NotoSansSC-OFL.txt"] {
            for folder in [app, page] {
                let words = try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
                #expect(words.contains("SIL OPEN FONT LICENSE Version 1.1") && words.contains("Copyright"))
            }
        }
    }
}
