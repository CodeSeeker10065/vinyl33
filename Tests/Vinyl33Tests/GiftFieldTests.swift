import AppKit
import Testing
@testable import Vinyl33

/// The pressing screen's fields, in a window that's never on screen.
@MainActor @Suite struct GiftFieldTests {
    private static let large = CGSize(width: 1280, height: 720), small = CGSize(width: 900, height: 580)
    private static let full = CGSize(width: 1728, height: 1117)
    /// Short, long, Chinese and Korean, and the longest: to, from, the label and the note.
    private static let words = [
        ["Mei", "Lena", "Rain", "Hi."],
        ["Grandma Rosalind", "Everyone at home", "The very last night bus home", "One\nTwo\nThree\nFour\nFive, the last line of a long list\nSix"],
        ["小美", "莉娜", "夜班车上听的歌", "下雨的那一周存下来的。\n关灯，从第一首听起。"],
        ["할머니", "서연이와 민준이", "심야 버스에서 듣는 노래", "비 오던 그 주에 모은 노래들."],
        ["WWWWWWWWWWWWWWWW", "夜夜夜夜夜夜夜夜夜夜夜夜夜夜夜夜", "WWWWWWWWWWWWWWWWWWWWWWWWWWWWWW", ""],
        [String(repeating: "W", count: 60), String(repeating: "夜", count: 60), "Rain", "Hi."]
    ]

    private func open(_ size: CGSize, _ words: [String], pixels: CGFloat? = nil) -> (TourRig, GiftPress) {
        let rig = TourRig(size: size, pixels: pixels), press = GiftSamples.press(GiftSamples.mei)
        (press.to, press.from, press.label, press.note) = (words[0], words[1], words[2], words[3])
        rig.gifts.press(press)
        return (rig, press)
    }

    /// To, from, the label and the note, once they're there.
    private func fields(_ rig: TourRig) async throws -> [GiftField.Field] {
        func find(_ view: NSView) -> [GiftField.Field] {
            (view as? GiftField.Field).map { [$0] } ?? view.subviews.flatMap(find)
        }
        #expect(try await rig.wait { find(rig.hosting).count == 4 && find(rig.hosting)[0].currentEditor() != nil })
        rig.hosting.layoutSubtreeIfNeeded()
        return find(rig.hosting)
    }

    /// Where it is in the window, as it looks (its frame is a little wider).
    private func place(_ field: NSTextField) -> CGRect {
        field.convert(field.alignmentRect(forFrame: field.bounds), to: nil)
    }

    private func typing(_ field: NSTextField) throws -> NSTextView { try #require(field.currentEditor() as? NSTextView) }

    /// As tall as its words and, unless it scrolls, no narrower: none of them cut off.
    private func isWhole(_ field: NSTextField, scrolls: Bool = false) throws -> Bool {
        let cell = try #require(field.cell), font = try #require(field.font)
        let needed = cell.cellSize(forBounds: CGRect(x: 0, y: 0, width: field.bounds.width, height: 10_000))
        let oneLine = NSTextFieldCell(textCell: "X")
        oneLine.font = font
        return field.bounds.height >= max(needed.height, oneLine.cellSize.height) - 0.5 && (scrolls || needed.width <= field.bounds.width)
    }

    @Test func noFieldCutsItsWordsOff() async throws {
        for size in [Self.large, Self.small] {
            for words in Self.words {
                let (rig, _) = open(size, words)
                let fields = try await fields(rig)
                for field in fields { // each with the keys in turn
                    rig.window.makeFirstResponder(field)
                    rig.hosting.layoutSubtreeIfNeeded()
                    for (index, other) in fields.enumerated() { // (the longest names scroll)
                        #expect(try isWhole(other, scrolls: index < 2 && Self.words.suffix(2).contains(words)), "\(other.stringValue) at \(size.width), \(other.frame)")
                    }
                }
                rig.gifts.close()
            }
        }
    }

    /// Windows of both sizes at once, each with the search box and fields of
    /// every height: none takes another's. (SwiftUI's own fields do.)
    @Test func noFieldTakesAnothersHeight() async throws {
        for _ in 0..<4 {
            let rigs = (0..<6).map { open($0 % 2 == 0 ? Self.large : Self.small, Self.words[$0 % 3]).0 }
            for rig in rigs {
                for field in try await fields(rig) {
                    #expect(try isWhole(field))
                    let lines = field.cell?.wraps == true ? 3 : 1
                    let font = try #require(field.font)
                    #expect(abs(field.bounds.height - GiftField.height(field.stringValue, font, width: field.bounds.width, lines: lines)) <= 1)
                }
            }
        }
    }

    @Test func whatsTypedGoesOnTheRecord() async throws {
        let (rig, press) = open(Self.large, ["Mei", "", "Rain", ""])
        let to = try await fields(rig)[0], editor = try typing(to)
        editor.selectAll(nil)
        editor.insertText("Grandma Rosalind", replacementRange: editor.selectedRange())
        #expect(press.to == "Grandma Rosalind" && to.currentEditor() != nil)
        // As long as it is.
        try typing(to).insertText(" of Lighthouse Road", replacementRange: NSRange(location: 16, length: 0))
        #expect(press.to == "Grandma Rosalind of Lighthouse Road" && to.stringValue == press.to)
        // (But not a book.)
        try typing(to).insertText(String(repeating: "!", count: 100), replacementRange: NSRange(location: 35, length: 0))
        #expect(press.to == "Grandma Rosalind of Lighthouse Road" + String(repeating: "!", count: 25) && to.stringValue == press.to)
    }

    /// Who it's for and from: half the row each, in one size, whatever is written.
    @Test(arguments: [nil, 1, 2] as [CGFloat?]) func theNamesKeepTheirSizeAndTheirHalves(pixels: CGFloat?) async throws {
        for size in [Self.large, Self.small, Self.full] {
            let scale = min(size.width / 1280, size.height / 720)
            var seen: Set<[CGFloat]> = []
            for words in Self.words + [["", "", "Rain", ""], ["", "WWWWWWWWWWWWWWWW", "Rain", ""]] {
                let (rig, _) = open(size, words, pixels: pixels)
                let fields = try await fields(rig), to = fields[0], from = fields[1]
                let places = [to, from].map(place)
                if words == Self.words[0] { print("WIDTHS \(ProcessInfo.processInfo.operatingSystemVersionString) \(rig.window.backingScaleFactor)x \(size.width): \(places)") } // temporary
                #expect(to.font?.pointSize == from.font?.pointSize)
                #expect(abs(places[0].width - places[1].width) < 0.5 && abs(places[0].minY - places[1].minY) < 0.5, "\(words) at \(size.width), \(rig.window.backingScaleFactor)x: \(places)")
                #expect(abs(places[1].minX - places[0].maxX - 18 * scale) < 1 && abs(places[1].maxX - places[0].minX - 368 * scale) < 1)
                // (Nor does the label under them move.)
                seen.insert([try #require(to.font).pointSize] + (places + [place(fields[2])]).flatMap { [$0.minX, $0.width] }.map { $0.rounded() })
                rig.gifts.close()
            }
            #expect(seen.count == 1, "\(size.width): \(seen)")
        }
    }

    /// To the pixel, in windows of many sizes, on either kind of screen: each
    /// edge goes on a whole pixel, and the two halves once didn't come out alike.
    @Test(arguments: [1, 2] as [CGFloat]) func theHalvesAreTheSameToThePixel(pixels: CGFloat) async throws {
        let (rig, _) = open(Self.large, Self.words[0], pixels: pixels)
        let names = try await fields(rig).prefix(2)
        #expect(rig.window.backingScaleFactor == pixels)
        for width in stride(from: 900, through: 2560, by: 83) {
            for height in [580, 720, 900, 1117, 1440] {
                rig.window.setContentSize(CGSize(width: width, height: height))
                rig.hosting.layoutSubtreeIfNeeded()
                let places = names.map(place), s = min(CGFloat(width) / 1280, CGFloat(height) / 720)
                #expect(places[0].width == places[1].width, "\(width) × \(height): \(places)")
                // (And they and what's between them are as wide as they should be, give or take a pixel.)
                let pixel = 1 / pixels + 0.001
                #expect(abs(places[0].width - 175 * s) <= pixel && abs(places[1].minX - places[0].maxX - 18 * s) <= pixel, "\(width) × \(height): \(places)")
            }
        }
    }

    /// The same while it's being typed, letter by letter, and at 1280 an ordinary long name is all in sight.
    @Test func aNameDoesntShrinkAsItsTyped() async throws {
        let (rig, press) = open(Self.large, ["", "", "Rain", ""])
        let fields = try await fields(rig), to = fields[0], label = fields[2]
        let font = try #require(to.font), frames = fields.prefix(2).map(place)
        for letter in "Grandma Rosalind" {
            let editor = try typing(to)
            editor.insertText(String(letter), replacementRange: editor.selectedRange())
            rig.hosting.layoutSubtreeIfNeeded()
            #expect(to.font == font && (editor.font ?? font) == font)
            #expect(fields.prefix(2).map(place) == frames)
        }
        #expect(press.to == "Grandma Rosalind")
        #expect(try isWhole(to))
        // What it's called is still written smaller when there's more of it.
        let before = try #require(label.font).pointSize
        press.label = "The very last night bus home, 2"
        #expect(try await rig.wait { (label.font?.pointSize ?? before) < before })
        rig.hosting.layoutSubtreeIfNeeded()
        #expect(try isWhole(label))
    }

    /// One too long for its half: what's being typed stays in sight.
    @Test func aLongerNameScrolls() async throws {
        let (rig, press) = open(Self.large, ["", "", "Rain", ""])
        let to = try await fields(rig)[0]
        for letter in "Alexandra Konstantinopolskaya and the Northern Lighthouse Cr" {
            let editor = try typing(to)
            editor.insertText(String(letter), replacementRange: editor.selectedRange())
        }
        rig.hosting.layoutSubtreeIfNeeded()
        #expect(press.to.count == 60)
        let editor = try typing(to), layout = try #require(editor.layoutManager), container = try #require(editor.textContainer)
        layout.ensureLayout(for: container)
        let words = layout.usedRect(for: container).width, clip = try #require(editor.superview as? NSClipView)
        #expect(words > to.bounds.width) // (it doesn't fit)
        #expect(clip.bounds.minX > 0 && clip.bounds.maxX >= words - 4, "\(clip.bounds) of \(words)") // (the caret's at its end)
    }

    @Test func chineseIsLeftBeUntilItsPutTogether() async throws {
        let (rig, press) = open(Self.large, ["", "", "Rain", ""])
        let fields = try await fields(rig), editor = try typing(fields[0])
        editor.setMarkedText("xiao mei", selectedRange: NSRange(location: 8, length: 0), replacementRange: NSRange(location: 0, length: 0))
        try await rig.settle(0.05)
        #expect(press.to.isEmpty && editor.hasMarkedText())
        editor.insertText("小美", replacementRange: editor.markedRange())
        #expect(press.to == "小美" && !editor.hasMarkedText())
    }

    @Test func tabGoesRoundTheFields() async throws {
        let (rig, _) = open(Self.large, Self.words[0])
        let fields = try await fields(rig)
        for next in [1, 2, 3, 0] {
            let now = try #require(fields.first { $0.currentEditor() != nil })
            try typing(now).doCommand(by: #selector(NSResponder.insertTab))
            #expect(try await rig.wait { fields[next].currentEditor() != nil })
        }
        try typing(fields[0]).doCommand(by: #selector(NSResponder.insertBacktab))
        #expect(try await rig.wait { fields[3].currentEditor() != nil })
    }

    @Test func returnStartsANewLineInTheNote() async throws {
        let (rig, press) = open(Self.small, ["Mei", "", "Rain", "One"])
        let note = try await fields(rig)[3]
        rig.window.makeFirstResponder(note)
        let editor = try typing(note)
        editor.setSelectedRange(NSRange(location: 3, length: 0))
        for line in ["Two", "Three", "Four", "Five"] {
            editor.doCommand(by: #selector(NSResponder.insertNewline))
            editor.insertText(line, replacementRange: editor.selectedRange())
        }
        #expect(press.note == "One\nTwo\nThree\nFour\nFive")
        #expect(try await rig.wait { (try? isWhole(note)) == true }) // it's grown
    }
}
