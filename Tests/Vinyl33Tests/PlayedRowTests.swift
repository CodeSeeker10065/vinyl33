import AppKit
import SwiftUI
import Testing
@testable import Vinyl33

/// The bottom bar's played row: how many records fit whole, at each window
/// size, and that the bar's clock never works it out again.
@MainActor @Suite(.serialized)
struct PlayedRowTests {
    static func entries(_ count: Int) -> [HistoryEntry] {
        (0..<count).map {
            HistoryEntry(title: "Song \($0)", artist: "Artist \($0)", videoId: "vid\($0)", artworkURL: "",
                         playedAt: Date(timeIntervalSince1970: 1_800_000_000 - Double($0) * 200))
        }
    }

    @Test func wholeRecordsOnly() {
        // Side by side: 52 pt sleeves, 62 pt apart.
        #expect(PlayedRowFit.count(in: 51, sleeve: 52, step: 62, of: 24) == 0)
        #expect(PlayedRowFit.count(in: 52, sleeve: 52, step: 62, of: 24) == 1)
        #expect(PlayedRowFit.count(in: 113, sleeve: 52, step: 62, of: 24) == 1)
        #expect(PlayedRowFit.count(in: 114, sleeve: 52, step: 62, of: 24) == 2)
        #expect(PlayedRowFit.count(in: 5000, sleeve: 52, step: 62, of: 24) == 24)
        #expect(PlayedRowFit.count(in: 300, sleeve: 52, step: 62, of: 0) == 0)
        // Whole points, so the sleeves sit on whole pixels at 1x and 2x.
        for n in 0...24 {
            let width = PlayedRowFit.width(of: n, sleeve: BarLayout.sleeve, step: BarLayout.step)
            #expect(width == width.rounded())
            #expect(PlayedRowFit.count(in: width, sleeve: BarLayout.sleeve, step: BarLayout.step, of: 24) == n)
        }
    }

    @Test func rooms() {
        #expect(BarRoom(width: 900) == .tight)
        #expect(BarRoom(width: 999) == .tight)
        #expect(BarRoom(width: 1000) == .snug)
        #expect(BarRoom(width: 1120) == .snug)
        #expect(BarRoom(width: 1200) == .roomy)
        #expect(!BarRoom.tight.pillWords && BarRoom.snug.pillWords && BarRoom.roomy.pillWords)
        #expect(BarRoom.roomy.name == 150...150 && BarRoom.roomy.progress == 120...120)
    }

    @Test func recordsShownAtEachSize() async throws {
        // Before this change: 0, 1, 3 and 11 records; on this Mac now 3, 5, 8 and 15
        // (a record less allowed for another machine's fonts).
        let sizes: [(CGSize, Int)] = [(CGSize(width: 900, height: 580), 2), (CGSize(width: 1120, height: 700), 4),
                                      (CGSize(width: 1440, height: 900), 7), (CGSize(width: 1920, height: 1080), 14)]
        for (size, least) in sizes {
            let rig = TourRig(size: size, history: HistoryStore(entries: Self.entries(24)))
            Self.take(rig)
            try await rig.play()
            try await rig.settle(0.5)
            let shown = CratePerf.shared.playedRowShown
            print("PLAYED ROW \(Int(size.width))x\(Int(size.height)): \(shown) records")
            #expect(shown >= least, "\(size): \(shown) records")
        }
    }

    /// The bar is worked out with every tick of the clock (its progress line);
    /// the played row must not be.
    @Test func notWithTheClock() async throws {
        let rig = TourRig(size: CGSize(width: 1120, height: 700), history: HistoryStore(entries: Self.entries(24)))
        Self.take(rig)
        try await rig.play()
        try await rig.settle(1)
        let perf = CratePerf.shared
        let (frames, rows) = (perf.totalDeckFrames, perf.totalPlayedRows)
        try await rig.settle(2)
        let ticks = perf.totalDeckFrames - frames, worked = perf.totalPlayedRows - rows
        print("PLAYED ROW over \(ticks) ticks: worked out \(worked) times")
        #expect(ticks > 10)
        #expect(worked <= 1)
    }

    // MARK: - Search

    private func openSearch(_ rig: TourRig) async throws {
        let commandF = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                                                     windowNumber: rig.window.windowNumber, context: nil,
                                                     characters: "f", charactersIgnoringModifiers: "f",
                                                     isARepeat: false, keyCode: 3))
        #expect(rig.window.performKeyEquivalent(with: commandF))
        #expect(try await rig.wait { Self.fields(in: rig.hosting) == 1 })
        #expect(try await rig.wait { rig.window.firstResponder is NSTextView }, "the field takes the typing")
        try await rig.settle(0.6) // unfolded
    }

    private func folded(_ rig: TourRig) async throws -> Bool {
        let gone = try await rig.wait { Self.fields(in: rig.hosting) == 0 }
        try await rig.settle(0.6)
        return gone && CratePerf.shared.searchFrame.width == SearchMagnifier.closedWidth
    }

    /// The last rig's window, if it's still about: taken down when the next
    /// rig comes, so its bar can't write its frames over the new one's
    /// (CratePerf is shared). Weak: it mustn't keep a rig (and its deck) going.
    private static weak var last: NSWindow?

    private static func take(_ rig: TourRig) {
        last?.contentView = nil
        last = rig.window
    }

    private func rig(_ size: CGSize = CGSize(width: 1120, height: 700), pixels: CGFloat? = nil) async throws -> TourRig {
        let rig = TourRig(size: size, pixels: pixels, history: HistoryStore(entries: Self.entries(24)))
        Self.take(rig)
        try await rig.play()
        try await rig.settle(0.5)
        #expect(Self.fields(in: rig.hosting) == 0)
        #expect(CratePerf.shared.searchFrame.width == SearchMagnifier.closedWidth)
        return rig
    }

    /// A click in the window's own points (top-left first), sent as a real one is.
    private func click(_ rig: TourRig, at point: CGPoint) throws {
        let height = rig.hosting.bounds.height
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(with: type, location: CGPoint(x: point.x, y: height - point.y),
                                                        modifierFlags: [], timestamp: 0, windowNumber: rig.window.windowNumber,
                                                        context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            NSApp.sendEvent(event)
        }
    }

    /// ⌘F opens the field ready to type; Esc folds it.
    @Test func searchOpensWithCommandF() async throws {
        let rig = try await rig()
        try await openSearch(rig)
        #expect(CratePerf.shared.searchFrame.width == SearchMagnifier.openWidth)
        rig.window.firstResponder?.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        #expect(try await folded(rig))
    }

    /// A click anywhere else in the window folds it: on the bar, on the deck.
    @Test func clickElsewhereFolds() async throws {
        let rig = try await rig()
        for place in ["bar", "deck"] {
            try await openSearch(rig)
            let field = CratePerf.shared.searchFrame
            // Inside the field: it stays.
            try click(rig, at: CGPoint(x: field.midX, y: field.midY))
            try await rig.settle(0.3)
            #expect(Self.fields(in: rig.hosting) == 1, "a click in the field keeps it")
            // Elsewhere: left of it in the bar (the time), or high on the deck's background.
            let elsewhere = place == "bar" ? CGPoint(x: field.minX - 40, y: field.midY) : CGPoint(x: 560, y: 90)
            try click(rig, at: elsewhere)
            #expect(try await folded(rig), "\(place)")
        }
    }

    /// The window losing the keyboard, or the typing going elsewhere, folds it.
    @Test func losingFocusFolds() async throws {
        let rig = try await rig()
        try await openSearch(rig)
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: rig.window)
        #expect(try await folded(rig))
        try await openSearch(rig)
        rig.window.makeFirstResponder(nil)
        #expect(try await folded(rig))
    }

    /// Searching folds it (and leaves the deck for YouTube Music's results).
    @Test func searchingFolds() async throws {
        let rig = try await rig()
        try await openSearch(rig)
        let editor = try #require(rig.window.firstResponder as? NSTextView)
        editor.insertText("nova lane", replacementRange: NSRange(location: 0, length: 0))
        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        #expect(try await rig.wait { Self.fields(in: rig.hosting) == 0 })
    }

    /// Open, the field lies beside the played row, never over a cover: the
    /// row slides right by the field's width and shows the covers that still
    /// fit whole. At every size, at 1x and at 2x.
    @Test func openFieldCoversNoRecord() async throws {
        for size in [CGSize(width: 900, height: 580), CGSize(width: 1120, height: 700),
                     CGSize(width: 1440, height: 900), CGSize(width: 1920, height: 1080)] {
            for pixels: CGFloat in [1, 2] {
                let rig = try await rig(size, pixels: pixels)
                let closedRow = CratePerf.shared.playedRowFrame, closedShown = CratePerf.shared.playedRowShown
                try await openSearch(rig)
                let field = CratePerf.shared.searchFrame, row = CratePerf.shared.playedRowFrame
                let shown = CratePerf.shared.playedRowShown
                let name = "\(Int(size.width)) at \(Int(pixels))x"
                print("SEARCH OPEN \(name): field \(field), row \(row), \(closedShown) -> \(shown) records")
                #expect(field.width == SearchMagnifier.openWidth, "\(name)")
                #expect(field.maxX <= row.minX, "\(name): field \(field) over the row \(row)")
                #expect(row.minX - closedRow.minX == SearchMagnifier.openWidth - SearchMagnifier.closedWidth, "\(name)")
                #expect(row.maxX <= size.width - 34, "\(name): row \(row) past the bar's end")
                #expect(shown >= 1 && shown < closedShown, "\(name)")
                // Not scrolled by the change: whole records, from the newest.
                #expect(CratePerf.shared.playedRowOffset == 0, "\(name): scrolled \(CratePerf.shared.playedRowOffset)")
                // Whole pixels: where the covers start.
                #expect((row.minX * pixels).rounded() == row.minX * pixels, "\(name): \(row.minX)")
                rig.window.firstResponder?.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
                #expect(try await folded(rig))
                #expect(CratePerf.shared.playedRowFrame == closedRow, "\(name): the row back where it was")
            }
        }
    }

    private static func fields(in view: NSView) -> Int {
        (view is NSTextField ? 1 : 0) + view.subviews.map { fields(in: $0) }.reduce(0, +)
    }
}
