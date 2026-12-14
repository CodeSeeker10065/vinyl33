import AppKit

@MainActor
final class ArtworkLoader {
    static let shared = ArtworkLoader()

    private var cache: [URL: NSImage] = [:]

    /// A queue song's cover if it's loaded already (no waiting).
    func cachedImage(forArtwork artwork: String) -> NSImage? {
        guard !artwork.isEmpty, let url = URL(string: PlayerController.upgradedArtworkURL(artwork)) else {
            return nil
        }
        return cache[url]
    }

    func image(for url: URL) async -> NSImage? {
        if let cached = cache[url] { return cached }
        let image: NSImage?
        if let videoId = Self.videoId(fromThumbnail: url) {
            image = await videoFrame(videoId: videoId)
        } else {
            image = await fetch(url)
        }
        guard let image else { return nil }
        if cache.count > 160 { cache.removeAll() } // deck + crate + queue (a radio is ~50)
        cache[url] = image
        return image
    }

    /// `i.ytimg.com/vi/<id>/...`: a music video's thumbnail, not album art.
    static func videoId(fromThumbnail url: URL) -> String? {
        guard let host = url.host, host.hasSuffix("ytimg.com") else { return nil }
        let parts = url.pathComponents // ["/", "vi" | "vi_webp", id, file]
        guard let index = parts.firstIndex(where: { $0 == "vi" || $0 == "vi_webp" }),
              index + 1 < parts.count else { return nil }
        return parts[index + 1]
    }

    static func isVideoThumbnail(_ urlString: String) -> Bool {
        URL(string: urlString).flatMap(videoId(fromThumbnail:)) != nil
    }

    /// Music videos only have video thumbnails, and the usual ones are 4:3
    /// with black bars above and below the 16:9 picture — awful on a square
    /// sleeve. Take the full-HD frame (no bars); when a video has none, cut
    /// the bars off the standard thumbnail.
    private func videoFrame(videoId: String) async -> NSImage? {
        let base = "https://i.ytimg.com/vi/\(videoId)/"
        if let url = URL(string: base + "maxresdefault.jpg"),
           let image = await fetch(url), image.size.width >= 640 {
            return image // YouTube answers a missing one with a tiny 120×90 placeholder
        }
        guard let url = URL(string: base + "hqdefault.jpg"),
              let image = await fetch(url) else { return nil }
        return Self.cropLetterbox(image)
    }

    private func fetch(_ url: URL) async -> NSImage? {
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode ?? 200 == 200 else { return nil }
        return NSImage(data: data)
    }

    /// The 16:9 band in the middle of a 4:3 thumbnail.
    private static func cropLetterbox(_ image: NSImage) -> NSImage {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return image }
        let width = CGFloat(cg.width), height = CGFloat(cg.height)
        let bandHeight = (width * 9 / 16).rounded()
        guard bandHeight < height else { return image }
        let rect = CGRect(x: 0, y: ((height - bandHeight) / 2).rounded(),
                          width: width, height: bandHeight)
        guard let cropped = cg.cropping(to: rect) else { return image }
        return NSImage(cgImage: cropped, size: NSSize(width: width, height: bandHeight))
    }
}
