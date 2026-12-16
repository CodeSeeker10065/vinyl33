import AppKit
import SwiftUI

/// Bottom bar, right after the song's name: a little record with ＋ on its
/// label puts the song on the shelf (✓ once it's there; it gives a spin).
/// Its ▾, or a right-click, also keeps the song's whole album, or
/// everything in Up next as a mixtape.
struct KeepButton: View {
    let state: PlayerState
    let commands: PlayerController
    /// The deck's album lookup (the back of the sleeve shares it).
    let albumBack: AlbumBackModel

    private var store: ShelfStore { ShelfStore.shared }
    @State private var copying = false
    @State private var spin = 0.0
    @State private var hovered = false

    var body: some View {
        let single = store.record(title: state.title, artist: state.artist, videoId: state.videoId)
        let inAlbum = store.album(holding: state.title, artist: state.artist, videoId: state.videoId)
        let kept = single != nil || inAlbum != nil
        HStack(spacing: 1) {
            Button {
                // Inside a kept album it's on the shelf already: nothing to do.
                guard inAlbum == nil else { return }
                if single == nil { withAnimation(.easeOut(duration: 0.6)) { spin += 360 } }
                ShelfFlight.shared.toggle(songRecord, from: "sleeve", artwork: state.artwork)
            } label: {
                KeepDisc(kept: kept)
                    .rotationEffect(.degrees(spin))
                    .scaleEffect(hovered ? 1.08 : 1)
                    .animation(.spring(response: 0.25, dampingFraction: 0.7), value: hovered)
            }
            .buttonStyle(.plain)
            .tourStop(.keep, .capsule)
            .onHover { hovered = $0 }
            .help(inAlbum.map { "Kept — it's on your shelf in the album \($0.title)" }
                  ?? (kept ? "Kept on your shelf — click to take it off"
                           : "Keep this song on your shelf (▾ for its album or Up next)"))

            Menu {
                menuItems(single: single, inAlbum: inAlbum)
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .heavy))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .frame(width: 16, height: 28)
            .tint(.white.opacity(0.7))
            .help("Keep its whole album, or Up next as a mixtape")
        }
        .contextMenu { menuItems(single: single, inAlbum: inAlbum) }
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
        if let kept = store.album(holding: state.title, artist: state.artist, videoId: state.videoId) {
            Button("Take the album “\(kept.title)” off the shelf") { ShelfFlight.shared.takeOff(kept) }
        } else {
            lookedUpAlbumItem
        }
    }

    @ViewBuilder
    private var lookedUpAlbumItem: some View {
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
                ShelfTrack(title: $0.title, artist: album.artist, videoId: $0.videoId, duration: $0.duration,
                           videoType: $0.videoType)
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

/// The Keep button's face: a little record, its label ＋ (amber) until the
/// song is kept, then ✓ (white).
private struct KeepDisc: View {
    let kept: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [Color(white: 0.2), Color(white: 0.04)],
                                     center: .center, startRadius: 0, endRadius: 14))
            ForEach([0.88, 0.72, 0.58], id: \.self) { ring in
                Circle()
                    .stroke(.white.opacity(0.10), lineWidth: 0.6)
                    .frame(width: 28 * ring, height: 28 * ring)
            }
            Circle()
                .fill(kept ? Color.white : Color(red: 0.98, green: 0.72, blue: 0.55))
                .frame(width: 13, height: 13)
            Image(systemName: kept ? "checkmark" : "plus")
                .font(.system(size: 7, weight: .black))
                .foregroundStyle(Color(white: 0.08))
        }
        .frame(width: 28, height: 28)
        .overlay(Circle().stroke(.white.opacity(kept ? 0.45 : 0.18), lineWidth: 1))
        .shadow(color: kept ? .white.opacity(0.25) : .clear, radius: 5)
        .animation(.easeInOut(duration: 0.2), value: kept)
        .contentShape(Circle())
    }
}
