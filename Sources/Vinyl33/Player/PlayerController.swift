import AppKit

@MainActor
final class PlayerController {
    let state: PlayerState
    let bridge: WebBridge
    private let history: HistoryStore
    private let artworkLoader = ArtworkLoader.shared
    private var loopTask: Task<Void, Never>?
    private var pageCheckTask: Task<Void, Never>?
    /// The command in flight (a newer one cancels it); also used by +Wall.
    var commandTask: Task<Void, Never>?
    /// A mixtape from the shelf playing in its own order (see +Shelf).
    var mixtape: MixtapeRun? {
        didSet { keepWritten(after: oldValue) }
    }
    /// A friend's record has played its last song: its label stays on while
    /// that song does.
    var lastSong: ShelfTrack?
    /// A music video's song, by search (tests answer it themselves).
    var findSong: ShelfStore.SongFinder = { await AlbumLookup.songVersion(title: $0, artist: $1) }
    let lyrics: LyricsFinder
    /// Who is showing lyrics right now: the deck's panel, the mini player's
    /// drawer, the dock pill, the notch island. Fetching has side effects (hidden tab switch /
    /// network), so it only runs while at least one of them is.
    enum LyricsConsumer: Hashable { case deck, mini, pill, notch }
    private var lyricsConsumers: Set<LyricsConsumer> = []
    private var playbackActivity: NSObjectProtocol?
    private let nowPlaying = NowPlayingBroadcast()

    init(state: PlayerState, bridge: WebBridge, history: HistoryStore, lyrics: LyricsFinder.Sources? = nil) {
        self.state = state
        self.bridge = bridge
        self.history = history
        self.lyrics = LyricsFinder(state: state, sources: lyrics ?? .live(bridge))
        state.syncedLyricsPreferred = Settings.shared.syncedLyricsEnabled
    }

    // MARK: Polling

    func start() {
        guard loopTask == nil else { return }
        loopTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.tick()
                try? await Task.sleep(for: .seconds(self.currentInterval))
            }
        }
        // Now and then: is YTM's page still as the scripts expect?
        pageCheckTask = Task { [bridge] in
            try? await Task.sleep(for: .seconds(PageCheck.firstLook))
            while !Task.isCancelled {
                if let report = await bridge.probePage() { PageWarning.shared.note(report) }
                try? await Task.sleep(for: .seconds(PageCheck.interval))
            }
        }
    }

    func stop() {
        loopTask?.cancel()
        loopTask = nil
        pageCheckTask?.cancel()
        pageCheckTask = nil
    }

    private var currentInterval: TimeInterval {
        state.isReady ? Settings.shared.pollingInterval : 2
    }

    private func tick() async {
        apply(await bridge.fetchState())
    }

    // MARK: Commands (optimistic update + fast confirming fetch)

    func playPause() {
        guard state.isReady else { return }
        state.isPlaying.toggle()
        state.position = state.currentPosition()
        state.fetchedAt = .now
        dispatch { await $0.playPause() }
    }

    func next() {
        guard state.isReady else { return }
        if mixtapeStep(by: 1) { return }
        dispatch { await $0.next() }
    }

    func previous() {
        guard state.isReady else { return }
        // Like YTM: a few seconds in, back to the start of the song.
        if mixtape != nil, state.currentPosition() < 4, mixtapeStep(by: -1) { return }
        dispatch { await $0.previous() }
    }

    /// The full deck changes records. Look one place ahead in the actual
    /// queue (including shuffle) so playback can start as the vinyl lands.
    /// Without a preview, let the player supply the cover during the swap.
    func changeRecord(_ direction: RecordDirection, animation: RecordChange?) {
        guard state.isReady else { return }
        if mixtapeStep(by: direction.step) { return }
        let track = state.trackID
        let wasPaused = !state.isPlaying
        commandTask?.cancel()
        commandTask = Task { [weak self, bridge, state] in
            let item = await bridge.fetchQueue()?.neighbor(direction)
            if let animation, !Task.isCancelled { await animation.prepare(item) }
            guard !Task.isCancelled, state.isReady, state.trackID == track else {
                animation?.cancel()
                return
            }
            if direction == .next {
                await bridge.next()
            } else {
                await bridge.previous(queueKey: item?.key)
            }
            // A skip from pause should start the new song. Never toggle a
            // playing song or resume after a newer command (including pause).
            for _ in 0..<(wasPaused ? 5 : 1) {
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                await self?.tick()
                guard !Task.isCancelled, wasPaused, !state.isPlaying else { return }
                if state.hasTrack && state.trackID != track {
                    await bridge.resume()
                    return
                }
            }
        }
    }

    func seek(to seconds: TimeInterval) {
        guard state.isReady, state.duration > 0 else { return }
        state.position = min(max(seconds, 0), state.duration)
        state.fetchedAt = .now
        dispatch { await $0.seek(to: seconds) }
    }

    // MARK: Like / dislike

    private var likeTask: Task<Void, Never>?
    /// A thumb just clicked: shown until YTM reports it (or for a moment,
    /// if it never does), so a poll taken before the click lands can't
    /// flick it back.
    private var likeHold: (status: PlayerState.LikeStatus, trackID: String, until: Date)?

    /// Thumbs up / down for the song playing: the same thumb again clears
    /// it, as on YouTube Music.
    func toggleLike(_ thumb: PlayerState.LikeStatus) {
        guard state.isReady, state.hasTrack, state.likeStatus != .unavailable,
              thumb == .like || thumb == .dislike else { return }
        let target: PlayerState.LikeStatus = state.likeStatus == thumb ? .indifferent : thumb
        state.likeStatus = target
        likeHold = (target, state.trackID, Date.now.addingTimeInterval(2.5))
        let expected = state.videoId ?? ""
        likeTask?.cancel()
        likeTask = Task { [bridge, weak self] in
            let done = await bridge.setLike(target, videoId: expected)
            if !done { self?.likeHold = nil } // the next poll puts it right
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await self?.tick()
        }
    }

    /// The polled thumbs, unless a click is still on its way to the page.
    private func applyLike(_ raw: String?) {
        let polled = PlayerState.LikeStatus(rawValue: raw ?? "") ?? .unavailable
        if let hold = likeHold {
            if hold.trackID == state.trackID, Date.now < hold.until, polled != hold.status {
                state.likeStatus = hold.status
                return
            }
            likeHold = nil
        }
        if state.likeStatus != polled { state.likeStatus = polled }
    }

    /// Deck search box: open the search results in the web player (the
    /// caller flips the window to browse so the user can pick one).
    func showSearch(_ query: String) {
        // No isReady check: searching must work with nothing playing yet
        // (YTM has no player bar until something is queued).
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        commandTask?.cancel()
        commandTask = Task { [bridge] in
            await bridge.showSearch(query: trimmed)
        }
    }

    /// Crate click: play that exact song. Records saved without a video ID
    /// get theirs looked up once (from YTM's search results) and remembered.
    func playFromCrate(_ entry: HistoryEntry) {
        playSong(title: entry.title, artist: entry.artist, videoId: entry.videoId) { [history] found in
            history.setVideoId(found, for: entry.id)
        }
    }

    /// Play this exact song (the crate, the shelf). Without a video ID it's
    /// looked up once from YTM's search results; `resolved` gets to keep it.
    /// `asSong`: the ID is a music video's, so its song is played instead
    /// (when search finds it).
    func playSong(title: String, artist: String, videoId knownId: String?,
                  playlistId: String? = nil, videoType: String? = nil, asSong: Bool = false, keepMixtape: Bool = false,
                  resolved: @escaping @MainActor (String) -> Void = { _ in }) {
        if !keepMixtape { mixtape = nil }
        // Works with nothing playing too — that's when the crate matters most.
        commandTask?.cancel()
        commandTask = Task { [bridge, findSong, weak self] in
            var videoId = knownId.flatMap { Self.isValidVideoId($0) ? $0 : nil }
            if asSong, let song = await findSong(title, artist), Self.isValidVideoId(song) {
                videoId = song
                resolved(song)
            }
            if videoId == nil,
               let found = await bridge.resolveVideoId(title: title, artist: artist),
               Self.isValidVideoId(found) {
                videoId = found
                resolved(found)
            }
            guard !Task.isCancelled else { return }
            guard let videoId else {
                NSLog("Vinyl33: crate — no video found for \(title)")
                return
            }
            await bridge.play(videoId: videoId,
                              playlistId: playlistId.flatMap { Self.isValidListId($0) ? $0 : nil },
                              videoType: videoType.flatMap { Self.isValidVideoType($0) ? $0 : nil })
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            await self?.tick()
        }
    }

    // MARK: Queue (the deck's crate of upcoming records)

    private var queueTask: Task<Void, Never>?

    /// Read the queue every couple of seconds while the crate is open, and
    /// not at all while it's closed.
    func setQueueVisible(_ visible: Bool) {
        queueTask?.cancel()
        queueTask = nil
        guard visible else { return }
        queueTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refreshQueue()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    /// Edits in flight: polls are dropped meanwhile so a read taken before
    /// the edit can't undo the crate's optimistic reorder.
    private var queueEdits = 0

    /// Move a queued song so it sits right before `beforeKey` (nil = the end
    /// of the listener's queue). The crate has already reordered locally;
    /// the next read confirms it (or puts it back if YTM refused).
    func moveInQueue(key: String, before beforeKey: String?) async -> WebBridge.QueueEdit {
        await editQueue { await $0.moveQueueItem(key: key, beforeKey: beforeKey ?? "") }
    }

    func removeFromQueue(key: String) async -> WebBridge.QueueEdit {
        await editQueue { await $0.removeQueueItem(key: key) }
    }

    private func editQueue(_ edit: @MainActor (WebBridge) async -> WebBridge.QueueEdit)
        async -> WebBridge.QueueEdit {
        queueEdits += 1
        let result = await edit(bridge)
        // Give YTM's queue panel a moment to re-render before reading it.
        try? await Task.sleep(for: .milliseconds(450))
        queueEdits -= 1
        await refreshQueue()
        return result
    }

    private func refreshQueue() async {
        guard queueEdits == 0 else { return }
        guard let snapshot = await bridge.fetchQueue(), queueEdits == 0 else { return }
        if state.queue != snapshot.items { state.queue = snapshot.items }
        if state.queueCurrentIndex != snapshot.current { state.queueCurrentIndex = snapshot.current }
        state.queueLoaded = true
    }

    /// Crate pick: jump to that song inside the queue (the rest stays).
    func playFromQueue(_ item: QueueItem) {
        mixtape = nil
        guard state.isReady else { return }
        commandTask?.cancel()
        commandTask = Task { [bridge, weak self] in
            await bridge.playQueueItem(key: item.key, videoId: item.videoId)
            await self?.settleAfterJump()
        }
    }

    /// After a jump within the queue: what's playing now, and the crate.
    func settleAfterJump() async {
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        await tick()
        await refreshQueue()
    }

    // MARK: Shuffle / repeat (YouTube Music's own)

    private var shuffleTask: Task<Void, Never>?
    private var repeatTask: Task<Void, Never>?
    /// A press just made: shown until YTM reports it (or for a moment, if
    /// it never does), so a poll taken before the click lands can't flick
    /// it back.
    private var shuffleHold: (mode: PlayerState.ShuffleMode, until: Date)?
    private var repeatHold: (mode: PlayerState.RepeatMode, until: Date)?

    /// Shuffle on / off, as YTM's own button does it.
    func toggleShuffle() {
        guard state.isReady, state.shuffleMode != .unavailable else { return }
        let target: PlayerState.ShuffleMode = state.shuffleMode == .on ? .off : .on
        state.shuffleMode = target
        shuffleHold = (target, Date.now.addingTimeInterval(2.5))
        shuffleTask?.cancel()
        let before = state.queue.map(\.key)
        let pressed = Date.now
        shuffleTask = Task { [bridge, weak self] in
            let done = await bridge.setShuffle(target)
            // Not taken: put it right now, quietly (no new order is coming,
            // so the crate files its records back as they were).
            guard done else {
                self?.shuffleHold = self?.shuffleHold.map { ($0.mode, .now) }
                await self?.tick()
                return
            }
            await self?.awaitShuffledQueue(before: before, pressed: pressed)
        }
    }

    /// The crate's records wait in the air for YouTube Music's new order:
    /// watch YTM's store for it (the server's answer lands there first)
    /// and read the queue the moment it's in. See ShuffleOrderWait.
    private func awaitShuffledQueue(before: [String], pressed: Date) async {
        var wait = ShuffleOrderWait()
        var confirmed = false
        func elapsed() -> Double { Date.now.timeIntervalSince(pressed) }
        while !Task.isCancelled, queueTask != nil, !wait.expired(at: elapsed()) {
            // Confirm the button took (once, as before).
            if !confirmed, elapsed() >= 0.35 {
                confirmed = true
                await tick()
            }
            if wait.asksStore {
                wait.note(await bridge.shuffleAnswered(), at: elapsed())
                if let at = wait.answeredAt {
                    CratePerf.shared.event(String(format: "shuffle: new order in YouTube Music after %.2f s", at))
                }
            }
            if wait.readsList(at: elapsed()) {
                wait.didRead(at: elapsed())
                await refreshQueue()
                if state.queue.map(\.key) != before {
                    CratePerf.shared.event(String(format: "shuffle: new order read after %.2f s", elapsed()))
                    return
                }
            }
            try? await Task.sleep(for: .seconds(ShuffleOrderWait.tick))
        }
    }

    /// Repeat's next step, as on YouTube Music: off → all → one → off.
    func cycleRepeat() {
        guard state.isReady, state.repeatMode != .unavailable else { return }
        let target = state.repeatMode.next
        state.repeatMode = target
        repeatHold = (target, Date.now.addingTimeInterval(2.5))
        repeatTask?.cancel()
        repeatTask = Task { [bridge, weak self] in
            let done = await bridge.setRepeat(target)
            if !done { self?.repeatHold = self?.repeatHold.map { ($0.mode, .now) } }
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await self?.tick()
        }
    }

    /// The polled shuffle and repeat, unless a press is still on its way.
    /// A press is shown at once; if YouTube Music never takes it, the poll
    /// puts it right quietly.
    private func applyModes(_ snapshot: TrackSnapshot) {
        let shuffle = PlayerState.ShuffleMode(rawValue: snapshot.shuffle ?? "") ?? .unavailable
        if let hold = shuffleHold, Date.now < hold.until, shuffle != hold.mode {
            state.shuffleMode = hold.mode
        } else {
            let missed = shuffleHold.map { shuffle != $0.mode } ?? false
            shuffleHold = nil
            if state.shuffleMode != shuffle {
                state.quietShuffleChange = missed
                state.shuffleMode = shuffle
            }
        }
        let repeatMode = PlayerState.RepeatMode(rawValue: snapshot.repeatMode ?? "") ?? .unavailable
        if let hold = repeatHold, Date.now < hold.until, repeatMode != hold.mode {
            state.repeatMode = hold.mode
        } else {
            let missed = repeatHold.map { repeatMode != $0.mode } ?? false
            repeatHold = nil
            if state.repeatMode != repeatMode {
                state.quietRepeatChange = missed
                state.repeatMode = repeatMode
            }
        }
    }

    private var videoIdCandidate: (trackID: String, videoId: String, polls: Int)?

    /// The player's video ID updates a moment apart from the track title on
    /// a song change, so only trust it when it provably belongs to this
    /// title: the player's own title agrees, or the pairing held steady for
    /// a few polls (YTM doesn't always fill in the player's title).
    private func trustedVideoId(_ snapshot: TrackSnapshot) -> String? {
        let raw = [snapshot.videoId, snapshot.urlVideoId]
            .compactMap { $0 }
            .first { Self.isValidVideoId($0) }
        guard let id = raw else { videoIdCandidate = nil; return nil }

        let videoTitle = (snapshot.videoTitle ?? "").lowercased()
            .trimmingCharacters(in: .whitespaces)
        let title = snapshot.title.lowercased().trimmingCharacters(in: .whitespaces)
        if !videoTitle.isEmpty, !title.isEmpty {
            return videoTitle.contains(title) || title.contains(videoTitle) ? id : nil
        }
        let trackID = snapshot.title + "|" + snapshot.artist
        if let candidate = videoIdCandidate, candidate.trackID == trackID,
           candidate.videoId == id {
            videoIdCandidate?.polls += 1
        } else {
            videoIdCandidate = (trackID, id, 1)
        }
        return (videoIdCandidate?.polls ?? 0) >= 3 ? id : nil
    }

    /// Video IDs are spliced into page scripts, so only accept the real shape.
    static func isValidVideoId(_ id: String) -> Bool {
        id.range(of: #"^[A-Za-z0-9_-]{6,20}$"#, options: .regularExpression) != nil
    }

    /// "MUSIC_VIDEO_TYPE_ATV" and its kin (spliced into page scripts too).
    static func isValidVideoType(_ type: String) -> Bool {
        type.range(of: #"^MUSIC_VIDEO_TYPE_[A-Z_]{2,20}$"#, options: .regularExpression) != nil
    }

    /// Playlist IDs too (an album's "OLAK5uy_…" is long).
    static func isValidListId(_ id: String) -> Bool {
        id.range(of: #"^[A-Za-z0-9_-]{6,64}$"#, options: .regularExpression) != nil
    }

    private func dispatch(_ command: @escaping @MainActor (WebBridge) async -> Void) {
        commandTask?.cancel()
        commandTask = Task { [bridge, weak self] in
            await command(bridge)
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await self?.tick()
        }
    }

    // MARK: Lyrics

    func setLyricsEnabled(_ enabled: Bool, by consumer: LyricsConsumer = .deck) {
        if enabled { lyricsConsumers.insert(consumer) } else { lyricsConsumers.remove(consumer) }
        lyrics.setWanted(!lyricsConsumers.isEmpty)
    }

    /// The Synced Lyrics switch: whether LRCLIB may be asked at all.
    func setSyncedLyricsEnabled(_ enabled: Bool) {
        Settings.shared.syncedLyricsEnabled = enabled
        state.syncedLyricsPreferred = enabled
        lyrics.switchChanged()
    }

    // MARK: State application

    private func apply(_ result: BridgeResult) {
        switch result {
        case .ok(let snapshot):
            state.isReady = true
            let previousTrack = state.trackID
            state.title = snapshot.title
            state.artist = snapshot.artist
            state.isPlaying = snapshot.isPlaying
            state.pausedSince = AlbumWallIdle.pausedSince(previous: state.pausedSince,
                                                          isPlaying: snapshot.isPlaying, now: .now)
            state.position = snapshot.position
            state.duration = snapshot.duration
            state.fetchedAt = .now
            applyModes(snapshot)
            let artwork = Self.preferredArtworkURL(snapshot)
            updateArtwork(with: artwork)
            updateActivity(playing: snapshot.isPlaying)
            nowPlaying.update(title: snapshot.title, artist: snapshot.artist, playing: snapshot.isPlaying)
            let videoId = snapshot.title.isEmpty ? nil : trustedVideoId(snapshot)
            // A momentarily unconfirmed ID doesn't unset the song's own;
            // a new song does.
            if let videoId {
                state.videoId = videoId
            } else if state.trackID != previousTrack {
                state.videoId = nil
            }
            applyLike(snapshot.title.isEmpty ? nil : snapshot.likeStatus)
            followMixtape()
            if !snapshot.title.isEmpty {
                history.record(title: snapshot.title, artist: snapshot.artist,
                               videoId: videoId,
                               artworkURL: Self.upgradedArtworkURL(artwork))
            }
            if state.hasTrack { lyrics.polled() } // a new song, or its length

        case .notReady:
            state.isReady = false
            state.title = ""
            state.artist = ""
            state.videoId = nil
            state.likeStatus = .unavailable
            state.artworkURL = nil
            state.artwork = nil
            state.isPlaying = false
            state.pausedSince = AlbumWallIdle.pausedSince(previous: state.pausedSince,
                                                          isPlaying: false, now: .now)
            state.position = 0
            state.duration = 0
            state.shuffleMode = .unavailable
            state.repeatMode = .unavailable
            updateActivity(playing: false)
            nowPlaying.update(title: "", artist: "", playing: false)

        case .failure:
            break // transient — keep the last state
        }
    }

    /// Keep App Nap away while music plays (the web view must stay serviced).
    private func updateActivity(playing: Bool) {
        if playing, playbackActivity == nil {
            playbackActivity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated],
                reason: "Music playback"
            )
        } else if !playing, let token = playbackActivity {
            ProcessInfo.processInfo.endActivity(token)
            playbackActivity = nil
        }
    }

    private func updateArtwork(with urlString: String) {
        guard !urlString.isEmpty,
              let url = URL(string: Self.upgradedArtworkURL(urlString)) else {
            state.artworkURL = nil
            state.artwork = nil
            return
        }
        guard url != state.artworkURL else { return }
        state.artworkURL = url
        Task { [artworkLoader, state] in
            let image = await artworkLoader.image(for: url)
            if state.artworkURL == url {
                state.artwork = image
            }
        }
    }

    /// For a music video, its song version's album cover when YTM has one
    /// (else the video thumbnail, which ArtworkLoader cleans up).
    private static func preferredArtworkURL(_ snapshot: TrackSnapshot) -> String {
        if ArtworkLoader.isVideoThumbnail(snapshot.artworkURL),
           let album = snapshot.albumArt, !album.isEmpty {
            return album
        }
        return snapshot.artworkURL
    }

    /// YTM artwork URLs carry a size token (`=w60-h60-...`); request a large
    /// variant so the deck gets crisp art.
    static func upgradedArtworkURL(_ urlString: String) -> String {
        urlString.replacingOccurrences(
            of: #"w\d+-h\d+"#,
            with: "w544-h544",
            options: .regularExpression
        )
    }
}
