import AppKit
import SwiftUI

/// Bottom bar, right after the song's name: Keep puts the song on the
/// shelf (Kept ✓ once it's there); its ▾ also keeps the song's whole album,
/// or everything in Up next as a mixtape.
struct KeepButton: View {
    let state: PlayerState
    let commands: PlayerController
    /// The deck's album lookup (the back of the sleeve shares it).
    let albumBack: AlbumBackModel

    private var store: ShelfStore { ShelfStore.shared }
    @State private var copying = false

    var body: some View {
        let single = store.record(title: state.title, artist: state.artist, videoId: state.videoId)
        let inAlbum = store.album(holding: state.title, artist: state.artist, videoId: state.videoId)
        let kept = single != nil || inAlbum != nil
        HStack(spacing: 0) {
            Button {
                // Inside a kept album it's on the shelf already: nothing to do.
                if inAlbum == nil { ShelfFlight.shared.toggle(songRecord, from: "sleeve", artwork: state.artwork) }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: kept ? "checkmark.circle.fill" : "plus.circle")
                        .font(.system(size: 11, weight: .bold))
                    Text(kept ? "Kept" : "Keep")
                        .font(.system(size: 11, weight: .semibold))
                }
                .padding(.leading, 10)
                .padding(.trailing, 7)
                .frame(height: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(inAlbum.map { "On your shelf, in the album \($0.title)" }
                  ?? (kept ? "On your shelf — click to take it off" : "Keep this song on your shelf"))

            Rectangle()
                .fill((kept ? Color.black : .white).opacity(0.18))
                .frame(width: 1, height: 14)

            Menu {
                menuItems(single: single, inAlbum: inAlbum)
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .heavy))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .padding(.leading, 5)
            .padding(.trailing, 8)
            .frame(height: 28)
            .help("Keep the whole album, or Up next as a mixtape")
        }
        .foregroundStyle(kept ? .black : .white.opacity(0.85))
        .tint(kept ? .black : .white.opacity(0.85))
        .background(Capsule().fill(kept ? .white.opacity(0.85) : .white.opacity(0.08)))
        .animation(.easeInOut(duration: 0.2), value: kept)
        .fixedSize()
        // Saved before its video was known: fill it in once it is.
        .onChange(of: state.videoId) { _, videoId in
            if let videoId, let single, single.videoId == nil {
                store.setVideoId(videoId, for: single)
            }
        }
        // Know the song's album by the time the menu opens (after a pause,
        // so skipping through songs doesn't look up every one).
        .task(id: state.videoId) {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            albumBack.load(videoId: state.videoId, title: state.title, artist: state.artist)
        }
    }

    // MARK: The menu

    @ViewBuilder
    private func menuItems(single: ShelfRecord?, inAlbum: ShelfRecord?) -> some View {
        Section("This song") {
            if let inAlbum {
                Text("“\(state.title)” is on the shelf, in \(inAlbum.title)")
            } else if single != nil {
                Button("Take “\(state.title)” off the shelf") { ShelfFlight.shared.takeOff(songRecord) }
            } else {
                Button("Keep “\(state.title)”") {
                    ShelfFlight.shared.put(songRecord, from: "sleeve", artwork: state.artwork)
                }
            }
        }
        Section("Its album") { albumItem }
        Section("Up next") {
            Button(copying ? "Copying Up next…" : "Keep Up next as a mixtape") { keepUpNext() }
                .disabled(copying)
        }
    }

    @ViewBuilder
    private var albumItem: some View {
        switch albumStatus {
        case .loaded(let album):
            if let shelved = store.album(id: album.id) {
                Button("Take the album “\(album.title)” off the shelf") { ShelfFlight.shared.takeOff(shelved) }
            } else {
                let record = albumRecord(album)
                let singles = store.singles(on: record).count
                Button("Keep the whole album “\(album.title)” · \(album.tracks.count) songs") {
                    ShelfFlight.shared.put(record, from: "sleeve", artwork: state.artwork)
                }
                if singles > 0 {
                    Text("Files the \(singles == 1 ? "song" : "\(singles) songs") you kept from it inside the album")
                }
            }
        case .noAlbum:
            Text("This song isn't on an album")
        case .failed:
            Button("Couldn't find the album — try again") {
                albumBack.load(videoId: state.videoId, title: state.title, artist: state.artist)
            }
        case .idle, .loading:
            Text("Looking up the album…")
        }
    }

    /// The lookup's answer, if it's for the song playing now.
    private var albumStatus: AlbumBackModel.Status {
        let status = albumBack.status
        if case .loaded(let album) = status,
           album.trackIndex(videoId: state.videoId, title: state.title, artist: state.artist) == nil {
            return .loading
        }
        return albumBack.videoId == state.videoId ? status : .loading
    }

    // MARK: Records

    private var songRecord: ShelfRecord {
        ShelfRecord(title: state.title, artist: state.artist, videoId: state.videoId,
                    artworkURL: state.artworkURL?.absoluteString ?? "", addedAt: .now)
    }

    private func albumRecord(_ album: Album) -> ShelfRecord {
        let cover = album.cover.map(PlayerController.upgradedArtworkURL)
            ?? state.artworkURL?.absoluteString ?? ""
        return ShelfRecord(
            title: album.title, artist: album.artist, videoId: nil, artworkURL: cover,
            addedAt: .now, kind: .album,
            tracks: album.tracks.map {
                ShelfTrack(title: $0.title, artist: album.artist, videoId: $0.videoId, duration: $0.duration)
            },
            collectionId: album.id, playlistId: album.playlistId)
    }

    private func keepUpNext() {
        copying = true
        Task {
            defer { copying = false }
            guard let mixtape = await commands.copyUpNext() else {
                NSSound.beep() // nothing in Up next to copy
                return
            }
            ShelfFlight.shared.put(mixtape, from: "sleeve", artwork: state.artwork)
        }
    }
}
