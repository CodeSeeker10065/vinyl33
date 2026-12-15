import AppKit
import Testing
@testable import Vinyl33

/// The cover cache: full, it lets go of the cover unused longest (not all
/// of them), and the album wall's covers never push the crate's out.
@MainActor @Suite struct ArtworkCacheTests {
    /// `count` small JPEG files in a fresh folder, as file URLs.
    static func covers(_ count: Int) throws -> [URL] {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("vinyl33-covers-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8,
                                      bitsPerSample: 8, samplesPerPixel: 3, hasAlpha: false,
                                      isPlanar: false, colorSpaceName: .deviceRGB,
                                      bytesPerRow: 0, bitsPerPixel: 0)!
        let jpeg = bitmap.representation(using: .jpeg, properties: [:])!
        return try (0..<count).map { i in
            let url = folder.appendingPathComponent("cover\(i).jpg")
            try jpeg.write(to: url)
            return url
        }
    }

    @Test func decodesOffTheMainThreadAtFullSize() async throws {
        let loader = ArtworkLoader()
        let url = try Self.covers(1)[0]
        let image = try #require(await loader.image(for: url))
        #expect(image.size == NSSize(width: 8, height: 8))
        #expect(loader.holds(url))
    }

    @Test func fullCacheDropsTheLeastRecentlyUsedOnly() async throws {
        let loader = ArtworkLoader()
        let urls = try Self.covers(ArtworkLoader.capacity + 1)
        for url in urls.dropLast() { _ = await loader.image(for: url) }
        // The first cover is looked at again, so the second is now the oldest.
        #expect(await loader.image(for: urls[0]) != nil)
        _ = await loader.image(for: urls.last!)
        #expect(loader.holds(urls[0]))
        #expect(!loader.holds(urls[1]))
        #expect(urls.dropFirst(2).allSatisfy { loader.holds($0) })
    }

    @Test func wallCoversDontPushTheCrateOut() async throws {
        let loader = ArtworkLoader()
        let urls = try Self.covers(50 + 150)
        let crate = urls.prefix(50), wall = urls.suffix(150)
        for url in crate { _ = await loader.image(for: url) }
        for url in wall { #expect(await loader.image(for: url, keep: false) != nil) }
        #expect(crate.allSatisfy { loader.holds($0) })
        #expect(!wall.contains { loader.holds($0) })
    }
}
