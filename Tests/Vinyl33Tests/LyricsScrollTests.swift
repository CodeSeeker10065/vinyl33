import AppKit
import SwiftUI
import Testing
@testable import Vinyl33

/// Reading ahead: the timed lyrics stop following while they're scrolled
/// by hand. (The clock is the test's own.)
@MainActor @Suite struct LyricsScrollTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1000)

    @Test func stopsFollowingByHandAndPicksUpFourSecondsAfter() {
        var follow = LyricsFollow()
        #expect(follow.isFollowing(at: start))
        follow.handOn()
        #expect(!follow.isFollowing(at: start + 60)) // however long it's held
        follow.handOff(at: start + 60)
        #expect(!follow.isFollowing(at: start + 63.9))
        #expect(follow.isFollowing(at: start + 64))
    }

    @Test func scrollingAgainStartsTheWaitOver() {
        var follow = LyricsFollow()
        follow.handOn()
        follow.handOff(at: start)
        follow.handOn()
        follow.handOff(at: start + 3)
        #expect(!follow.isFollowing(at: start + 5))
        #expect(follow.isFollowing(at: start + 7))
    }

    @Test func theSongsOwnScrollingIsntAHand() {
        var follow = LyricsFollow()
        follow.handOff(at: start) // a line's own glide came to rest
        #expect(follow.isFollowing(at: start))
    }

    // MARK: The real scroll view, in a window that's never shown

    @Observable final class Song {
        var line = 5
        var now = Date(timeIntervalSinceReferenceDate: 1000)
    }

    struct Stage: View {
        let song: Song
        var body: some View {
            LyricsScroll(current: song.line, now: song.now) {
                VStack(spacing: 0) {
                    ForEach(0..<60, id: \.self) { Text("Line \($0)").frame(height: 20).id($0) }
                }
            }
            .frame(width: 200, height: 200)
        }
    }

    @Test func aNewLineLeavesAScrolledListAlone() async throws {
        let song = Song()
        let hosting = NSHostingView(rootView: Stage(song: song))
        hosting.frame = CGRect(x: 0, y: 0, width: 200, height: 200)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        let scroll = try #require(find(hosting))
        func offset() -> CGFloat { scroll.contentView.bounds.minY }
        try await settles { abs(offset() - 10) < 1 } // line 5 in the middle

        song.line = 10
        try await settles { abs(offset() - 110) < 1 } // following
        var still = 0, last = offset()
        try await settles { // (a glide that isn't quite over swallows the wheel)
            (still, last) = (offset() == last ? still + 1 : 0, offset())
            return still > 30
        }

        try wheel(scroll, by: -300)
        try await settles { offset() > 350 }
        let read = offset()
        song.now += 1
        song.line = 11
        try await Task.sleep(for: .milliseconds(600))
        #expect(offset() == read, "a new line pulled the list back")

        song.now += 10
        try await settles { abs(offset() - 130) < 1 } // gliding back to line 11
        song.line = 12
        try await settles { abs(offset() - 150) < 1 } // and following again
    }

    /// However slow the machine: the limit is only for what never comes.
    private func settles(_ done: () -> Bool, _ at: SourceLocation = #_sourceLocation) async throws {
        let end = Date.now.addingTimeInterval(20)
        while !done(), Date.now < end { try await Task.sleep(for: .milliseconds(20)) }
        #expect(done(), sourceLocation: at)
    }

    private func find(_ view: NSView) -> NSScrollView? {
        (view as? NSScrollView) ?? view.subviews.lazy.compactMap { find($0) }.first
    }

    /// A turn of the wheel handed straight to the view (nothing is posted
    /// to the Mac).
    private func wheel(_ view: NSScrollView, by distance: Int32) throws {
        for _ in 0..<10 {
            let event = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                                             wheel1: distance / 10, wheel2: 0, wheel3: 0))
            view.scrollWheel(with: try #require(NSEvent(cgEvent: event)))
        }
    }
}
