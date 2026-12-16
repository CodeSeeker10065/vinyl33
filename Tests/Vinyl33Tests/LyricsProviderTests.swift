import Foundation
import Testing
@testable import Vinyl33

/// Which of LRCLIB's answers are taken (canned ones: it's never asked).
@Suite struct LyricsProviderTests {
    private let song = LyricsSong(title: "Slow Rotation", artist: "Nova Lane", length: 214)

    private func record(_ title: String = "Slow Rotation", _ artist: String = "Nova Lane", _ length: Double? = 214,
                        synced: String? = "[00:12.00] Streetlights hum a slower tune", plain: String? = "Streetlights hum")
        -> LyricsProvider.Record {
        .init(trackName: title, artistName: artist, duration: length, syncedLyrics: synced, plainLyrics: plain)
    }

    // MARK: Timed lines only for this recording

    @Test(arguments: [(214.0, true), (211, true), (217, true), (210.9, false), (217.1, false), (180, false), (260, false)])
    func timedLinesNeedTheSameLength(length: Double, taken: Bool) {
        let hit = LyricsProvider.best(of: [record(length: length)], for: song)
        #expect(hit?.lines.isEmpty == !taken)
        #expect(hit?.plain == "Streetlights hum") // the words are still the song's
    }

    private func record(length: Double?) -> LyricsProvider.Record { record("Slow Rotation", "Nova Lane", length) }

    @Test func noLengthNoTimedLines() {
        #expect(LyricsProvider.best(of: [record(length: nil)], for: song)?.lines == [])
    }

    @Test func theClosestLengthWins() {
        let off = record(length: 216.5)
        let close = record("Slow Rotation", "Nova Lane", 214.4, synced: "[00:12.50] The right one")
        #expect(LyricsProvider.best(of: [off, close], for: song)?.lines.map(\.text) == ["The right one"])
    }

    @Test func anEntryWithNoTimesIsPassedOver() {
        let empty = record("Slow Rotation", "Nova Lane", 214, synced: "[ar:Nova Lane]\nno times here")
        let timed = record(length: 215)
        #expect(LyricsProvider.best(of: [empty, record(synced: nil), timed], for: song)?.lines.count == 1)
    }

    @Test func anotherSongOfThatLengthIsNothing() {
        #expect(LyricsProvider.best(of: [record("Fast Rotation"), record("Slow Rotation", "Paper Moons")], for: song) == nil)
        #expect(LyricsProvider.best(of: [record("Slow Rotation (Live)")], for: song) == nil)
    }

    // MARK: The same song, however it's written

    @Test(arguments: [
        ("Slow Rotation", "Nova Lane"), ("SLOW ROTATION", "nova lane"), ("Slow Rotation (feat. Ivy Park)", "Nova Lane"),
        ("Slow Rotation ft. Ivy Park", "Nova Lane & Ivy Park"), ("Slow Rotation - Remastered 2011", "Nova Lane"),
        ("Slow Rotation (2011 Remaster)", "Nova Lane"), ("Slow Rotation [Official Video]", "Nova Lane - Topic"),
        ("Slow Rotation (Album Version)", "Ivy Park, Nova Lane"), ("Slow Rótation", "Növa Lane"), ("Slow Rotation!", "The Nova Lane"),
    ])
    func sameSong(title: String, artist: String) {
        #expect(SongMatch.same(title: title, artist: artist, as: "Slow Rotation", by: "Nova Lane"))
    }

    @Test(arguments: [
        ("Slow Rotation (Live)", "Nova Lane"), ("Slow Rotation - Live at Harbour Hall", "Nova Lane"),
        ("Slow Rotation (Sped Up)", "Nova Lane"), ("Slow Rotation (slowed + reverb)", "Nova Lane"),
        ("Slow Rotation (Ivy Park Remix)", "Nova Lane"), ("Slow Rotation [Acoustic]", "Nova Lane"),
        ("Slow Rotation (Instrumental)", "Nova Lane"), ("Slow Rotation (Japanese Ver.)", "Nova Lane"),
        ("Slow Rotation (Nightcore)", "Nova Lane"), ("Slow Rotation, Pt. 2", "Nova Lane"), ("Slow Rotation (Part 2)", "Nova Lane"),
        ("Slow Rotation Live", "Nova Lane"), ("Slow", "Nova Lane"), ("Slow Rotations", "Nova Lane"),
        ("Slow Rotation", "Paper Moons"), ("Slow Rotation", ""), ("", "Nova Lane"),
    ])
    func anotherSongOrVersion(title: String, artist: String) {
        #expect(!SongMatch.same(title: title, artist: artist, as: "Slow Rotation", by: "Nova Lane"))
        #expect(!SongMatch.same(title: "Slow Rotation", artist: "Nova Lane", as: title, by: artist))
    }

    @Test func aVersionMatchesItself() {
        #expect(SongMatch.same(title: "Slow Rotation - Live", artist: "Nova Lane", as: "Slow Rotation (Live)", by: "Nova Lane"))
        #expect(SongMatch.same(title: "Slow Rotation (Pt. 2)", artist: "Nova Lane", as: "Slow Rotation (Part 2)", by: "Nova Lane"))
        #expect(SongMatch.same(title: "느린 회전", artist: "노바 (Nova Lane)", as: "느린 회전", by: "Nova Lane"))
        #expect(SongMatch.same(title: "(All We) Know", artist: "Florence + The Moons", as: "(All We) Know", by: "Florence and the Moons"))
        #expect(SongMatch.same(title: "!!!", artist: "Nova Lane", as: "!!!", by: "Nova Lane"))
        #expect(!SongMatch.same(title: "!!!", artist: "Nova Lane", as: "???", by: "Nova Lane"))
    }

    // MARK: Asking

    /// Canned answers by endpoint, and what was asked.
    private final class Server: @unchecked Sendable {
        private let lock = NSLock()
        private var urls: [URL] = []
        let answers: [String: (String, Int)]
        init(_ answers: [String: (String, Int)]) { self.answers = answers }
        var asked: [URL] { lock.withLock { urls } }
        var transport: LyricsProvider.Transport {
            { [self] url in
                lock.withLock { urls.append(url) }
                return answers[url.lastPathComponent].map { (Data($0.0.utf8), $0.1) }
            }
        }
    }

    private static let timed = #"{"trackName":"Slow Rotation","artistName":"Nova Lane","duration":214.0,"instrumental":false,"plainLyrics":"Streetlights hum","syncedLyrics":"[00:12.00] Streetlights hum\n[00:18.50] Paper cups"}"#
    private static let plain = #"{"trackName":"Slow Rotation","artistName":"Nova Lane","duration":214.0,"plainLyrics":"Streetlights hum","syncedLyrics":null}"#
    private static let live = #"{"trackName":"Slow Rotation (Live)","artistName":"Nova Lane","duration":214.0,"plainLyrics":"Hello Harbour Hall","syncedLyrics":"[00:40.00] Hello Harbour Hall"}"#

    @Test func theExactOneNeedsOneRequest() async throws {
        let server = Server(["get": (Self.timed, 200)])
        let answer = await LyricsProvider.fetch(song, over: server.transport)
        #expect(answer == .found(.init(lines: [.init(time: 12, text: "Streetlights hum"), .init(time: 18.5, text: "Paper cups")],
                                       plain: "Streetlights hum")))
        let url = try #require(server.asked.first)
        let sent = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(server.asked.count == 1 && url.host == "lrclib.net")
        // The title, the artist and the length: nothing else.
        #expect(Dictionary(uniqueKeysWithValues: sent.map { ($0.name, $0.value) })
                == ["track_name": "Slow Rotation", "artist_name": "Nova Lane", "duration": "214"])
    }

    @Test func plainWordsThereDontHideTimedOnesElsewhere() async {
        let server = Server(["get": (Self.plain, 200), "search": ("[\(Self.live),\(Self.timed)]", 200)])
        guard case .found(let hit) = await LyricsProvider.fetch(song, over: server.transport) else { Issue.record("nothing"); return }
        #expect(hit.lines.count == 2 && server.asked.count == 2)
    }

    @Test func aLiveVersionOfTheSameLengthIsNothing() async {
        let server = Server(["get": (#"{"statusCode":404}"#, 404), "search": ("[\(Self.live)]", 200)])
        #expect(await LyricsProvider.fetch(song, over: server.transport) == .nothing)
    }

    @Test func downIsntTheSameAsNothing() async {
        #expect(await LyricsProvider.fetch(song, over: Server([:]).transport) == .failed)
        #expect(await LyricsProvider.fetch(song, over: Server(["get": ("", 503)]).transport) == .failed)
        #expect(await LyricsProvider.fetch(song, over: Server(["get": ("", 404)]).transport) == .failed)
        #expect(await LyricsProvider.fetch(song, over: Server(["get": ("", 404), "search": ("[]", 200)]).transport) == .nothing)
    }

    @Test func itIsntAskedWithoutALength() async {
        let server = Server(["get": (Self.timed, 200)])
        #expect(await LyricsProvider.fetch(.init(title: "Slow Rotation", artist: "Nova Lane", length: 0), over: server.transport) == .nothing)
        #expect(server.asked.isEmpty)
    }

    @Test func aPlusSurvivesTheURL() async throws {
        let server = Server([:])
        _ = await LyricsProvider.fetch(.init(title: "One + One", artist: "Nova Lane", length: 100), over: server.transport)
        #expect(try #require(server.asked.first).absoluteString.contains("One%20%2B%20One"))
    }
}
