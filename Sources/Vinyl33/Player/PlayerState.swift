import AppKit
import Observation

@MainActor
@Observable
final class PlayerState {
    /// True once the embedded player page is loaded and exposing its player bar.
    var isReady = false

    var title = ""
    var artist = ""
    var artworkURL: URL?
    var artwork: NSImage?
    var isPlaying = false
    var position: TimeInterval = 0
    var duration: TimeInterval = 0
    var fetchedAt = Date.distantPast

    enum LyricsStatus: Equatable {
        case idle, loading, loaded, unavailable
    }

    var lyricsStatus: LyricsStatus = .idle
    var lyricsText = ""
    var lyricsSource = ""
    /// Timestamped lines when synced lyrics were found (karaoke mode).
    var lyricsLines: [LyricLine] = []
    /// Mirrors Settings.syncedLyricsEnabled for the UI toggle.
    var syncedLyricsPreferred = false
    /// Cache key (trackID + mode) the lyrics belong to; stale results dropped.
    var lyricsTrackID = ""

    var hasTrack: Bool { !title.isEmpty }

    var trackID: String { title + "|" + artist }

    /// Position extrapolated between polls so progress moves smoothly.
    func currentPosition(at date: Date = .now) -> TimeInterval {
        guard isPlaying else { return position }
        let extrapolated = position + date.timeIntervalSince(fetchedAt)
        return duration > 0 ? min(extrapolated, duration) : extrapolated
    }
}
