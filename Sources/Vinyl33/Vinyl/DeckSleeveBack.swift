import AppKit
import SwiftUI

/// The back of the deck's sleeve: the album the playing song comes from,
/// printed like an LP back cover — title block, the tracklist split into
/// side A and side B, catalogue line at the foot. Click a track to play it.
struct DeckSleeveBack: View {
    let state: PlayerState
    let model: AlbumBackModel
    let commands: PlayerController
    let size: CGFloat
    /// Turned toward the listener (the lookup only runs then).
    let shown: Bool

    /// On the deck the record lies over the sleeve's right edge (about a
    /// sixth of it, mid-height): the tracklist keeps clear of it.
    private var underRecord: CGFloat { size * 0.13 }

    var body: some View {
        let tint = CoverTint.color(for: state.artwork)
        return ZStack {
            card(tint)
            VStack(alignment: .leading, spacing: 0) {
                content
            }
            .padding(.horizontal, size * 0.07)
            .padding(.top, size * 0.075)
            .padding(.bottom, size * 0.05)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(.white.opacity(0.10), lineWidth: 1))
        // Same lie as the front: a touch askew, casting the same shadow.
        .rotationEffect(.degrees(-3.5))
        .shadow(color: .black.opacity(0.55), radius: 26, x: -6, y: 14)
        .onAppear(perform: lookUp)
        .onChange(of: shown) { lookUp() }
        .onChange(of: state.videoId) { lookUp() }
        // The song's video ID can fail to settle (the player never confirms
        // it): don't read "loading" forever — give up quietly after a while.
        .task(id: "\(shown)|\(state.trackID)|\(state.videoId ?? "")") {
            noVideoIdYet = false
            guard shown, state.hasTrack, state.videoId == nil else { return }
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled, state.videoId == nil { noVideoIdYet = true }
        }
    }

    /// Turned over for a while and the playing song's video still unknown.
    @State private var noVideoIdYet = false

    private func lookUp() {
        if shown { model.load(videoId: state.videoId) }
    }

    /// The status, if it's for the song playing now (else still looking).
    private var status: AlbumBackModel.Status {
        guard state.hasTrack else { return .idle }
        guard let videoId = state.videoId else { return noVideoIdYet ? .failed : .loading }
        guard model.videoId == videoId else { return .loading }
        return model.status == .idle ? .loading : model.status
    }

    // MARK: Card

    private func card(_ tint: (hue: Double, saturation: Double)) -> some View {
        ZStack {
            LinearGradient(colors: [Color(hue: tint.hue, saturation: tint.saturation, brightness: 0.25),
                                    Color(hue: tint.hue, saturation: tint.saturation * 1.1, brightness: 0.10)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            // Board grain: a faint sheen across the top, worn darker below.
            LinearGradient(colors: [.white.opacity(0.05), .clear, .black.opacity(0.22)],
                           startPoint: .top, endPoint: .bottom)
            // The printer's frame, just inside the edge.
            RoundedRectangle(cornerRadius: 2)
                .stroke(.white.opacity(0.07), lineWidth: 1)
                .padding(size * 0.025)
        }
    }

    // MARK: Content

    @ViewBuilder private var content: some View {
        switch status {
        case .loaded(let album):
            titleBlock(title: album.title, artist: album.artist,
                       meta: album.meta.map(Self.shortened).joined(separator: " · "))
            rule.padding(.vertical, size * 0.032)
            tracklist(album)
                .padding(.trailing, underRecord)
            Spacer(minLength: size * 0.02)
            footer(catalogue: Self.catalogueNumber(album.id))
        case .idle:
            Spacer()
            message("Drop a record first.")
            Spacer()
            footer(catalogue: nil)
        case .loading, .noAlbum, .failed:
            titleBlock(title: state.title, artist: state.artist,
                       meta: status == .noAlbum ? "Single" : "")
            rule.padding(.vertical, size * 0.032)
            Spacer()
            switch status {
            case .loading:
                VStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    message("reading the back cover…")
                }
                .frame(maxWidth: .infinity)
            case .noAlbum:
                VStack(spacing: size * 0.04) {
                    SingleDisc(diameter: size * 0.24)
                        .frame(maxWidth: .infinity)
                        .padding(.trailing, underRecord)
                    message("No album for this one —\na single off the shelf.")
                }
            default:
                message("Couldn't read the back cover just now.\nFlip it again to try once more.")
            }
            Spacer()
            footer(catalogue: status == .noAlbum ? "V33 · 45" : nil)
        }
    }

    private func titleBlock(title: String, artist: String, meta: String) -> some View {
        VStack(alignment: .leading, spacing: size * 0.012) {
            Text(title)
                .font(.system(size: size * 0.066, weight: .heavy, design: .serif))
                .foregroundStyle(.white.opacity(0.95))
                .lineLimit(2)
                .minimumScaleFactor(0.6)
            Text(artist)
                .font(.system(size: size * 0.036, design: .serif))
                .foregroundStyle(.white.opacity(0.7))
                .lineLimit(1)
            if !meta.isEmpty {
                Text(meta.uppercased())
                    .font(.system(size: size * 0.019, weight: .semibold, design: .monospaced))
                    .kerning(1.6)
                    .foregroundStyle(.white.opacity(0.4))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.top, size * 0.008)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var rule: some View {
        Rectangle().fill(.white.opacity(0.14)).frame(height: 1)
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.system(size: size * 0.03, design: .serif).italic())
            .foregroundStyle(.white.opacity(0.45))
            .multilineTextAlignment(.center)
            .lineSpacing(size * 0.008)
            .frame(maxWidth: .infinity)
            .padding(.trailing, underRecord)
    }

    private func footer(catalogue: String?) -> some View {
        VStack(spacing: size * 0.018) {
            rule.opacity(0.6)
            HStack {
                Text("VINYL 33⅓ · STEREO")
                Spacer()
                if let catalogue { Text(catalogue) }
            }
            .font(.system(size: size * 0.017, weight: .semibold, design: .monospaced))
            .kerning(1.8)
            .foregroundStyle(.white.opacity(0.32))
            .lineLimit(1)
        }
    }

    // MARK: Tracklist

    private func tracklist(_ album: Album) -> some View {
        let tracks = album.tracks
        let current = Self.currentIndex(in: tracks, videoId: state.videoId, title: state.title)
        // Long albums get smaller type; if even that won't fit, it scrolls.
        let fontSize = max(size * (tracks.count > 20 ? 0.022 : tracks.count > 14 ? 0.024 : 0.026), 10)
        let half = (tracks.count + 1) / 2
        let columns = HStack(alignment: .top, spacing: size * 0.05) {
            side("SIDE A", tracks: Array(tracks.enumerated().prefix(half)),
                 current: current, fontSize: fontSize)
            side("SIDE B", tracks: Array(tracks.enumerated().dropFirst(half)),
                 current: current, fontSize: fontSize)
        }
        return ViewThatFits(in: .vertical) {
            columns
            ScrollView(showsIndicators: false) { columns.padding(.bottom, size * 0.04) }
                // Fades out at the foot, so it reads as "more below".
                .mask(LinearGradient(stops: [.init(color: .black, location: 0.88),
                                             .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
        }
    }

    private func side(_ name: String, tracks: [(offset: Int, element: AlbumTrack)],
                      current: Int?, fontSize: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: fontSize * 0.3) {
            Text(name)
                .font(.system(size: size * 0.018, weight: .heavy, design: .monospaced))
                .kerning(2.4)
                .foregroundStyle(.white.opacity(0.4))
                .padding(.bottom, fontSize * 0.2)
            ForEach(tracks, id: \.offset) { index, track in
                TrackRow(number: index + 1, track: track, isCurrent: index == current,
                         fontSize: fontSize,
                         onPlay: { commands.playAlbumTrack(videoId: $0) })
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    /// The playing song in the tracklist: by video, else by its title
    /// (the album's copy of a song can be a different upload of it).
    static func currentIndex(in tracks: [AlbumTrack], videoId: String?, title: String) -> Int? {
        if let videoId, let index = tracks.firstIndex(where: { $0.videoId == videoId }) {
            return index
        }
        let wanted = plainTitle(title)
        guard !wanted.isEmpty else { return nil }
        return tracks.firstIndex { plainTitle($0.title) == wanted }
    }

    /// "Dreams (2004 Remaster)" → "dreams", for matching.
    private static func plainTitle(_ title: String) -> String {
        title.replacingOccurrences(of: #"\s*[\(\[].*$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
            .lowercased()
    }

    /// "40 minutes" → "40 min": the meta line is set small.
    private static func shortened(_ meta: String) -> String {
        meta.replacingOccurrences(of: #"\bminutes?\b"#, with: "min", options: .regularExpression)
            .replacingOccurrences(of: #"\bhours?\b"#, with: "hr", options: .regularExpression)
            .replacingOccurrences(of: ",", with: "")
    }

    /// A made-up catalogue number, stable per album: "V33-1SBG-CDG".
    static func catalogueNumber(_ albumId: String) -> String {
        let code = albumId.replacingOccurrences(of: "MPREb_", with: "")
            .uppercased().filter { $0.isLetter || $0.isNumber }
        return "V33-" + code.prefix(4) + "-" + code.dropFirst(4).prefix(3)
    }
}

/// One line of the tracklist; a click plays it.
private struct TrackRow: View {
    let number: Int
    let track: AlbumTrack
    let isCurrent: Bool
    let fontSize: CGFloat
    let onPlay: (String) -> Void

    @State private var hovering = false

    private var playable: Bool {
        !isCurrent && track.videoId.map(PlayerController.isValidVideoId) == true
    }

    var body: some View {
        Button {
            if playable, let videoId = track.videoId { onPlay(videoId) }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: fontSize * 0.6) {
                Group {
                    if isCurrent {
                        Image(systemName: "play.fill")
                            .font(.system(size: fontSize * 0.6))
                            .foregroundStyle(Self.labelInk)
                    } else {
                        Text("\(number)")
                            .font(.system(size: fontSize * 0.8, weight: .medium, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.35))
                    }
                }
                .frame(width: fontSize * 1.3, alignment: .trailing)

                // The time runs on after the title, as printed on LP backs
                // (a column of its own would leave titles no room).
                Text("\(title)\(duration)")
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, fontSize * 0.18)
            .padding(.trailing, fontSize * 0.4)
            .background(RoundedRectangle(cornerRadius: 3)
                .fill(.white.opacity(isCurrent ? 0.08 : hovering && playable ? 0.04 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!playable)
        .onHover { hovering = $0 }
        .help(isCurrent ? "Now playing" : playable ? "Play “\(track.title)”" : "")
    }

    /// The record label's peach, for the now-playing mark.
    private static let labelInk = Color(red: 0.98, green: 0.72, blue: 0.55)

    private var title: Text {
        Text(Self.printed(track.title))
            .font(.system(size: fontSize, weight: isCurrent ? .bold : .regular, design: .serif))
            .foregroundStyle(.white.opacity(isCurrent ? 1 : hovering && playable ? 0.95 : 0.72))
    }

    private var duration: Text {
        Text(track.duration.isEmpty ? "" : "  " + track.duration)
            .font(.system(size: fontSize * 0.74, weight: .medium, design: .monospaced))
            .foregroundStyle(.white.opacity(isCurrent ? 0.7 : 0.34))
    }

    /// Reissue tags are noise on a back cover: "Dreams (2004 Remaster)" →
    /// "Dreams".
    private static func printed(_ title: String) -> String {
        title.replacingOccurrences(of: #"\s*(?:[\(\[][^\)\]]*remaster[^\)\]]*[\)\]]|-\s+[^-]*remaster.*)$"#,
                                   with: "", options: [.regularExpression, .caseInsensitive])
    }
}

/// A 7" single, printed faintly where a tracklist would be.
private struct SingleDisc: View {
    let diameter: CGFloat

    var body: some View {
        ZStack {
            ForEach(0..<5, id: \.self) { ring in
                Circle()
                    .stroke(.white.opacity(ring == 0 ? 0.16 : 0.06), lineWidth: 1)
                    .padding(diameter * 0.065 * CGFloat(ring))
            }
            Circle()
                .fill(.white.opacity(0.08))
                .frame(width: diameter * 0.36, height: diameter * 0.36)
            // The big 45 hole.
            Circle()
                .stroke(.white.opacity(0.16), lineWidth: 1)
                .frame(width: diameter * 0.16, height: diameter * 0.16)
        }
        .frame(width: diameter, height: diameter)
    }
}

/// The back's card colour: the cover's own hue, kept dark.
@MainActor
enum CoverTint {
    private static var last: (image: NSImage, tint: (hue: Double, saturation: Double))?

    static func color(for image: NSImage?) -> (hue: Double, saturation: Double) {
        guard let image else { return (0.03, 0.15) }
        if let last, last.image === image { return last.tint }
        let tint = average(image) ?? (0.03, 0.15)
        last = (image, tint)
        return tint
    }

    /// The cover's colour, weighted toward its vivid pixels (a plain
    /// average of most covers is mud).
    private static func average(_ image: NSImage) -> (hue: Double, saturation: Double)? {
        let side = 12
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                         isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: side * 4, bitsPerPixel: 32),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .medium
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()

        var red = 0.0, green = 0.0, blue = 0.0, total = 0.0
        for x in 0..<side {
            for y in 0..<side {
                guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                let weight = color.saturationComponent * color.brightnessComponent + 0.04
                red += color.redComponent * weight
                green += color.greenComponent * weight
                blue += color.blueComponent * weight
                total += weight
            }
        }
        guard total > 0 else { return nil }
        let mix = NSColor(deviceRed: red / total, green: green / total, blue: blue / total, alpha: 1)
        return (mix.hueComponent, min(mix.saturationComponent * 0.9, 0.6))
    }
}
