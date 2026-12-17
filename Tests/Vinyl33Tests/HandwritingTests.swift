import AppKit
import CoreText
import SwiftUI
import Testing
@testable import Vinyl33

/// Where every letter of a record's sleeve goes: the web page puts the same
/// words in the same places (Tests/site/handwriting.test.mjs).
@Suite struct HandwritingTests {
    private struct Fixture: Decodable {
        struct Case: Decodable {
            struct Words: Decodable { var title: String?, to: String?, from: String?, note: String?, bare: Bool? }
            struct Entry: Decodable {
                var words: [String] = [], numbers: [Double] = []
                init(from decoder: Decoder) throws {
                    var list = try decoder.unkeyedContainer()
                    while !list.isAtEnd {
                        if let word = try? list.decode(String.self) { words.append(word) } else { numbers.append(try list.decode(Double.self)) }
                    }
                }
            }
            var words: Words, lines: [Entry], units: [Entry], box: [Double]?

            var said: Handwriting.Words {
                .init(title: words.title ?? "", to: words.to ?? "", from: words.from ?? "", note: words.note ?? "", bare: words.bare ?? false)
            }
        }
        var letters: [String: [Double]], cases: [Case]
    }

    /// The pens' letters from a table; which pen has which, from the pens.
    private struct Table: Handwriting.Pens {
        let letters: [String: [Double]]

        func has(_ letter: Character) -> Handwriting.Face? { SleevePens.shared.has(letter) }
        func measure(_ face: Handwriting.Face, _ text: String) -> Handwriting.Measure {
            let all = text.map { letters[String($0)] ?? [0.55, 0.05, 0.5, 0.7, 0.1] }
            let before = all.dropLast().reduce(0) { $0 + $1[0] }, first = all[0], last = all[all.count - 1]
            return .init(wide: before + last[0], left: first[1], right: before + last[2], top: all.map { $0[3] }.max() ?? 0, bottom: all.map { $0[4] }.max() ?? 0)
        }
    }

    private func fixture() throws -> Fixture {
        let url = try #require(Bundle.module.url(forResource: "handwriting", withExtension: "json", subdirectory: "Fixtures"))
        return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
    }

    private func near(_ a: [Double], _ b: [Double], _ what: String) {
        let off = zip(a, b).map { abs($0 - $1) }.max() ?? 0
        #expect(a.count == b.count && off < 2e-6, "\(what): \(a), not \(b)")
    }

    @Test func everyLetterIsWhereThePagePutsIt() throws {
        let fixture = try fixture(), pens = Table(letters: fixture.letters)
        #expect(fixture.cases.count > 15)
        for one in fixture.cases {
            let page = Handwriting.sleeve(one.said, pens), name = one.said.title
            #expect(page.lines.map { [$0.role.rawValue, $0.text] } == one.lines.map(\.words), "\(name)")
            #expect(page.units.map { [$0.text, $0.face.rawValue, $0.role.rawValue] } == one.units.map(\.words), "\(name)")
            for (line, entry) in zip(page.lines, one.lines) { near([line.x, line.y, line.size], entry.numbers, name) }
            for (unit, entry) in zip(page.units, one.units) {
                near([unit.x, unit.y, unit.size, unit.across, unit.tall, unit.turn, unit.lean, unit.nib], entry.numbers, "\(name) \(unit.text)")
            }
            if let box = page.box { near([box.left, box.right, box.top, box.bottom], one.box ?? [], name) } else { #expect(one.box == nil) }
        }
    }

    /// With the real pens: one left edge, bare card on the right, as much of
    /// it above as below, and the ink where it's said to be.
    @Test func realLettersKeepToTheirPlace() throws {
        for one in try fixture().cases {
            let page = Handwriting.sleeve(one.said, SleevePens.shared), name = "\(one.said)"
            guard let box = page.box else { continue }
            #expect(abs(box.left - Handwriting.left) < 1e-9 && box.right <= 0.8, "\(name): \(box)")
            #expect(abs(box.top - (1 - box.bottom)) < 1e-9 && box.top > 0.07, "\(name): \(box)")
            let side: CGFloat = 400, inked = try #require(SleeveInk.ink(page, side: side))
            let ink = try inkBox(inked, side)
            #expect(abs(ink.minX - box.left * side) < 5 && ink.maxX < 0.81 * side, "\(name): \(ink)")
            #expect(abs(ink.minY - box.top * side) < 8 && abs(ink.maxY - box.bottom * side) < 8, "\(name): \(ink), not \(box)")
        }
    }

    /// Where there's ink, on something `side` big.
    private func inkBox(_ inked: Inked, _ side: CGFloat) throws -> CGRect {
        let image = inked.image, (w, h) = (image.width, image.height)
        let context = try #require(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        let columns = (0..<w).filter { x in (0..<h).contains { pixels[($0 * w + x) * 4 + 3] > 90 } }
        let rows = (0..<h).filter { y in (0..<w).contains { pixels[(y * w + $0) * 4 + 3] > 90 } }
        let (left, right) = (try #require(columns.first), try #require(columns.last)), (top, bottom) = (try #require(rows.first), try #require(rows.last))
        return CGRect(x: inked.place.minX * side + CGFloat(left), y: inked.place.minY * side + CGFloat(top), width: CGFloat(right - left), height: CGFloat(bottom - top))
    }

    @Test func onePenAWord() {
        func faces(_ text: String) -> [String] {
            var seen: [String] = []
            for unit in Handwriting.sleeve(.init(title: text, bare: true), SleevePens.shared).units where !seen.contains(unit.face.rawValue) { seen.append(unit.face.rawValue) }
            return seen
        }
        #expect(faces("Één liedje") == ["pen"] && faces("Mei 的 mix") == ["pen", "han"] && faces("심야 버스") == ["hangul"])
        #expect(faces("Party 🎉 time") == ["pen", "picture"])
        for text in ["Песни", "Nhạc đêm", "ねこの歌", "أغاني", "Mei 的 ねこ"] { #expect(faces(text) == ["plain"], "\(text)") }
        let named = Handwriting.sleeve(.init(title: "Hi", to: "Аня"), SleevePens.shared).units.filter { $0.role == .to }
        #expect(named.map(\.text) == ["f", "o", "r", "Аня"])
    }

    /// Nothing that's typed is lost on the way to the card.
    @Test func everyWordIsWritten() throws {
        func bare(_ text: String) -> String { String(text.filter { !$0.isWhitespace }) }
        for one in try fixture().cases where !one.said.bare {
            let page = Handwriting.sleeve(one.said, SleevePens.shared)
            func written(_ role: Handwriting.Role) -> String { bare(page.units.filter { $0.role == role }.map(\.text).joined()) }
            #expect(written(.title) == bare(one.said.title) && written(.note) == bare(one.said.note), "\(one.said)")
            if !one.said.to.isEmpty { #expect(written(.to) == "for" + bare(one.said.to)) }
            if !one.said.note.isEmpty { #expect(written(.from) == bare(one.said.from)) }
        }
    }

    @Test func theMailerAndTheSpinesHoldTheirWords() {
        for (to, from) in [("Mei", "Lena"), ("Grandma Rosalind", "Everyone at home"), ("小美", "阿樂"), ("", ""), (String(repeating: "W", count: 16), "지우"), ("Аня", "🎂")] {
            let mailer = Handwriting.mailer(to: to, from: from, SleevePens.shared).box
            #expect(mailer.map { $0.left > 0.05 && $0.right < 0.95 && $0.top > 0.145 && $0.bottom < 0.95 } ?? false, "\(to): \(String(describing: mailer))")
            for title in ["Hi", "Songs for the night bus", String(repeating: "W", count: 30), "深夜巴士", "심야 버스"] {
                let spine = Handwriting.spine(title, from: from, thick: 0.1, SleevePens.shared).box
                #expect(spine.map { $0.left > 0.03 && $0.right < 0.975 && $0.top > -0.012 && $0.bottom < 0.112 } ?? false, "\(title), \(from): \(String(describing: spine))")
            }
        }
    }

    /// Long names: every word whole, on the sleeve, the mailer and the spine,
    /// nothing over an edge, over "Do not bend" or over each other.
    @MainActor @Test func longNamesAreWrittenWhole() throws {
        let pens = SleevePens.shared
        func bare(_ text: String) -> String { text.filter { !$0.isWhitespace } }
        func box(_ units: [Handwriting.Unit]) -> (top: Double, bottom: Double) {
            (units.map { $0.y - $0.size }.min() ?? 0, units.map(\.y).max() ?? 0)
        }
        let hard = [("W", String(repeating: "W", count: 60), String(repeating: "W", count: 60)), ("night", String(repeating: "夜", count: 60), String(repeating: "夜", count: 60)),
                    ("bam", String(repeating: "밤", count: 60), String(repeating: "밤", count: 60)), ("cake", String(repeating: "🎂", count: 60), String(repeating: "🎂", count: 60)),
                    ("ru", "Александра Константинопольская и все её друзья", "Анна и все остальные")]
        for (name, to, from) in GiftSamples.longNames.map({ ($0.name, $0.to, $0.from) }) + hard {
            for note in ["", GiftSamples.mei.card.note, String(repeating: "夜", count: 140)] {
                let page = Handwriting.sleeve(.init(title: "Songs for the night bus", to: to, from: from, note: note), pens)
                func written(_ role: Handwriting.Role) -> String { bare(page.units.filter { $0.role == role }.map(\.text).joined()) }
                #expect(written(.to) == "for" + bare(to) && written(.from) == (note.isEmpty ? "from" : "") + bare(from), "\(name)")
                let edges = try #require(page.box)
                #expect(edges.right <= 0.82 && edges.top > 0.07 && edges.bottom < 0.93, "\(name): \(edges)")
                #expect(page.lines.allSatisfy { $0.size > 0.02 }, "\(name)")
                // One under another: who it's for, the note, who it's from.
                let ys = page.lines.map(\.y)
                #expect(ys == ys.sorted(), "\(name): \(ys)")
            }
            let mailer = Handwriting.mailer(to: to, from: from, pens), edges = try #require(mailer.box)
            #expect(edges.left > 0.05 && edges.right < 0.95 && edges.top > 0.145 && edges.bottom < 0.95, "\(name): \(edges)")
            let sender = mailer.units.filter { $0.role == .from }, who = mailer.units.filter { $0.role == .title }
            #expect(bare(sender.map(\.text).joined()) == "from" + bare(from) && bare(who.map(\.text).joined()) == bare(to), "\(name)")
            #expect(sender.allSatisfy { $0.x + $0.half * $0.across * $0.size < 0.69 }, "\(name)") // ("Do not bend" is right of it)
            #expect(box(sender).bottom < box(who).top, "\(name)")
            for title in ["Hi", String(repeating: "W", count: 30), "深夜巴士"] {
                let spine = Handwriting.spine(title, from: from, thick: 0.1, pens), edges = try #require(spine.box)
                #expect(edges.left > 0.03 && edges.right < 0.975 && edges.top > -0.012 && edges.bottom < 0.112, "\(title), \(name): \(edges)")
                #expect(bare(spine.units.filter { $0.role == .from }.map(\.text).joined()) == bare(from), "\(name)")
            }
            // With no name of its own it's "A record from …", said once.
            let nameless = Handwriting.spine("A record from " + from, from: from, thick: 0.1, pens)
            #expect(nameless.units.allSatisfy { $0.role == .title } && nameless.box.map { $0.right < 0.975 } == true)
        }
    }

    /// VoiceOver says them whole.
    @MainActor @Test func longNamesAreSaidWhole() {
        for (_, to, from) in GiftSamples.longNames {
            let spoken = GiftFace(card: GiftCard(label: "Hi", to: to, from: from, note: ""), songs: 1).spoken
            #expect(spoken == "Hi, for \(to), from \(from), 1 song")
        }
    }

    /// A record's sleeve is inked once, whatever else is drawn again.
    @Test func inkedOnce() {
        let ink = SleeveInk(), words = Handwriting.Words(title: "Once", to: "Mei")
        for pixels in [600, 610, 640, 700] as [CGFloat] { #expect(ink.inked(.init(.sleeve(words), pixels: pixels)) != nil) }
        #expect(ink.count == 1)
        _ = ink.inked(.init(.sleeve(.init(title: "Twice", to: "Mei")), pixels: 600))
        #expect(ink.count == 2)
        #expect(ink.inked(.init(.sleeve(.init(bare: true)), pixels: 600)) == nil)
    }

    /// The shade is the record's own, whoever draws it.
    @Test func everyRecordHasAShade() {
        let record = GiftFace(card: GiftCard(label: "Hi", to: "", from: "", note: ""), songs: ["madeupsong0", "madeupsong1"])
        #expect(record.shade == Handwriting.shade("madeupsong0") && record.songs == 2)
        #expect(Set((0..<60).map { Handwriting.shade("madeupsong\($0)") }).count == Handwriting.shades.count)
    }
}

/// What a record's said to be, and the screen it's written on.
@MainActor @Suite struct GiftFaceTests {
    /// A record with no name says who it's from instead.
    @Test func aRecordWithNoName() {
        func title(_ from: String) -> String { GiftFace(card: GiftCard(label: "", to: "Mei", from: from, note: ""), songs: 1).title }
        #expect(title("Lena") == "A record from Lena" && title("") == "A record for you")
    }

    @Test func voiceOverReadsWhatsWritten() {
        let face = GiftFace(card: GiftSamples.mei.card, songs: 8), bare = GiftFace(card: GiftSamples.bare.card, songs: 1)
        #expect(face.spoken == "Songs for the night bus, for Mei, \(GiftSamples.mei.card.note), from Lena, 8 songs")
        #expect(bare.spoken == "A record for you, 1 song")
    }

    /// The whole sleeve and its record are in sight, and what's written
    /// beside them stays clear of them and of the window's edge.
    @Test func thePressingScreenFitsAnyWindow() {
        let sizes = [(900, 580), (1280, 720), (1280, 800), (1440, 900), (1728, 1117), (1920, 1080), (2560, 1440), (3440, 1440), (900, 1000)]
        for (width, height) in sizes {
            let plan = GiftPressView.Plan(CGSize(width: width, height: height)), half = plan.sleeve / 2
            #expect(plan.sleeveAt.x - half >= 24 && plan.sleeveAt.y - half >= 30 && plan.sleeveAt.y + half <= CGFloat(height) - 30, "\(width) × \(height): \(plan)")
            #expect(plan.discAt.x + plan.disc / 2 > plan.sleeveAt.x + half * 1.15, "\(width) × \(height)") // its record looks out
            #expect(plan.x >= plan.discAt.x + plan.disc / 2 + 24 && plan.x + plan.column <= CGFloat(width) - 20, "\(width) × \(height): \(plan)")
        }
    }
}

/// The fonts and pictures that come with the app.
@MainActor @Suite struct GiftFacesTests {
    private func family(_ font: NSFont, _ letter: String) -> String {
        let letters = letter as CFString
        return CTFontCopyFamilyName(CTFontCreateForString(font, letters, CFRange(location: 0, length: CFStringGetLength(letters)))) as String
    }

    @Test func theyreReadFromTheAppsOwnFiles() throws {
        let faces = GiftFaces.shared
        #expect(faces.isWhole && SleevePens.shared.isWhole)
        for letter in ["A", "é", "ế", "7", "⅓"] { #expect(family(faces.font(20, 900), letter) == "V33 Archivo", "\(letter)") }
        // Printed Chinese is the Mac's own.
        for weight in [900, 600] as [CGFloat] { #expect(family(faces.font(20, weight), "夜").hasPrefix("PingFang") || family(faces.font(20, weight), "夜").hasPrefix(".")) }
        // Installed nowhere: nothing else on the Mac sees them.
        #expect(!(CTFontManagerCopyAvailableFontFamilyNames() as? [String] ?? []).contains { $0.hasPrefix("V33") })
        let pens = SleevePens.shared
        #expect(pens.has("a") == .pen && pens.has("夜") == .han && pens.has("밤") == .hangul && pens.has("🎂") == .picture && pens.has("я") == nil)
        #expect(GiftPictures.card != nil && GiftPictures.paper != nil && GiftPictures.grain != nil && GiftPictures.dry != nil)
    }

    /// The page can't ask its fonts, so it has a list: it says what they have.
    @Test func thePageKnowsThePensLetters() throws {
        let file = try #require(GiftFaces.folder).appendingPathComponent("../../site/gift/pens.js").standardizedFileURL
        let script = try String(contentsOf: file, encoding: .utf8)
        func value(_ name: String) throws -> String {
            let line = try #require(script.split(separator: "\n").first { $0.hasPrefix("export const \(name) = ") })
            return String(line.dropFirst("export const \(name) = ".count).dropLast())
        }
        for (name, face) in [("PEN", Handwriting.Face.pen), ("MARKS", .han)] {
            let letters = try JSONDecoder().decode(String.self, from: Data(try value(name).utf8))
            #expect(letters.count > 10)
            // ("ﬁ" and such: one sign of its own.)
            for letter in letters { #expect(SleevePens.shared.has(letter) == face || (face == .han && SleevePens.shared.has(letter) == .pen), "\(letter)") }
        }
        for (name, first, last, face) in [("HAN", 0x3400, 0x9FFF, Handwriting.Face.han), ("HANGUL", 0xAC00, 0xD7A3, .hangul)] {
            let bits = try #require(Data(base64Encoded: String(try value(name).dropFirst().dropLast())))
            var wrong = 0, count = 0
            for code in first...last {
                let at = code - first, has = bits[at >> 3] >> (at & 7) & 1 == 1
                count += has ? 1 : 0
                if has != (SleevePens.shared.has(Character(Unicode.Scalar(code)!)) == face) { wrong += 1 }
            }
            #expect(wrong == 0 && count > 2000, "\(name): \(wrong) of \(count)")
        }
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
        for name in ["V33Archivo", "V33Pen", "V33PenHan"] { try Data("not a font".utf8).write(to: folder.appendingPathComponent(name + ".ttf")) }
        for place in [nil, folder, folder.appendingPathComponent("nowhere")] {
            let faces = GiftFaces(folder: place), pens = SleevePens(folder: place)
            #expect(!faces.isWhole && !pens.isWhole)
            #expect(faces.font(20, 600).pointSize == 20)
            for title in ["Songs for the night bus", "深夜巴士", "Hi"] {
                let page = Handwriting.sleeve(.init(title: title, to: "Mei", from: "Lena", note: "Play it loud."), pens)
                #expect(page.lines.count >= 4 && page.units.allSatisfy { $0.face == .plain && $0.size > 0.02 && $0.x.isFinite })
                #expect(page.box.map { $0.right <= 0.8 } ?? false)
            }
        }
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
        // The longest note, in its field.
        let note = String(repeating: "Wednesday ", count: 14)
        let size = faces.size(note, 600, fitting: CGSize(width: 306, height: 178), upTo: 24, least: 10, spacing: 0.13)
        #expect(size > 12 && size < 24)
    }

    /// Their licence goes wherever they go.
    @Test func theirLicencesAreBesideThem() throws {
        let app = try #require(GiftFaces.folder), page = app.appendingPathComponent("../../site/gift/fonts").standardizedFileURL
        for name in ["Archivo", "NothingYouCouldDo", "JasonHandwriting7", "NanumPenScript"] {
            for folder in [app, page] {
                let words = try String(contentsOf: folder.appendingPathComponent(name + "-OFL.txt"), encoding: .utf8)
                #expect(words.contains("SIL OPEN FONT LICENSE Version 1.1") && words.contains("Copyright"))
            }
        }
    }
}
