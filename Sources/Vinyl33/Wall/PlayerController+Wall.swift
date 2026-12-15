import Foundation

extension PlayerController {
    /// A cover clicked on the album wall: songs as the crate plays them,
    /// albums looked up and played as the shelf plays them, mixes and
    /// playlists from their start.
    func playWallItem(_ item: WallItem) {
        switch WallRoute.action(for: item) {
        case .song(let videoId, let title, let artist):
            playSong(title: title, artist: artist, videoId: videoId)
        case .album(let browseId, let playlistId):
            mixtape = nil
            commandTask?.cancel()
            commandTask = Task { [weak self] in
                let record = ShelfRecord(title: item.title, artist: item.subtitle, videoId: nil,
                                         artworkURL: item.artworkURL, addedAt: .now, kind: .album,
                                         collectionId: browseId, playlistId: playlistId)
                let full = await ShelfStore.shared.withTracks(record)
                guard !Task.isCancelled, let self else { return }
                if let full, full.tracks?.isEmpty == false {
                    self.playFromShelf(full)
                } else if let playlistId {
                    await self.bridge.playList(playlistId: playlistId, params: nil)
                }
            }
        case .playlist(let playlistId, let params):
            mixtape = nil
            commandTask?.cancel()
            commandTask = Task { [bridge] in
                await bridge.playList(playlistId: playlistId, params: params)
            }
        case .none:
            break
        }
    }

    /// The wall's centre sleeve: carry on with the paused song, or play the
    /// last one again when nothing is loaded.
    func resumeLastSpun(_ last: HistoryEntry?) {
        if state.hasTrack {
            if !state.isPlaying { playPause() }
        } else if let last {
            playSong(title: last.title, artist: last.artist, videoId: last.videoId)
        }
    }
}
