import Foundation

/// The shelf's commands. The library is read only while the shelf is open.
extension PlayerController {
    func openShelf() { ShelfStore.shared.open(bridge: bridge) }
    func closeShelf() { ShelfStore.shared.close() }
    func reloadShelf() { ShelfStore.shared.load(bridge: bridge) }

    /// Put an album on. True once YouTube Music is playing it (or loading it).
    func playAlbum(_ album: ShelfAlbum) async -> Bool {
        await bridge.playAlbum(album)
    }
}
