import AppKit
import SwiftUI

// Debug hooks for the headless snapshot renderer (VINYL33_SNAPSHOT):
//   VINYL33_SNAPSHOT_VINYL = a VinylLook (translucent, marble, starburst, black…)
//   VINYL33_SNAPSHOT_COVER = teal | warm | grey | rose | forest | red | blue | amber | violet | sky | pinkblue
//   VINYL33_SNAPSHOT_VIEW  = vinyls  (every look, labelled like a reference sheet)

@MainActor
enum ColoredVinylDebug {
    /// Only ever set in a debug snapshot run.
    nonisolated static let forcedLook: VinylLook? = {
        let env = ProcessInfo.processInfo.environment
        guard env["VINYL33_SNAPSHOT"] != nil, let raw = env["VINYL33_SNAPSHOT_VINYL"] else { return nil }
        return raw == "solid" ? .translucent : VinylLook(rawValue: raw)
    }()

    static let coverNames = ["teal", "warm", "grey", "rose", "forest", "red", "blue", "amber",
                             "violet", "sky", "pinkblue"]

    /// Fake covers, from the default teal/indigo gradient to a greyscale
    /// one (should press black) and a sky for the picture disc.
    static func cover(named name: String) -> NSImage {
        NSImage(size: NSSize(width: 544, height: 544), flipped: false) { rect in
            func rgb(_ r: Double, _ g: Double, _ b: Double) -> NSColor {
                NSColor(red: r, green: g, blue: b, alpha: 1)
            }
            func gradient(_ colors: [NSColor], _ angle: CGFloat) {
                NSGradient(colors: colors)?.draw(in: rect, angle: angle)
            }
            switch name {
            case "warm":
                gradient([rgb(0.98, 0.78, 0.35), rgb(0.93, 0.42, 0.20), rgb(0.45, 0.10, 0.12)], -90)
                NSColor(white: 0.05, alpha: 1).setFill()
                NSBezierPath(ovalIn: NSRect(x: 170, y: -120, width: 420, height: 300)).fill()
            case "grey":
                gradient([NSColor(white: 0.85, alpha: 1), NSColor(white: 0.12, alpha: 1)], 60)
                NSColor(white: 0.3, alpha: 1).setFill()
                NSBezierPath(ovalIn: NSRect(x: 140, y: 160, width: 260, height: 260)).fill()
                rgb(0.8, 0.1, 0.1).setFill() // a small red logo
                NSBezierPath(rect: NSRect(x: 30, y: 490, width: 60, height: 24)).fill()
            case "rose":
                gradient([rgb(0.98, 0.62, 0.75), rgb(0.62, 0.32, 0.82)], 30)
            case "forest":
                rgb(0.12, 0.42, 0.30).setFill(); rect.fill()
                rgb(0.93, 0.72, 0.22).setFill()
                NSBezierPath(rect: NSRect(x: 0, y: 0, width: 544, height: 210)).fill()
            case "red":
                gradient([rgb(0.75, 0.08, 0.12), rgb(0.35, 0.03, 0.06)], -60)
            case "blue":
                gradient([rgb(0.10, 0.30, 0.85), rgb(0.04, 0.12, 0.45)], -60)
            case "amber":
                gradient([rgb(0.95, 0.62, 0.15), rgb(0.62, 0.30, 0.05)], -60)
            case "violet":
                gradient([rgb(0.62, 0.36, 0.85), rgb(0.30, 0.12, 0.48)], -60)
            case "sky":
                gradient([rgb(0.55, 0.78, 0.97), rgb(0.18, 0.45, 0.85)], -90)
                NSColor(white: 1, alpha: 0.9).setFill()
                for (x, y, w) in [(60.0, 330.0, 190.0), (300, 380, 170), (180, 150, 230), (400, 90, 130)] {
                    for k in 0..<4 {
                        let d = w * (0.42 + 0.12 * Double(k % 2))
                        NSBezierPath(ovalIn: NSRect(x: x + Double(k) * w * 0.2, y: y - Double(k % 2) * 14,
                                                    width: d, height: d * 0.62)).fill()
                    }
                }
            case "pinkblue":
                rgb(0.96, 0.55, 0.72).setFill(); rect.fill()
                rgb(0.10, 0.38, 0.80).setFill()
                NSBezierPath(rect: NSRect(x: 272, y: 0, width: 272, height: 544)).fill()
                rgb(0.98, 0.80, 0.30).setFill()
                NSBezierPath(ovalIn: NSRect(x: 200, y: 200, width: 150, height: 150)).fill()
            default:
                gradient([.systemTeal, .systemIndigo, .black], 45)
            }
            return true
        }
    }

    /// Gives the fake state the chosen cover, gives the queue fake covers,
    /// and prepares everything up front: projected snapshots render in a
    /// single pass, before any task could run.
    static func prepare(_ state: PlayerState) {
        let env = ProcessInfo.processInfo.environment
        if let name = env["VINYL33_SNAPSHOT_COVER"] { state.artwork = cover(named: name) }
        let palette = VinylPalette.shared
        if let artwork = state.artwork {
            let colors = palette.analyze(artwork)
            if let pressing = VinylPressing.make(colors: colors, title: state.title, forced: nil,
                                                 picture: artwork) {
                palette.prepareTextureNow(for: pressing)
            }
        }
        for index in state.queue.indices where state.queue[index].artwork.isEmpty {
            let name = coverNames[(index + 1) % coverNames.count]
            let key = "snapshot:cover/\(name)"
            state.queue[index].artwork = key
            let image = cover(named: name)
            palette.seed(artwork: key, image: image)
            if let colors = palette.colors(forArtwork: key),
               let pressing = VinylPressing.make(colors: colors, title: state.queue[index].title,
                                                 forced: nil, picture: image) {
                palette.prepareTextureNow(for: pressing)
            }
        }
    }

    /// VINYL33_SNAPSHOT_VIEW=vinyls: renders the sheet and quits.
    static func renderGalleryIfAsked(to path: String) -> Bool {
        guard ProcessInfo.processInfo.environment["VINYL33_SNAPSHOT_VIEW"] == "vinyls" else { return false }
        let cells = sheet.map { entry -> Gallery.Cell in
            let image = cover(named: entry.cover)
            let colors = VinylPalette.shared.analyze(image)
            let pressing = VinylPressing.make(colors: colors, title: entry.title, forced: entry.look,
                                              picture: image)
            if let pressing { VinylPalette.shared.prepareTextureNow(for: pressing) }
            return Gallery.Cell(name: entry.name, note: entry.cover, pressing: pressing)
        }
        let renderer = ImageRenderer(content: Gallery(cells: cells).environment(\.colorScheme, .dark))
        renderer.scale = 2
        if let cg = renderer.cgImage {
            try? NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: path))
        }
        NSApp.terminate(nil)
        return true
    }

    /// The sheet: every look on a cover that suits it. `title` seeds the
    /// variant (which base, which ink), as a song's title would.
    private static let sheet: [(name: String, look: VinylLook, cover: String, title: String)] = [
        ("Classic Black", .black, "grey", "a"),
        ("Clear", .clear, "grey", "a"),
        ("Translucent", .translucent, "red", "a"),
        ("Translucent", .translucent, "blue", "a"),
        ("Translucent", .translucent, "amber", "a"),
        ("Opaque Pastel", .opaque, "rose", "a"),
        ("Opaque Pastel", .opaque, "warm", "a"),
        ("Marble Swirl", .marble, "violet", "a"),
        ("Marble Mixed", .marbleMixed, "blue", "a"),
        ("Marble Swirl", .marble, "forest", "a"),
        ("Splatter", .splatter, "grey", "Golden Hour"),
        ("Multicolour Splatter", .multiSplatter, "pinkblue", "Kids"),
        ("Starburst", .starburst, "red", "a"),
        ("Half & Half", .halfHalf, "grey", "c"),
        ("Tri-Colour", .triColor, "pinkblue", "Kids"),
        ("Smoke", .smoke, "grey", "a"),
        ("Iridescent", .iridescent, "grey", "a"),
        ("Glitter", .glitter, "grey", "a"),
        ("Glow in the Dark", .glow, "teal", "a"),
        ("Picture Disc", .picture, "sky", "a"),
        ("Halo", .halo, "grey", "a"),
        ("Halo", .halo, "forest", "Nights"),
    ]

    private struct Gallery: View {
        struct Cell {
            let name: String
            let note: String
            let pressing: VinylPressing?
        }

        let cells: [Cell]

        var body: some View {
            let rows = stride(from: 0, to: cells.count, by: 6).map { Array(cells[$0..<min($0 + 6, cells.count)]) }
            VStack(alignment: .leading, spacing: 26) {
                Text("VINYL LOOKS")
                    .font(.system(size: 34, weight: .semibold, design: .serif))
                    .kerning(6)
                    .foregroundStyle(.white.opacity(0.85))
                ForEach(rows.indices, id: \.self) { r in
                    HStack(alignment: .top, spacing: 26) {
                        ForEach(rows[r].indices, id: \.self) { c in cell(rows[r][c]) }
                    }
                }
            }
            .padding(36)
            .background(Color(white: 0.07))
        }

        private func cell(_ cell: Cell) -> some View {
            VStack(spacing: 8) {
                RecordDiscFace(title: cell.name, artist: cell.note, diameter: 230, angle: 24,
                               pressing: cell.pressing)
                    .shadow(color: .black.opacity(0.5), radius: 10, x: 3, y: 6)
                Text(cell.name)
                    .font(.system(size: 14, weight: .medium, design: .serif))
                    .foregroundStyle(.white.opacity(0.85))
                // The mini player, pill and notch sizes.
                HStack(spacing: 10) {
                    ForEach([60.0, 38, 20], id: \.self) { size in
                        RecordDiscFace(title: "", artist: "", diameter: size, angle: 24,
                                       pressing: cell.pressing)
                    }
                }
            }
            .frame(width: 236)
        }
    }
}
