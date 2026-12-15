import AppKit
import AVFoundation
import ImageIO
import SwiftUI
import Testing
import UniformTypeIdentifiers
@testable import Vinyl33

/// Offscreen renders of the album wall (ImageRenderer only: no window, no
/// web view, no network). Runs only when VINYL33_WALL_RENDER names an
/// output folder:
///   VINYL33_WALL_RENDER=build/album-wall-preview swift test --filter AlbumWallRender
@MainActor @Suite(.enabled(if: ProcessInfo.processInfo.environment["VINYL33_WALL_RENDER"] != nil))
struct AlbumWallRenderTests {
    let out = ProcessInfo.processInfo.environment["VINYL33_WALL_RENDER"] ?? ""
    static let size = CGSize(width: 1440, height: 900)

    @Test func stillsAndClip() async throws {
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let model = Self.stagedModel()

        render(model, t: 4, to: "wall-1-idle.png")
        model.previewHover = model.items[7].id
        render(model, t: 4, to: "wall-2-hover.png")
        model.previewHover = nil
        render(AlbumWallView(model: model, fixedTime: 4).frame(width: 1100, height: 700),
               size: CGSize(width: 1100, height: 700), to: "wall-3-smaller-window.png")

        // A click: the record takes the centre; "cueing" once it's slow.
        model.show()
        model.choose(model.items[3])
        render(model, t: 4, to: "wall-4-cueing.png")
        try await Task.sleep(for: .milliseconds(900))
        render(model, t: 4, to: "wall-5-cueing-slow.png")

        // The drift: 10 s at 30 fps, assembled offscreen.
        let film = (out as NSString).appendingPathComponent("frames")
        try? FileManager.default.removeItem(atPath: film)
        try FileManager.default.createDirectory(atPath: film, withIntermediateDirectories: true)
        let clip = Self.stagedModel()
        for frame in 0..<300 {
            render(clip, t: Double(frame) / 30, to: "frames/f\(String(format: "%04d", frame)).png")
        }
        Encoder.mp4(from: film, to: (out as NSString).appendingPathComponent("wall-drift.mp4"), fps: 30)
        Encoder.gif(from: film, to: (out as NSString).appendingPathComponent("wall-drift.gif"),
                    sourceFPS: 30, step: 2, width: 720)
        try? FileManager.default.removeItem(atPath: film)
    }

    // MARK: Helpers

    private func render(_ model: AlbumWallModel, t: Double, to name: String) {
        render(AlbumWallView(model: model, fixedTime: t).frame(width: Self.size.width, height: Self.size.height),
               size: Self.size, to: name)
    }

    private func render(_ view: some View, size: CGSize, to name: String) {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, .dark))
        renderer.proposedSize = ProposedViewSize(size)
        renderer.scale = 1
        guard let cg = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else {
            Issue.record("render failed: \(name)")
            return
        }
        try? png.write(to: URL(fileURLWithPath: (out as NSString).appendingPathComponent(name)))
    }

    /// A wall of made-up covers (generated, keyed so the store finds them).
    static func stagedModel() -> AlbumWallModel {
        let model = AlbumWallModel(state: PlayerState(), sources: AlbumWallSources(
            home: { nil }, library: { [] }, recents: { [] }))
        let names: [(String, String, WallItem.Kind)] = [
            ("Golden Hour", "JVKE", .song), ("Midnight City", "M83", .song), ("Supermix", "For you", .playlist),
            ("Rumours", "Fleetwood Mac", .album), ("Redbone", "Childish Gambino", .song), ("Blonde", "Frank Ocean", .album),
            ("Currents", "Tame Impala", .album), ("Kind of Blue", "Miles Davis", .album), ("Chill Mix", "For you", .playlist),
            ("Discovery", "Daft Punk", .album), ("In Rainbows", "Radiohead", .album), ("Back to Black", "Amy Winehouse", .album),
            ("Purple Rain", "Prince", .album), ("Homogenic", "Björk", .album), ("Moon Safari", "Air", .album),
            ("Blue", "Joni Mitchell", .album), ("Igor", "Tyler, The Creator", .album), ("Is This It", "The Strokes", .album),
            ("Ruby", "JENNIE", .album), ("1989", "Taylor Swift", .album), ("Pony", "Rex Orange County", .album),
            ("DAMN.", "Kendrick Lamar", .album), ("Melodrama", "Lorde", .album), ("Ctrl", "SZA", .album),
            ("Titanic Rising", "Weyes Blood", .album), ("Punisher", "Phoebe Bridgers", .album), ("Bloom", "Beach House", .album),
            ("Aja", "Steely Dan", .album), ("Pet Sounds", "The Beach Boys", .album), ("Voodoo", "D'Angelo", .album),
            ("Remain in Light", "Talking Heads", .album), ("Hounds of Love", "Kate Bush", .album), ("Swimming", "Mac Miller", .album),
            ("Focus Mix", "For you", .playlist), ("Nights", "Frank Ocean", .song), ("Dreams", "Fleetwood Mac", .song),
        ]
        var items: [WallItem] = []
        for (index, entry) in names.enumerated() {
            let key = "wall-preview:\(index)"
            model.images.put(Covers.cover(index: index, title: entry.0, artist: entry.1), for: key)
            items.append(WallItem(kind: entry.2, title: entry.0, subtitle: entry.1, artworkURL: key,
                                  videoId: entry.2 == .song ? "vid\(index)abcd" : nil,
                                  playlistId: entry.2 == .playlist ? "RDTMAK\(index)abcdef" : nil,
                                  browseId: entry.2 == .album ? "MPREb_test\(index)xx" : nil))
        }
        let lastKey = "wall-preview:last"
        model.images.put(ColoredVinylDebug.cover(named: "warm"), for: lastKey)
        model.stage(items: items, lastSpun: WallItem(kind: .song, title: "Less than a Lover", subtitle: "JENNIE",
                                                     artworkURL: lastKey, videoId: "lastSpun01"))
        return model
    }
}

/// Generated covers: gradients, shapes and a little type.
private enum Covers {
    static let palettes: [[(Double, Double, Double)]] = [
        [(0.93, 0.36, 0.25), (0.98, 0.78, 0.42), (0.18, 0.10, 0.14)],
        [(0.12, 0.30, 0.55), (0.55, 0.78, 0.92), (0.96, 0.93, 0.86)],
        [(0.86, 0.80, 0.70), (0.20, 0.20, 0.22), (0.80, 0.22, 0.20)],
        [(0.10, 0.36, 0.30), (0.86, 0.70, 0.30), (0.95, 0.92, 0.84)],
        [(0.55, 0.30, 0.70), (0.96, 0.55, 0.70), (0.14, 0.08, 0.22)],
        [(0.96, 0.84, 0.30), (0.10, 0.10, 0.12), (0.92, 0.40, 0.18)],
        [(0.80, 0.86, 0.88), (0.30, 0.42, 0.50), (0.08, 0.10, 0.14)],
        [(0.62, 0.12, 0.14), (0.95, 0.80, 0.70), (0.25, 0.05, 0.08)],
        [(0.20, 0.55, 0.62), (0.95, 0.60, 0.40), (0.10, 0.18, 0.24)],
        [(0.92, 0.90, 0.84), (0.10, 0.10, 0.10), (0.85, 0.65, 0.20)],
        [(0.35, 0.22, 0.15), (0.85, 0.55, 0.30), (0.98, 0.90, 0.75)],
        [(0.06, 0.06, 0.08), (0.95, 0.25, 0.45), (0.30, 0.85, 0.85)],
    ]

    static func cover(index: Int, title: String, artist: String) -> NSImage {
        let colors = palettes[(index * 5 + 3) % palettes.count]
        func c(_ i: Int, _ a: Double = 1) -> NSColor {
            let rgb = colors[i % 3]
            return NSColor(red: rgb.0, green: rgb.1, blue: rgb.2, alpha: a)
        }
        let r = Double((index * 37) % 100) / 100
        return NSImage(size: NSSize(width: 300, height: 300), flipped: false) { rect in
            switch index % 6 {
            case 0:
                NSGradient(colors: [c(0), c(1)])?.draw(in: rect, angle: -90)
                c(2, 0.9).setFill()
                NSBezierPath(ovalIn: NSRect(x: 40 + r * 100, y: 80, width: 140, height: 140)).fill()
            case 1:
                c(2).setFill(); rect.fill()
                for k in 0..<10 {
                    (k % 2 == 0 ? c(0) : c(1)).setFill()
                    NSBezierPath(rect: NSRect(x: Double(k) * 30, y: 0, width: 15, height: 300)).fill()
                }
            case 2:
                c(1).setFill(); rect.fill()
                c(0).setFill(); NSBezierPath(rect: NSRect(x: 0, y: 0, width: 300, height: 110 + r * 40)).fill()
                c(2).setFill(); NSBezierPath(ovalIn: NSRect(x: 60 + r * 80, y: 130, width: 120, height: 120)).fill()
            case 3:
                c(2).setFill(); rect.fill()
                for k in (1...9).reversed() {
                    (k % 2 == 0 ? c(0) : c(1)).setFill()
                    let d = Double(k) * 48
                    NSBezierPath(ovalIn: NSRect(x: 150 - d / 2, y: 150 - d / 2, width: d, height: d)).fill()
                }
            case 4:
                c(0).setFill(); rect.fill()
                for x in 0..<8 { for y in 0..<8 {
                    ((x + y) % 3 == 0 ? c(2) : c(1)).setFill()
                    let s = 10 + 12 * abs(sin(Double(x + y) * 0.6 + r))
                    NSBezierPath(ovalIn: NSRect(x: 19 + Double(x) * 37 - s / 2, y: 19 + Double(y) * 37 - s / 2, width: s, height: s)).fill()
                }}
            default:
                c(1).setFill(); rect.fill()
                let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 250, weight: .black), .foregroundColor: c(0)]
                (String(title.prefix(1)).uppercased() as NSString).draw(at: NSPoint(x: 30, y: -40), withAttributes: attrs)
            }
            let ink = NSColor(white: 1, alpha: 0.88)
            (artist.uppercased() as NSString).draw(at: NSPoint(x: 16, y: 270), withAttributes: [
                .font: NSFont.systemFont(ofSize: 15, weight: .heavy), .foregroundColor: ink])
            return true
        }
    }
}

/// Frames → GIF (ImageIO) and MP4 (AVAssetWriter, H.264); no other tools.
private enum Encoder {
    static func frames(in folder: String) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { $0.hasSuffix(".png") }.sorted()
            .map { URL(fileURLWithPath: folder).appendingPathComponent($0) }
    }

    static func image(_ url: URL) -> CGImage? {
        CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }

    static func gif(from folder: String, to path: String, sourceFPS: Double, step: Int, width: Int) {
        let urls = frames(in: folder).enumerated().filter { $0.offset % step == 0 }.map(\.element)
        guard let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL,
                                                         UTType.gif.identifier as CFString, urls.count, nil) else { return }
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let delay = Double(step) / sourceFPS
        let props = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay,
                                                     kCGImagePropertyGIFUnclampedDelayTime: delay]] as CFDictionary
        for url in urls {
            guard let full = image(url) else { continue }
            let height = full.height * width / full.width
            guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { continue }
            ctx.interpolationQuality = .high
            ctx.draw(full, in: CGRect(x: 0, y: 0, width: width, height: height))
            if let small = ctx.makeImage() { CGImageDestinationAddImage(dest, small, props) }
        }
        CGImageDestinationFinalize(dest)
    }

    static func mp4(from folder: String, to path: String, fps: Int32) {
        let urls = frames(in: folder)
        guard let first = urls.first.flatMap(image) else { return }
        let url = URL(fileURLWithPath: path)
        try? FileManager.default.removeItem(at: url)
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: first.width, AVVideoHeightKey: first.height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 8_000_000],
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
            kCVPixelBufferWidthKey as String: first.width, kCVPixelBufferHeightKey as String: first.height,
        ])
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        for (index, frameURL) in urls.enumerated() {
            guard let frame = image(frameURL), let pool = adaptor.pixelBufferPool else { continue }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            guard let buffer else { continue }
            CVPixelBufferLockBaseAddress(buffer, [])
            CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: frame.width, height: frame.height,
                      bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)?
                .draw(frame, in: CGRect(x: 0, y: 0, width: frame.width, height: frame.height))
            CVPixelBufferUnlockBaseAddress(buffer, [])
            while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.005) }
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: fps))
        }
        input.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
    }
}
