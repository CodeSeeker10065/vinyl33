import Foundation

/// Finds the playing song's lyrics and puts the best ones in `PlayerState`:
/// timed lines for this exact recording (LRCLIB), else YouTube Music's own
/// words, else LRCLIB's plain ones. Both are asked at the same time, once
/// per song, and only while something shows lyrics.
@MainActor
final class LyricsFinder {
    /// Where lyrics come from (tests give canned ones).
    struct Sources {
        /// YouTube Music's own Lyrics tab.
        var page: @MainActor () async -> WebBridge.LyricsResult
        var timed: @MainActor (LyricsSong) async -> LyricsProvider.Answer
        /// How long timed lines get once the page has answered.
        var grace: @MainActor () async -> Void

        static func live(_ bridge: WebBridge) -> Sources {
            Sources(page: { await bridge.fetchLyrics() },
                    timed: { await LyricsProvider.fetch($0) },
                    grace: { try? await Task.sleep(for: .seconds(2)) })
        }
    }

    /// Something shows lyrics right now.
    private(set) var isWanted = false

    private let state: PlayerState
    private let sources: Sources
    /// The song looked up, and what's been found for it.
    private var song = ""
    private var findings = LyricsFindings()
    private var earlier: [String: LyricsFindings] = [:]
    private var length = SongLength()

    private var pageTask: Task<Void, Never>?
    private var timedTask: Task<Void, Never>?
    private var graceTask: Task<Void, Never>?

    init(state: PlayerState, sources: Sources) {
        self.state = state
        self.sources = sources
    }

    /// LRCLIB may be asked: the Synced Lyrics switch.
    private var asksLRCLIB: Bool { state.syncedLyricsPreferred }

    // MARK: What happens outside

    func setWanted(_ wanted: Bool) {
        isWanted = wanted
        if wanted {
            follow()
        } else {
            // Answers on their way are still taken in, for the next look.
            if state.lyricsStatus == .loading { state.lyricsStatus = .idle }
            hold(false)
        }
    }

    /// Synced Lyrics switched on or off.
    func switchChanged() {
        if !asksLRCLIB {
            timedTask?.cancel()
            timedTask = nil
        }
        clear()
        if isWanted { follow() }
    }

    /// Each time the player's been read.
    func polled() {
        length.poll(song: state.trackID, length: state.duration)
        if isWanted { follow() }
    }

    // MARK: Looking up

    private func follow() {
        guard state.isReady, state.hasTrack else {
            state.lyricsStatus = .idle
            return
        }
        if song != state.trackID { begin(state.trackID) }
        if let length = length.known, let asked = findings.askedLength,
           abs(asked - length) > LyricsProvider.lengthTolerance {
            // What it was asked about wasn't this song's length (an ad's).
            timedTask?.cancel()
            timedTask = nil
            findings.forgetTimed()
            if !state.lyricsLines.isEmpty { clear() }
        }
        ask()
        show()
    }

    private func begin(_ song: String) {
        for task in [pageTask, timedTask, graceTask] { task?.cancel() }
        (pageTask, timedTask, graceTask) = (nil, nil, nil)
        remember()
        self.song = song
        findings = earlier[song] ?? LyricsFindings()
        findings.askAgainWhatFailed()
        clear()
    }

    private func remember() {
        guard !song.isEmpty else { return }
        if earlier.count >= 40, earlier[song] == nil { earlier.removeAll() }
        earlier[song] = findings
    }

    /// Both at once, each only if it hasn't been.
    private func ask() {
        let song = song
        if pageTask == nil, !findings.pageAnswered {
            pageTask = Task { [weak self, sources] in
                let result = await sources.page()
                // (The page has moved on with the player: it's no longer this song's.)
                guard let self, !Task.isCancelled, self.song == song else { return }
                self.pageTask = nil
                guard self.state.trackID == song else { return }
                self.findings.page(says: result)
                self.giveGrace()
                self.show()
            }
        }
        giveGrace()
        if timedTask == nil, asksLRCLIB, findings.timed == .unasked, let length = length.known {
            let wanted = LyricsSong(title: state.title, artist: state.artist, length: length)
            findings.askedLength = length
            timedTask = Task { [weak self, sources] in
                let answer = await sources.timed(wanted)
                guard let self, !Task.isCancelled, self.song == song else { return }
                self.timedTask = nil
                self.findings.timed = .answered(answer)
                self.show()
            }
        }
    }

    private func giveGrace() {
        guard graceTask == nil, findings.pageAnswered, !findings.graceOver else { return }
        let song = song
        graceTask = Task { [weak self, sources] in
            await sources.grace()
            guard let self, !Task.isCancelled, self.song == song else { return }
            self.graceTask = nil
            self.findings.graceOver = true
            self.show()
        }
    }

    // MARK: Showing

    private func clear() {
        state.lyricsText = ""
        state.lyricsSource = ""
        state.lyricsLines = []
        state.lyricsStatus = .idle
    }

    private func hold(_ held: Bool) {
        if state.lyricLineHeld != held { state.lyricLineHeld = held }
    }

    private func show() {
        guard isWanted, song == state.trackID else { return }
        let verdict = findings.best(asksLRCLIB: asksLRCLIB, lengthKnown: length.known != nil)
        if state.lyricsTrackID != song { state.lyricsTrackID = song }
        switch verdict {
        case .wait:
            // (Not over "No lyrics", when the length comes late.)
            if state.lyricsStatus == .idle { state.lyricsStatus = .loading }
        case .nothing:
            if state.lyricsStatus != .unavailable {
                clear()
                state.lyricsStatus = .unavailable
            }
        case .words(let words):
            guard state.lyricsStatus != .loaded || state.lyricsText != words.text
                    || state.lyricsLines != words.lines else { break }
            state.lyricsText = words.text
            state.lyricsSource = words.source
            state.lyricsLines = words.lines
            state.lyricsStatus = .loaded
        }
        // The notch keeps its lyric strip from one song to the next until
        // it's clear that this one has no timed lines.
        if !state.lyricsLines.isEmpty {
            hold(true)
        } else if findings.hasNoTimedLines(asksLRCLIB: asksLRCLIB, lengthKnown: length.known != nil) {
            hold(false)
        }
    }
}

/// What each source has said about one song, and what to show of it.
struct LyricsFindings {
    struct Words: Equatable {
        var text: String
        var source: String
        var lines: [LyricLine] = []
    }

    enum Timed: Equatable {
        case unasked
        case answered(LyricsProvider.Answer)
    }

    enum Best: Equatable {
        case wait
        case words(Words)
        case nothing
    }

    private(set) var page: Words?
    private(set) var pageAnswered = false
    var timed = Timed.unasked
    /// The length LRCLIB was asked about.
    var askedLength: TimeInterval?
    /// The page has answered, and timed lines have had their time since.
    var graceOver = false

    mutating func page(says result: WebBridge.LyricsResult) {
        pageAnswered = true
        if result.status == "ok", let text = result.lyrics, !text.isEmpty {
            page = Words(text: text, source: result.source ?? "")
        }
    }

    mutating func forgetTimed() {
        timed = .unasked
        askedLength = nil
    }

    /// The song again: a source that said no (the page) or couldn't be
    /// asked gets another chance; LRCLIB's answer stands.
    mutating func askAgainWhatFailed() {
        if page == nil { pageAnswered = false }
        if timed == .unasked || timed == .answered(.failed) { forgetTimed() }
    }

    private var hit: LyricsProvider.Hit? {
        if case .answered(.found(let hit)) = timed { hit } else { nil }
    }

    func best(asksLRCLIB: Bool, lengthKnown: Bool) -> Best {
        let hit = asksLRCLIB ? hit : nil
        if let hit, !hit.lines.isEmpty {
            return .words(Words(text: hit.lines.map(\.text).joined(separator: "\n"),
                                source: "LRCLIB · synced", lines: hit.lines))
        }
        guard pageAnswered else { return .wait }
        let timedIsIn = !asksLRCLIB || timed != .unasked
        if let page { return timedIsIn || graceOver ? .words(page) : .wait }
        if let plain = hit?.plain { return .words(Words(text: plain, source: "LRCLIB")) }
        // Nothing on the page: LRCLIB's answer is worth waiting for, its
        // turn to be asked (the song's length) only so long.
        return timedIsIn || (graceOver && !lengthKnown) ? .nothing : .wait
    }

    /// It's clear this song won't get timed lines (soon, at least).
    func hasNoTimedLines(asksLRCLIB: Bool, lengthKnown: Bool) -> Bool {
        if !asksLRCLIB { return true }
        if timed != .unasked { return hit?.lines.isEmpty ?? true }
        return graceOver && !lengthKnown
    }
}

/// The playing song's length, once it's really this song's: the page can
/// change the title a moment before the length, so one just like the last
/// song's has to hold for a few reads first.
struct SongLength {
    static let steadyReads = 3

    private var song = ""
    private var length: TimeInterval = 0
    private var lastSongs: TimeInterval = 0
    private var reads = 0

    var known: TimeInterval? {
        guard length > 0 else { return nil }
        return abs(length - lastSongs) > 0.5 || reads >= Self.steadyReads ? length : nil
    }

    mutating func poll(song: String, length new: TimeInterval) {
        if song != self.song {
            if length > 0 { lastSongs = length }
            (self.song, length, reads) = (song, 0, 0)
        }
        guard new > 0 else { return }
        reads = new == length ? reads + 1 : 1
        length = new
    }
}
