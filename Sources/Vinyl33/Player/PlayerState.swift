import AppKit
import Observation

@MainActor
@Observable
final class PlayerState {
    /// True once the embedded player page is loaded and exposing its player bar.
    var isReady = false

    var title = ""
    var artist = ""
    /// The playing song's YouTube video ID, once it provably belongs to the
    /// title (nil for a moment on every song change).
    var videoId: String?
    var artworkURL: URL?
    var artwork: NSImage?
    /// The mixtape playing was pressed by a friend: its own label is on
    /// the record for all of its songs.
    var written: GiftFace?
    var isPlaying = false
    /// When playback last stopped (paused, ended, nothing loaded); nil
    /// while playing. The album wall waits on it.
    var pausedSince: Date?
    var position: TimeInterval = 0
    var duration: TimeInterval = 0
    var fetchedAt = Date.distantPast

    /// The song's thumbs on YouTube Music. `unavailable` while there's no
    /// like control to drive (signed out, page not ready): the UI hides it.
    enum LikeStatus: String {
        case unavailable = ""
        case indifferent = "INDIFFERENT"
        case like = "LIKE"
        case dislike = "DISLIKE"
    }

    var likeStatus: LikeStatus = .unavailable

    enum LyricsStatus: Equatable {
        case idle, loading, loaded, unavailable
    }

    var lyricsStatus: LyricsStatus = .idle
    var lyricsText = ""
    var lyricsSource = ""
    /// Timestamped lines when synced lyrics were found (karaoke mode).
    var lyricsLines: [LyricLine] = []
    /// Mirrors Settings.syncedLyricsEnabled.
    var syncedLyricsPreferred = true
    /// The track the lyrics belong to.
    var lyricsTrackID = ""
    /// The last song had timed lines and this one's are still being looked
    /// for: the notch keeps its lyric strip meanwhile.
    var lyricLineHeld = false

    /// YouTube Music's "Up next" queue (autoplay included), read only while
    /// the deck's queue crate is open.
    var queue: [QueueItem] = []
    /// Index of the song playing now in `queue` (-1 = not in it).
    var queueCurrentIndex = -1
    /// False until the queue has been read once (shows "digging…").
    var queueLoaded = false

    /// YouTube Music's own shuffle and repeat, followed on every poll.
    /// `unavailable` while its player bar has no such button to drive: the
    /// crate hides it.
    enum ShuffleMode: String {
        case unavailable = ""
        case off = "OFF"
        case on = "ON"
    }

    enum RepeatMode: String {
        case unavailable = ""
        case off = "NONE"
        case all = "ALL"
        case one = "ONE"

        /// The next press, as on YouTube Music: off → all → one → off.
        var next: RepeatMode {
            switch self {
            case .off: .all
            case .all: .one
            case .one, .unavailable: .off
            }
        }
    }

    var shuffleMode: ShuffleMode = .unavailable
    var repeatMode: RepeatMode = .unavailable
    /// The change about to come in puts a press right that YouTube Music
    /// didn't take: shown quietly (the crate doesn't act it out).
    @ObservationIgnored var quietShuffleChange = false
    @ObservationIgnored var quietRepeatChange = false

    var hasTrack: Bool { !title.isEmpty }

    var trackID: String { title + "|" + artist }

    /// Synced lines for the track that's playing now ([] if the loaded
    /// lyrics belong to a previous track or have no timestamps).
    var currentSyncedLines: [LyricLine] {
        lyricsStatus == .loaded && lyricsTrackID == trackID ? lyricsLines : []
    }

    /// Whether the notch has its lyric strip: it doesn't fold away and back
    /// between two songs that both have timed lines.
    var showsLyricStrip: Bool { !currentSyncedLines.isEmpty || (hasTrack && lyricLineHeld) }

    /// Index of the synced line being sung (with a slight lead), if any.
    func currentLyricIndex(at date: Date = .now) -> Int? {
        let lines = currentSyncedLines
        guard !lines.isEmpty else { return nil }
        let position = currentPosition(at: date) + 0.25
        return lines.lastIndex { $0.time <= position }
    }

    /// Position extrapolated between polls so progress moves smoothly.
    func currentPosition(at date: Date = .now) -> TimeInterval {
        guard isPlaying else { return position }
        let extrapolated = position + date.timeIntervalSince(fetchedAt)
        return duration > 0 ? min(extrapolated, duration) : extrapolated
    }
}

/// One song in YouTube Music's queue.
struct QueueItem: Decodable, Equatable, Identifiable, Sendable {
    /// Stable across reads: the video plus which occurrence of it.
    var key: String
    var videoId: String
    var title: String
    var artist: String
    var duration: String
    var artwork: String
    var current: Bool
    /// Added by autoplay ("Automix"), not by the listener.
    var autoplay: Bool

    var id: String { key }
}

struct QueueSnapshot: Decodable, Sendable {
    var current: Int
    var items: [QueueItem]

    func neighbor(_ direction: RecordDirection) -> QueueItem? {
        let index = current + direction.step
        guard items.indices.contains(current), items.indices.contains(index) else { return nil }
        return items[index]
    }
}
