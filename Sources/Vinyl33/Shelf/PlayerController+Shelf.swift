import Foundation

extension PlayerController {
    /// Play a record from the shelf: its exact video, or (saved without
    /// one) the search result, which the shelf then keeps.
    func playFromShelf(_ record: ShelfRecord) {
        playSong(title: record.title, artist: record.artist, videoId: record.videoId) { found in
            ShelfStore.shared.setVideoId(found, for: record)
        }
    }
}
