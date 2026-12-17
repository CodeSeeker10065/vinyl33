import Foundation

/// A mixtape playing in its own order. YTM knows nothing of it: each song
/// is started by hand, and when one ends (or YTM's autoplay jumps in after
/// it) the next one on the tape goes on.
struct MixtapeRun {
    let recordId: String
    var tracks: [ShelfTrack]
    var index: Int
    /// Started the song at `index`; not confirmed playing yet.
    var starting = true
    /// The song's last known spot, to tell its ending from a skip.
    var lastPosition: TimeInterval = 0
    var lastDuration: TimeInterval = 0
    /// A friend's: what's on its sleeve and its label.
    var written: GiftFace? = nil
    /// Tracks listed by their music videos are still to be swapped for
    /// their songs (an album put on from the back of its sleeve).
    var findsSongs = false
    var startedAt = Date.now

    var current: ShelfTrack { tracks[index] }

    var songs: [QueuedSong] {
        tracks.enumerated().map { spot, track in
            QueuedSong(ids: [track.videoId, track.musicVideoId].compactMap { $0 }, title: track.title,
                       artist: track.artist, current: spot == index)
        }
    }
}

extension PlayerController {
    /// A song has come on by now, if it ever will.
    static let longestStart: TimeInterval = 30

    /// Play a record from the shelf. A song: its exact video, or (saved
    /// without one) the search result, which the shelf then keeps. An
    /// album: from `track` on, through YTM's own album list. A mixtape:
    /// from `track` on, in its own order.
    func playFromShelf(_ record: ShelfRecord, track: Int = 0) {
        switch record.kind ?? .song {
        case .song:
            playSong(title: record.title, artist: record.artist, videoId: record.videoId) { found in
                ShelfStore.shared.setVideoId(found, for: record)
            }
        case .album:
            guard let tracks = record.tracks, tracks.indices.contains(track) else { return }
            // No list to play it from, or YTM's list is its music videos:
            // the songs, in order, by hand.
            if record.playlistId == nil || record.ownOrder == true {
                startMixtape(record, at: track)
                return
            }
            let song = tracks[track]
            // Albums kept before track types were saved: their tracks are
            // the songs (ATV), which is what the bridge assumes.
            playSong(title: song.title, artist: song.artist, videoId: song.videoId,
                     playlistId: record.playlistId, videoType: song.videoType)
        case .mixtape:
            startMixtape(record, at: track)
        }
    }

    /// Bring in the albums saved in the listener's YouTube Music library
    /// (read through the signed-in page). At most once a minute, unless
    /// asked to.
    func syncLibrary(force: Bool = false) {
        let store = ShelfStore.shared
        guard store.libraryStatus != .syncing else { return }
        if !force, let synced = store.librarySynced, Date.now.timeIntervalSince(synced) < 60 { return }
        store.librarySyncStarted()
        Task { [bridge] in
            store.libraryFetched(await bridge.fetchLibraryAlbums())
        }
    }

    private func startMixtape(_ record: ShelfRecord, at index: Int) {
        guard let tracks = record.tracks, tracks.indices.contains(index) else { return }
        mixtape = MixtapeRun(recordId: record.id, tracks: tracks, index: index, written: record.face)
        playMixtapeSong()
    }

    /// Its own label goes on with a friend's record and comes off when
    /// something else is put on.
    func keepWritten(after was: MixtapeRun?) {
        let written = mixtape.map(\.written) ?? (lastSong == nil ? nil : was?.written ?? state.written)
        if state.written != written { state.written = written }
        if mixtape != nil { lastSong = nil }
    }

    private func playMixtapeSong() {
        guard let run = mixtape else { return }
        let song = run.current
        let asSong = run.findsSongs && song.musicVideoId == nil && AlbumLookup.isMusicVideo(song.videoType)
        playSong(title: song.title, artist: song.artist, videoId: song.videoId, asSong: asSong, keepMixtape: true) { [weak self] found in
            guard asSong, let self, var playing = self.mixtape, playing.recordId == run.recordId,
                  playing.tracks.indices.contains(run.index), playing.tracks[run.index] == song else { return }
            playing.tracks[run.index].swap(for: found)
            self.mixtape = playing
        }
    }

    // MARK: From the back of the sleeve

    /// A song clicked on the back of the sleeve. Already in what's playing
    /// (YTM's queue, or a record the app plays in its own order): jump to
    /// it, and all the rest stays as it is. Otherwise the album goes on from
    /// that song. (A song by itself would be a queue of its own, with
    /// YouTube's picks after it instead of the album.)
    func playAlbumTrack(_ index: Int, of album: Album, artist: String) {
        guard album.tracks.indices.contains(index),
              album.tracks[index].videoId.map(Self.isValidVideoId) == true else { return }
        if let run = mixtape,
           let spot = SleevePick.spot(of: index, in: album, artist: artist, among: run.songs) {
            if spot != run.index {
                mixtapeJump(to: spot)
            } else if !run.starting, !state.isPlaying {
                playPause()
            }
            return
        }
        mixtape = nil
        commandTask?.cancel()
        commandTask = Task { [bridge, weak self] in
            let songs = await bridge.fetchPlaying()
            guard !Task.isCancelled else { return }
            if let spot = SleevePick.spot(of: index, in: album, artist: artist, among: songs) {
                if songs[spot].current { // it came on by itself just now
                    if self?.state.isPlaying == false { self?.playPause() }
                    return
                }
                let jumped = await bridge.jump(to: songs[spot])
                guard !Task.isCancelled else { return }
                if jumped {
                    await self?.settleAfterJump()
                    return
                }
            }
            self?.playAlbum(album, from: index)
        }
    }

    /// An album from one of its songs on: through YTM's list of it, or, as
    /// the shelf does when that would play music videos, by hand.
    private func playAlbum(_ album: Album, from index: Int) {
        let track = album.tracks[index]
        if album.listPlaysSongs {
            playSong(title: track.title, artist: album.artist, videoId: track.videoId,
                     playlistId: album.playlistId, videoType: track.videoType)
            return
        }
        let playable = album.tracks.indices.filter { album.tracks[$0].videoId.map(Self.isValidVideoId) == true }
        let tracks = playable.map { spot in
            let track = album.tracks[spot]
            return ShelfTrack(title: track.title, artist: album.artist, videoId: track.videoId, duration: track.duration,
                              videoType: track.videoType, musicVideoId: track.musicVideoId)
        }
        let recordId = "album:" + album.id
        mixtape = MixtapeRun(recordId: recordId, tracks: tracks, index: playable.firstIndex(of: index) ?? 0, findsSongs: true)
        playMixtapeSong()
        // The others' songs, once this one has been put on.
        Task { [weak self, findSong, commandTask] in
            await commandTask?.value
            guard let run = self?.mixtape, run.recordId == recordId, run.findsSongs else { return }
            let (songs, _) = await ShelfStore.songTracks(run.tracks, album: album, artist: album.artist, find: findSong)
            guard let self, var playing = self.mixtape, playing.recordId == recordId, playing.findsSongs,
                  playing.tracks.count == songs.count else { return }
            // (One found meanwhile, by playing it, stays as it is.)
            for (spot, song) in songs.enumerated() where playing.tracks[spot].musicVideoId == nil {
                playing.tracks[spot] = song
            }
            playing.findsSongs = false
            self.mixtape = playing
        }
    }

    /// Next / previous on a mixtape: its own next song. False when no
    /// mixtape is playing (or it has run out going back).
    func mixtapeStep(by step: Int) -> Bool {
        guard let run = mixtape else { return false }
        let index = run.index + step
        guard run.tracks.indices.contains(index) else {
            if step > 0 { // past the end: YTM carries on as usual
                lastSong = run.written == nil ? nil : run.current
                mixtape = nil
            }
            return step > 0 ? false : true
        }
        mixtapeJump(to: index)
        return true
    }

    private func mixtapeJump(to index: Int) {
        guard var run = mixtape, run.tracks.indices.contains(index) else { return }
        run.index = index
        run.starting = true
        run.startedAt = .now
        run.lastPosition = 0
        mixtape = run
        playMixtapeSong()
    }

    /// Called on every poll: keeps a mixtape going, or lets it go when the
    /// listener has put something else on.
    func followMixtape() {
        func isOn(_ song: ShelfTrack) -> Bool {
            state.videoId.map { $0 == song.videoId } ?? false
                || ShelfRecord.sameSong(state.title, state.artist, song.title, song.artist)
        }
        if let lastSong, state.hasTrack, !isOn(lastSong) {
            self.lastSong = nil
            keepWritten(after: nil)
        }
        guard var run = mixtape, state.hasTrack else { return }
        let song = run.current
        let isOurs = isOn(song)
        if run.starting {
            // Waiting for our song to come on (the search for one saved
            // without its video can take a few seconds).
            if isOurs { run.starting = false }
            // (A friend's song that can't be played here: the label mustn't
            // stay on somebody else's for good.)
            if !isOurs, run.written != nil, state.isPlaying, Date.now.timeIntervalSince(run.startedAt) > Self.longestStart {
                mixtape = nil
                return
            }
            run.lastPosition = 0
            mixtape = run
            return
        }
        if isOurs {
            run.lastPosition = state.position
            run.lastDuration = state.duration
            mixtape = run
            // About to end: put the next one on rather than let autoplay.
            if state.isPlaying, state.duration > 5, state.duration - state.position < 1.2 {
                _ = mixtapeStep(by: 1)
            }
            return
        }
        // Something else is on. Right after ours ended, that's YTM's
        // autoplay: on with the tape. Otherwise the listener chose it.
        let endedNaturally = run.lastDuration > 5 && run.lastDuration - run.lastPosition < 6
        if endedNaturally {
            _ = mixtapeStep(by: 1)
        } else {
            mixtape = nil
        }
    }

    /// For a mixtape: everything in Up next, as it is now (autoplay's songs
    /// left out), named after what it's playing from. nil when there's
    /// nothing to copy.
    func copyUpNext() async -> ShelfRecord? {
        guard let copy = await bridge.fetchQueueCopy(), !copy.items.isEmpty else { return nil }
        let tracks = copy.items.map {
            ShelfTrack(title: $0.title, artist: $0.artist,
                       videoId: $0.videoId.isEmpty ? nil : $0.videoId, duration: $0.duration)
        }
        let now = Date.now
        let date = now.formatted(.dateTime.day().month(.abbreviated))
        let name = copy.name.trimmingCharacters(in: .whitespaces)
        let cover = copy.items.first { !$0.artwork.isEmpty }?.artwork ?? ""
        return ShelfRecord(title: name.isEmpty ? "Mixtape · \(date)" : name, artist: "",
                           videoId: nil, artworkURL: cover.isEmpty ? "" : Self.upgradedArtworkURL(cover),
                           addedAt: now, kind: .mixtape, tracks: tracks,
                           collectionId: UUID().uuidString)
    }
}
