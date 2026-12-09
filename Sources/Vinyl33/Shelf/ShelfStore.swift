import AppKit
import ImageIO
import Observation

/// One saved album from the YouTube Music library.
struct ShelfAlbum: Decodable, Equatable, Identifiable, Sendable {
    var title: String
    var artist: String
    var year: String
    var thumbnail: String
    /// The album page (MPREb_…).
    var browseId: String
    /// The album's own playlist (OLAK5uy_…), what Play album plays.
    var playlistId: String

    var id: String { browseId.isEmpty ? playlistId + "|" + title : browseId }

    /// IDs are spliced into page scripts, so only accept the real shapes.
    static func isValidPlaylistId(_ id: String) -> Bool {
        id.range(of: #"^[A-Za-z0-9_-]{10,80}$"#, options: .regularExpression) != nil
    }

    static func isValidBrowseId(_ id: String) -> Bool {
        id.range(of: #"^MPRE[A-Za-z0-9_-]{4,80}$"#, options: .regularExpression) != nil
    }

    var canPlay: Bool { Self.isValidPlaylistId(playlistId) || Self.isValidBrowseId(browseId) }

    /// Filed the record-store way: by artist, "The" left off.
    var sortKey: String {
        var key = (artist.isEmpty ? title : artist)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespaces)
        if key.hasPrefix("the ") { key.removeFirst(4) }
        return key
    }

    /// The divider it's filed behind: A–Z, or # for everything else.
    var letter: String {
        guard let first = sortKey.unicodeScalars.first,
              ("a"..."z").contains(Character(first)) else { return "#" }
        return String(first).uppercased()
    }

    /// The same record as the queue crate's pieces draw it (sleeve, vinyl).
    var record: QueueItem {
        QueueItem(key: id, videoId: "", title: title, artist: artist, duration: "",
                  artwork: thumbnail, current: false, autoplay: false)
    }

    /// Stable per album (hashValue changes per launch): spine thickness etc.
    var seed: Int {
        id.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) % 100_003 }
    }
}

/// The listener's saved albums, kept for the session. Read only while the
/// shelf is open: on first open, then again in the background when it's
/// reopened after a while. Never polled.
@MainActor
@Observable
final class ShelfStore {
    static let shared = ShelfStore()

    enum Status: Equatable {
        case idle, loading, loaded, signedOut
        case failed(String)
    }

    /// Sorted A–Z by artist (then year, then title).
    private(set) var albums: [ShelfAlbum] = []
    private(set) var status: Status = .idle
    /// Re-reading in the background with the records already up.
    private(set) var refreshing = false
    /// Play album in flight (that record's ID).
    var cueing: String?

    private var loadedAt: Date?
    /// Snapshot records: never read the page over them.
    private var staged = false
    private var task: Task<Void, Never>?
    private static let staleAfter: TimeInterval = 5 * 60

    /// The shelf opened: read the library if there's nothing yet, or
    /// refresh quietly if what's up is more than a few minutes old.
    func open(bridge: WebBridge) {
        guard !staged else { return }
        if status == .loaded, let loadedAt, Date.now.timeIntervalSince(loadedAt) < Self.staleAfter {
            return
        }
        load(bridge: bridge)
    }

    /// The shelf closed: stop waiting on a read (the page finishes it, the
    /// answer is dropped).
    func close() {
        task?.cancel()
        task = nil
        refreshing = false
        if status == .loading { status = .idle }
    }

    func load(bridge: WebBridge) {
        task?.cancel()
        let quiet = status == .loaded && !albums.isEmpty
        if quiet { refreshing = true } else { status = .loading }
        task = Task { [weak self] in
            let result = await bridge.fetchLibraryAlbums()
            guard let self, !Task.isCancelled else { return }
            self.refreshing = false
            switch result {
            case .albums(let list):
                self.albums = Self.filed(list)
                self.status = .loaded
                self.loadedAt = .now
            case .signedOut:
                self.albums = []
                self.status = .signedOut
            case .failure(let message):
                // A failed background refresh keeps the records up.
                if !quiet { self.status = .failed(message) }
            }
        }
    }

    /// Deduped and filed A–Z by artist.
    static func filed(_ list: [ShelfAlbum]) -> [ShelfAlbum] {
        var seen = Set<String>()
        return list
            .filter { seen.insert($0.id).inserted }
            .sorted {
                let byArtist = $0.sortKey.localizedStandardCompare($1.sortKey)
                if byArtist != .orderedSame { return byArtist == .orderedAscending }
                if $0.year != $1.year { return $0.year < $1.year }
                return $0.title.localizedStandardCompare($1.title) == .orderedAscending
            }
    }

    /// Snapshot/debug hook: records without touching the page.
    func stage(albums: [ShelfAlbum], status: Status) {
        self.albums = Self.filed(albums)
        self.status = status
        loadedAt = .now
        staged = true
    }
}

// MARK: - Spine colours

/// A colour from each cover for its spine: the dominant vivid hue of a tiny
/// downsample (or the plain average for black-and-white covers), worked
/// out off the main thread and cached for the session.
@MainActor
final class SpinePalette {
    static let shared = SpinePalette()

    struct RGB: Sendable, Equatable {
        var r: Double, g: Double, b: Double
    }

    private var cache: [String: RGB] = [:]
    private var misses: Set<String> = []

    func cached(_ urlString: String) -> RGB? { cache[urlString] }

    /// Snapshot/debug hook: work out a local cover's colour right away.
    func prime(fileURL urlString: String) {
        guard let url = URL(string: urlString), url.isFileURL,
              let data = try? Data(contentsOf: url) else { return }
        cache[urlString] = Self.dominant(in: data)
    }

    func color(for urlString: String) async -> RGB? {
        if let hit = cache[urlString] { return hit }
        guard !urlString.isEmpty, !misses.contains(urlString),
              let url = URL(string: urlString) else { return nil }
        let data: Data
        do {
            let (body, response) = try await URLSession.shared.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode ?? 200 == 200 else {
                misses.insert(urlString)
                return nil
            }
            data = body
        } catch {
            return nil // offline / cancelled: try again next time
        }
        let rgb = await Task.detached(priority: .utility) { Self.dominant(in: data) }.value
        if let rgb { cache[urlString] = rgb } else { misses.insert(urlString) }
        return rgb
    }

    nonisolated static func dominant(in data: Data) -> RGB? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 48,
              ] as CFDictionary) else { return nil }
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side,
                                          bitsPerComponent: 8, bytesPerRow: side * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.interpolationQuality = .medium
            context.draw(thumb, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }

        // Twelve hue buckets weighted by vividness; the plain mean too.
        var buckets = [(w: Double, r: Double, g: Double, b: Double)](repeating: (0, 0, 0, 0), count: 12)
        var mean = (r: 0.0, g: 0.0, b: 0.0)
        let count = Double(side * side)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = Double(pixels[i]) / 255, g = Double(pixels[i + 1]) / 255, b = Double(pixels[i + 2]) / 255
            mean.r += r; mean.g += g; mean.b += b
            let maxC = max(r, g, b), minC = min(r, g, b)
            let saturation = maxC > 0 ? (maxC - minC) / maxC : 0
            guard saturation > 0.25, maxC > 0.2 else { continue }
            var hue: Double
            if maxC == r { hue = (g - b) / (maxC - minC) }
            else if maxC == g { hue = 2 + (b - r) / (maxC - minC) }
            else { hue = 4 + (r - g) / (maxC - minC) }
            hue = (hue / 6).truncatingRemainder(dividingBy: 1)
            if hue < 0 { hue += 1 }
            let weight = saturation * maxC
            let index = min(Int(hue * 12), 11)
            buckets[index].w += weight
            buckets[index].r += r * weight
            buckets[index].g += g * weight
            buckets[index].b += b * weight
        }
        let vivid = buckets.reduce(0) { $0 + $1.w }
        if vivid > count * 0.06, let top = buckets.max(by: { $0.w < $1.w }), top.w > 0 {
            return RGB(r: top.r / top.w, g: top.g / top.w, b: top.b / top.w)
        }
        return RGB(r: mean.r / count, g: mean.g / count, b: mean.b / count)
    }
}
