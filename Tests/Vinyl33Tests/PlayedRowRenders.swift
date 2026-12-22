import AppKit
import SwiftUI
import Testing
@testable import Vinyl33

/// The bottom bar's played row, offscreen, with made-up covers of every kind
/// (bright, dark, white, all type, photo-like): the whole window at four sizes,
/// the bar close up at 2x and at 1x, and search opened with ⌘F, on one contact
/// sheet. Runs only when asked:
///   VINYL33_PLAYED_ROW_RENDER=<folder> swift test --filter PlayedRowRenders
@MainActor @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["VINYL33_PLAYED_ROW_RENDER"] != nil))
struct PlayedRowRenders {
    let out = ProcessInfo.processInfo.environment["VINYL33_PLAYED_ROW_RENDER"] ?? ""
    static let sizes = [CGSize(width: 1120, height: 700), CGSize(width: 1440, height: 900),
                        CGSize(width: 900, height: 580), CGSize(width: 1920, height: 1080)]

    @Test func sheet() async throws {
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let entries = try await covers()
        for size in Self.sizes {
            try await shoot(size, entries: entries).write(to: file("bar-\(Int(size.width))"))
        }
        try await shoot(Self.sizes[0], entries: entries, pixels: 1).write(to: file("bar-1120-1x"))
        for size in Self.sizes {
            try await shoot(size, entries: entries, search: true).write(to: file("search-\(Int(size.width))"))
        }
        try await shoot(Self.sizes[0], entries: entries, pixels: 1, search: true).write(to: file("search-1120-1x"))
        try contactSheet()
    }

    private func file(_ name: String) -> URL { URL(fileURLWithPath: out).appendingPathComponent(name + ".png") }

    /// `search`: open it with ⌘F and type a few words first.
    private func shoot(_ size: CGSize, entries: [HistoryEntry], pixels: Int = 2, search: Bool = false) async throws -> Data {
        let rig = TourRig(size: size, pixels: CGFloat(pixels), history: HistoryStore(entries: entries))
        rig.state.title = "Slow Rotation (Night Version)"
        rig.state.artist = "Nova Lane"
        try await rig.play()
        try await rig.settle(1.6)
        if search {
            let commandF = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                                                         windowNumber: rig.window.windowNumber, context: nil, characters: "f",
                                                         charactersIgnoringModifiers: "f", isARepeat: false, keyCode: 3))
            #expect(rig.window.performKeyEquivalent(with: commandF))
            try await rig.settle(0.3)
            (rig.window.firstResponder as? NSTextView)?.insertText("slow rotation", replacementRange: NSRange(location: 0, length: 0))
            try await rig.settle(1.3)
        }
        let layer = try #require(rig.hosting.layer)
        let camera = try #require(TourRig.Camera(layer, size: size, scale: pixels))
        return try #require(await camera.png())
    }

    // MARK: - Covers

    /// 24 records, every kind of cover, drawn here (no real album art).
    private func covers() async throws -> [HistoryEntry] {
        let folder = URL(fileURLWithPath: out).appendingPathComponent("covers")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let kinds: [(String, (NSRect) -> Void)] = [
            ("Pop Rocks", { r in Self.fill(r, .systemPink); Self.circle(r, 0.18, 0.3, 0.75, .systemYellow) }),
            ("Midnight", { r in Self.fill(r, NSColor(white: 0.05, alpha: 1)); Self.words(r, "midnight", 22, NSColor(white: 0.45, alpha: 1), at: 0.12) }),
            ("White Room", { r in Self.fill(r, NSColor(white: 0.96, alpha: 1)); Self.words(r, "white room", 16, .black, at: 0.1) }),
            ("NIGHT DRIVE TAPES", { r in Self.fill(r, .systemYellow); Self.words(r, "NIGHT\nDRIVE\nTAPES", 46, .black, at: 0.08, bold: true) }),
            ("Sunset Boulevard", { r in Self.gradient(r, [.systemPurple, .systemOrange, .systemYellow]) }),
            ("Stripes", { r in Self.fill(r, .white); for i in stride(from: 0, to: 10, by: 2) { NSColor.black.setFill(); NSRect(x: 0, y: CGFloat(i) * r.height / 10, width: r.width, height: r.height / 10).fill() } }),
            ("Blue Hour", { r in Self.gradient(r, [NSColor(red: 0.02, green: 0.05, blue: 0.25, alpha: 1), .systemTeal]) }),
            ("Red Dot", { r in Self.fill(r, NSColor(white: 0.93, alpha: 1)); Self.circle(r, 0.5, 0.5, 0.5, .systemRed) }),
            ("Black Album", { r in Self.fill(r, .black) }),
            ("Greatest Hits Vol. 2", { r in Self.fill(r, .systemBlue); Self.words(r, "GREATEST\nHITS\nVOL. 2", 34, .white, at: 0.1, bold: true) }),
            ("Forest Floor", { r in Self.gradient(r, [NSColor(red: 0.1, green: 0.25, blue: 0.1, alpha: 1), NSColor(red: 0.55, green: 0.45, blue: 0.2, alpha: 1)]) }),
            ("Paper Moons", { r in Self.fill(r, NSColor(red: 0.95, green: 0.9, blue: 0.8, alpha: 1)); Self.circle(r, 0.62, 0.62, 0.4, NSColor(white: 0.2, alpha: 1)); Self.words(r, "paper moons", 18, .black, at: 0.08) }),
        ]
        var entries: [HistoryEntry] = []
        for i in 0..<24 {
            let (title, draw) = kinds[i % kinds.count]
            let image = NSImage(size: NSSize(width: 300, height: 300), flipped: false) { rect in
                draw(rect)
                return true
            }
            let tiff = try #require(image.tiffRepresentation)
            let png = try #require(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
            let url = folder.appendingPathComponent("\(i).png")
            try png.write(to: url)
            _ = await ArtworkLoader.shared.image(for: url)
            entries.append(HistoryEntry(title: i == 0 ? "Slow Rotation (Night Version)" : title,
                                        artist: i == 0 ? "Nova Lane" : "Artist \(i)", videoId: "vid\(i)",
                                        artworkURL: url.absoluteString, playedAt: .now))
        }
        return entries
    }

    private static func fill(_ r: NSRect, _ color: NSColor) { color.setFill(); r.fill() }
    private static func circle(_ r: NSRect, _ x: CGFloat, _ y: CGFloat, _ d: CGFloat, _ color: NSColor) {
        color.setFill()
        NSBezierPath(ovalIn: NSRect(x: r.width * x - r.width * d / 2, y: r.height * y - r.height * d / 2,
                                    width: r.width * d, height: r.height * d)).fill()
    }
    private static func gradient(_ r: NSRect, _ colors: [NSColor]) { NSGradient(colors: colors)?.draw(in: r, angle: 90) }
    private static func words(_ r: NSRect, _ text: String, _ size: CGFloat, _ color: NSColor, at inset: CGFloat, bold: Bool = false) {
        let font = bold ? NSFont.systemFont(ofSize: size, weight: .black) : NSFont.systemFont(ofSize: size, weight: .regular)
        let attributed = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        let bounds = attributed.boundingRect(with: r.size, options: [.usesLineFragmentOrigin])
        attributed.draw(at: CGPoint(x: r.width * inset, y: r.height - r.height * inset - bounds.height))
    }

    // MARK: - The sheet

    private func contactSheet() throws {
        let wide: CGFloat = 2224
        func size(_ w: Int) -> CGSize { Self.sizes.first { Int($0.width) == w }! }
        let bars = try [1120, 1440, 900, 1920].map { w in (w, try bar("bar-\(w)", width: min(wide, CGFloat(w) * 1.55), size: size(w))) }
        let full1 = try full("bar-1120", width: 1100, size: size(1120)), full2 = try full("bar-1440", width: 1100, size: size(1440))
        let rowAt2x = try zoom("bar-1120", size: size(1120), scale: 2), rowAt1x = try zoom("bar-1120-1x", size: size(1120), scale: 1)
        let searches = try [1120, 1440, 900, 1920].map { w in (w, try bar("search-\(w)", width: min(wide, CGFloat(w) * 1.55), size: size(w))) }
        let searchAt1x = try zoom("search-1120-1x", size: size(1120), scale: 1)
        let searching = try zoom("search-1440", size: size(1440), scale: 2)
        let sheet = VStack(alignment: .leading, spacing: 22) {
            Text("The played row: side by side, search as a magnifier").font(.system(size: 40, weight: .bold, design: .serif))
            Text("Prev / play / next as before. Song name 150 pt, faded at its end; progress line 120 pt; search a round magnifier: a click or ⌘F unfolds it into the field in 0.35 s, and the played row slides right to make room (the covers that no longer fit fade), so the field never lies over a cover; it folds back on a click elsewhere, leaving the window, Esc or a search. The played records get the room that's left, whole records only.")
                .font(.system(size: 17)).opacity(0.8)
            HStack(alignment: .top, spacing: 24) {
                labelled("1120 × 700, the size it opens at", full1)
                labelled("1440 × 900", full2)
            }
            ForEach(bars.indices, id: \.self) { i in labelled("BAR · \(bars[i].0) wide", bars[i].1) }
            HStack(alignment: .top, spacing: 24) {
                labelled("THE ROW AT 2x (a Retina screen)", rowAt2x)
                labelled("THE ROW AT 1x (an ordinary screen)", rowAt1x)
            }
            HStack(alignment: .top, spacing: 24) {
                labelled("⌘F: the field beside the row, not over it", searching)
                labelled("the same at 1x (an ordinary screen)", searchAt1x)
            }
            ForEach(searches.indices, id: \.self) { i in labelled("SEARCH OPEN · \(searches[i].0) wide", searches[i].1) }
        }
        .foregroundStyle(.white)
        .padding(44)
        .frame(width: wide + 88, alignment: .leading)
        .background(Color(red: 0.07, green: 0.06, blue: 0.06))
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 1
        let cg = try #require(renderer.cgImage)
        try #require(NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]))
            .write(to: file("00-contact-sheet"))
    }

    private func labelled(_ label: String, _ view: some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label.uppercased()).font(.system(size: 14, weight: .heavy)).tracking(1.5).opacity(0.55)
            view
        }
    }

    private func image(_ name: String) throws -> CGImage {
        try #require(NSBitmapImageRep(data: Data(contentsOf: file(name)))?.cgImage)
    }

    private func full(_ name: String, width: CGFloat, size: CGSize) throws -> AnyView {
        let cg = try image(name)
        return AnyView(Image(decorative: cg, scale: 1).resizable().interpolation(.high)
            .frame(width: width, height: width * size.height / size.width)
            .clipShape(RoundedRectangle(cornerRadius: 8)))
    }

    private func bar(_ name: String, width: CGFloat, size: CGSize) throws -> AnyView {
        let cg = try image(name)
        let scale = CGFloat(cg.width) / size.width
        let crop = try #require(cg.cropping(to: CGRect(x: 0, y: CGFloat(cg.height) - 88 * scale, width: CGFloat(cg.width), height: 88 * scale)))
        return AnyView(Image(decorative: crop, scale: 1).resizable().interpolation(.high)
            .frame(width: width, height: width * 88 / size.width)
            .clipShape(RoundedRectangle(cornerRadius: 6)))
    }

    /// The bar's right end, at its own pixels, shown 2 pt to a pixel at 1x
    /// (nearest neighbour, so a blurred edge would show).
    private func zoom(_ name: String, size: CGSize, scale: CGFloat) throws -> AnyView {
        let cg = try image(name)
        let crop = try #require(cg.cropping(to: CGRect(x: (size.width - 600) * scale, y: CGFloat(cg.height) - 88 * scale,
                                                       width: 600 * scale, height: 88 * scale)))
        return AnyView(Image(decorative: crop, scale: 1).resizable().interpolation(scale == 1 ? .none : .high)
            .frame(width: 1100, height: 1100 * 88 / 600)
            .clipShape(RoundedRectangle(cornerRadius: 6)))
    }
}
