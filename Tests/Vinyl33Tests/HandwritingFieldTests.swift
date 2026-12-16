import AppKit
import Testing
@testable import Vinyl33

/// The pressing screen's fields, in a window that's never on screen.
@MainActor @Suite struct HandwritingFieldTests {
    private static let large = CGSize(width: 1280, height: 720), small = CGSize(width: 900, height: 580)
    /// Short, long and Chinese: the label, to, from and the note.
    private static let words = [
        ["Rain", "Mei", "Lena", "Hi."],
        ["The very last night bus home", "Grandma Rosalind", "Everyone at home", "One\nTwo\nThree\nFour\nFive, the last line of a long list\nSix"],
        ["夜班车上听的歌", "小美", "莉娜", "下雨的那一周存下来的。\n关灯，从第一首听起。"],
        ["WWWWWWWWWWWWWWWWWWWWWWWWWWWWWW", "WWWWWWWWWWWWWWWW", "夜夜夜夜夜夜夜夜夜夜夜夜夜夜夜夜", ""]
    ]

    private func open(_ size: CGSize, _ words: [String]) -> (TourRig, GiftPress) {
        let rig = TourRig(size: size), press = GiftSamples.press(GiftSamples.mei)
        (press.label, press.to, press.from, press.note) = (words[0], words[1], words[2], words[3])
        rig.gifts.press(press)
        return (rig, press)
    }

    /// The label, to, from and the note, once they're there.
    private func fields(_ rig: TourRig) async throws -> [HandwritingField.Field] {
        func find(_ view: NSView) -> [HandwritingField.Field] {
            (view as? HandwritingField.Field).map { [$0] } ?? view.subviews.flatMap(find)
        }
        #expect(try await rig.wait { find(rig.hosting).count == 4 && find(rig.hosting)[1].currentEditor() != nil })
        rig.hosting.layoutSubtreeIfNeeded()
        return find(rig.hosting)
    }

    private func typing(_ field: NSTextField) throws -> NSTextView { try #require(field.currentEditor() as? NSTextView) }

    /// As tall as its words and no narrower: none of them cut off.
    private func isWhole(_ field: NSTextField) throws -> Bool {
        let cell = try #require(field.cell), font = try #require(field.font)
        let needed = cell.cellSize(forBounds: CGRect(x: 0, y: 0, width: field.bounds.width, height: 10_000))
        let oneLine = NSTextFieldCell(textCell: "X")
        oneLine.font = font
        return field.bounds.height >= max(needed.height, oneLine.cellSize.height) - 0.5 && needed.width <= field.bounds.width
    }

    @Test func noFieldCutsItsWordsOff() async throws {
        for size in [Self.large, Self.small] {
            for words in Self.words {
                let (rig, _) = open(size, words)
                let fields = try await fields(rig)
                for field in fields { // each with the keys in turn
                    rig.window.makeFirstResponder(field)
                    rig.hosting.layoutSubtreeIfNeeded()
                    for other in fields {
                        #expect(try isWhole(other), "\(other.stringValue) at \(size.width), \(other.frame)")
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
                    let lines = field.cell?.wraps == true ? 4 : 1
                    let font = try #require(field.font)
                    #expect(abs(field.bounds.height - HandwritingField.height(field.stringValue, font, width: field.bounds.width, lines: lines)) <= 1)
                }
            }
        }
    }

    @Test func whatsTypedGoesOnTheRecordAndGetsSmallerToFit() async throws {
        let (rig, press) = open(Self.large, ["Rain", "Mei", "", ""])
        let fields = try await fields(rig), to = fields[1]
        let before = try #require(to.font).pointSize
        let editor = try typing(to)
        editor.selectAll(nil)
        editor.insertText("Grandma Rosalind", replacementRange: editor.selectedRange())
        #expect(press.to == "Grandma Rosalind")
        #expect(try await rig.wait { (to.font?.pointSize ?? before) < before })
        rig.hosting.layoutSubtreeIfNeeded()
        #expect(try isWhole(to) && to.currentEditor() != nil)
        #expect(try #require(typing(to).font).pointSize == to.font?.pointSize)
        // Only so much fits.
        try typing(to).insertText(" of Nowhere", replacementRange: NSRange(location: 16, length: 0))
        #expect(press.to == "Grandma Rosalind" && to.stringValue == press.to)
    }

    @Test func chineseIsLeftBeUntilItsPutTogether() async throws {
        let (rig, press) = open(Self.large, ["Rain", "", "", ""])
        let fields = try await fields(rig), editor = try typing(fields[1])
        editor.setMarkedText("xiao mei", selectedRange: NSRange(location: 8, length: 0), replacementRange: NSRange(location: 0, length: 0))
        try await rig.settle(0.05)
        #expect(press.to.isEmpty && editor.hasMarkedText())
        editor.insertText("小美", replacementRange: editor.markedRange())
        #expect(press.to == "小美" && !editor.hasMarkedText())
    }

    @Test func tabGoesRoundTheFields() async throws {
        let (rig, _) = open(Self.large, Self.words[0])
        let fields = try await fields(rig)
        for next in [2, 3, 0, 1] {
            let now = try #require(fields.first { $0.currentEditor() != nil })
            try typing(now).doCommand(by: #selector(NSResponder.insertTab))
            #expect(try await rig.wait { fields[next].currentEditor() != nil })
        }
        try typing(fields[1]).doCommand(by: #selector(NSResponder.insertBacktab))
        #expect(try await rig.wait { fields[0].currentEditor() != nil })
    }

    @Test func returnStartsANewLineInTheNote() async throws {
        let (rig, press) = open(Self.small, ["Rain", "Mei", "", "One"])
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
