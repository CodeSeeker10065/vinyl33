import AppKit
import ImageIO

@MainActor
final class ArtworkLoader {
    static let shared = ArtworkLoader()

    /// Covers by URL, each with when it was last asked for: when full, the
    /// one unused longest goes (not the lot: the deck's and the crate's
    /// covers stay while something else, the album wall, loads many more).
    private var cache: [URL: (image: NSImage, used: UInt64)] = [:]
    private var clock: UInt64 = 0
    /// Deck + crate + a radio's queue (~50) + a shuffle's look-ahead.
    static let capacity = 200

    /// A queue song's cover if it's loaded already (no waiting).
    func cachedImage(forArtwork artwork: String) -> NSImage? {
        guard !artwork.isEmpty, let url = URL(string: PlayerController.upgradedArtworkURL(artwork)) else {
            return nil
        }
        return touch(url)
    }

    /// The cover at `url`, loaded once and kept. `keep: false` (the album
    /// wall, which holds its own covers while it's up) doesn't put a new
    /// one in the shared cache, so its 150 covers never push the deck's
    /// and the crate's out.
    func image(for url: URL, keep: Bool = true) async -> NSImage? {
        if let cached = touch(url) { return cached }
        let image: NSImage?
        if let videoId = Self.videoId(fromThumbnail: url) {
            image = await videoFrame(videoId: videoId)
        } else {
            image = await fetch(url)
        }
        guard let image else { return nil }
        if keep { store(image, for: url) }
        return image
    }

    /// Whether `url`'s cover is in the cache (doesn't count as a use).
    func holds(_ url: URL) -> Bool { cache[url] != nil }

    private func touch(_ url: URL) -> NSImage? {
        guard let hit = cache[url] else { return nil }
        clock += 1
        cache[url] = (hit.image, clock)
        return hit.image
    }

    private func store(_ image: NSImage, for url: URL) {
        if cache[url] == nil, cache.count >= Self.capacity,
           let oldest = cache.min(by: { $0.value.used < $1.value.used })?.key {
            cache[oldest] = nil
        }
        clock += 1
        cache[url] = (image, clock)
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
        // Decoded here, off the main thread: an image made straight from
        // the data would be decoded on first draw, on the main thread, in
        // the middle of the crate's (or the deck's) frame.
        guard let decoded = await Task.detached(priority: .userInitiated, operation: { Self.decode(data) }).value
        else { return NSImage(data: data) }
        return NSImage(cgImage: decoded, size: NSSize(width: decoded.width, height: decoded.height))
    }

    /// The picture in `data`, decoded now.
    nonisolated static func decode(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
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
