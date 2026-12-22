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

    /// ⌘F opens the search field over the row, ready to type in; Esc folds it.
    @Test func searchOpensWithCommandF() async throws {
        let rig = TourRig(size: CGSize(width: 1120, height: 700), history: HistoryStore(entries: Self.entries(24)))
        try await rig.play()
        try await rig.settle(0.5)
        #expect(Self.fields(in: rig.hosting) == 0)
        let commandF = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                                                     windowNumber: rig.window.windowNumber, context: nil,
                                                     characters: "f", charactersIgnoringModifiers: "f",
                                                     isARepeat: false, keyCode: 3))
        #expect(rig.window.performKeyEquivalent(with: commandF))
        #expect(try await rig.wait { Self.fields(in: rig.hosting) == 1 })
        #expect(try await rig.wait { rig.window.firstResponder is NSTextView }, "the field takes the typing")
        rig.window.firstResponder?.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        #expect(try await rig.wait { Self.fields(in: rig.hosting) == 0 })
    }

    private static func fields(in view: NSView) -> Int {
        (view is NSTextField ? 1 : 0) + view.subviews.map { fields(in: $0) }.reduce(0, +)
    }
}
