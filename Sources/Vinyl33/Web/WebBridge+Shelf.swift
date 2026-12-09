import Foundation
import WebKit

/// The shelf's calls into the signed-in page. These await promises (a
/// network round trip inside the page), so they go through
/// `callAsyncJavaScript` rather than the bridge's synchronous `eval`.
extension WebBridge {
    enum ShelfFetch: Sendable {
        case albums([ShelfAlbum])
        case signedOut
        case failure(String)
    }

    private struct ShelfReply: Decodable {
        var status: String
        var albums: [ShelfAlbum]
        var error: String
    }

    /// The library's saved albums (up to `limit`).
    func fetchLibraryAlbums(limit: Int = 300) async -> ShelfFetch {
        guard let raw = await callAsync(ShelfJS.libraryAlbums, arguments: ["maxAlbums": limit]) else {
            return .failure("YouTube Music didn't answer")
        }
        guard let reply = try? JSONDecoder().decode(ShelfReply.self, from: Data(raw.utf8)) else {
            NSLog("Vinyl33: shelf — unreadable reply: \(raw.prefix(200))")
            return .failure("couldn't read your library")
        }
        switch reply.status {
        case "ok":
            if !reply.error.isEmpty {
                NSLog("Vinyl33: shelf — library cut short after \(reply.albums.count) albums: \(reply.error)")
            }
            return .albums(reply.albums)
        case "signedOut":
            NSLog("Vinyl33: shelf — not signed in \(reply.error)")
            return .signedOut
        case "notReady":
            NSLog("Vinyl33: shelf — page not ready: \(reply.error)")
            return .failure("YouTube Music is still loading")
        default:
            NSLog("Vinyl33: shelf — library fetch failed: \(reply.error)")
            return .failure(reply.error.isEmpty ? "couldn't reach your library" : reply.error)
        }
    }

    /// Put an album on: YTM's in-app router first (the page doesn't
    /// reload), its other playlist endpoint next, a full load last. True
    /// once the player is on the album (or the page is loading it).
    func playAlbum(_ album: ShelfAlbum) async -> Bool {
        var playlistId = album.playlistId
        if !ShelfAlbum.isValidPlaylistId(playlistId), ShelfAlbum.isValidBrowseId(album.browseId) {
            playlistId = await callAsync(ShelfJS.albumPlaylistId,
                                         arguments: ["browseId": album.browseId]) ?? ""
        }
        guard ShelfAlbum.isValidPlaylistId(playlistId) else {
            NSLog("Vinyl33: shelf — no playlist for \(album.title)")
            return false
        }
        for script in [ShelfJS.softPlayAlbum(playlistId: playlistId),
                       ShelfJS.softPlayAlbumPlaylist(playlistId: playlistId)] {
            guard await eval(script) == "1" else { continue }
            for _ in 0..<5 {
                try? await Task.sleep(for: .milliseconds(600))
                if await eval(ShelfJS.currentPlaylistId) == playlistId { return true }
            }
        }
        NSLog("Vinyl33: shelf — in-app play didn't take, loading the album page")
        return await eval(ShelfJS.hardPlayAlbum(playlistId: playlistId)) == "1"
    }

    /// Runs an async function body in the page; nil on any failure (logged).
    private func callAsync(_ body: String, arguments: [String: Any]) async -> String? {
        guard let webView, webView.url != nil else { return nil }
        do {
            return try await webView.callAsyncJavaScript(body, arguments: arguments,
                                                         in: nil, contentWorld: .page) as? String
        } catch {
            NSLog("Vinyl33: shelf — script failed: \(error.localizedDescription)")
            return nil
        }
    }
}
