import AppKit
import SwiftUI

// Debug hooks for the headless snapshot renderer (VINYL33_SNAPSHOT):
//   VINYL33_SNAPSHOT_VINYL = solid | marble | splatter | black  (force a style)
//   VINYL33_SNAPSHOT_COVER = teal | warm | grey | rose | forest  (the deck's fake cover)
//   VINYL33_SNAPSHOT_VIEW  = vinyls  (every fake cover in every style, plus small sizes)

@MainActor
enum ColoredVinylDebug {
    enum Forced: String {
        case solid, marble, splatter, black

        var style: VinylPressing.Style? {
            switch self {
            case .solid: .solid
            case .marble: .marble
            case .splatter: .splatter
            case .black: nil
            }
        }
    }

    /// Only ever set in a debug snapshot run.
    nonisolated static let forcedStyle: Forced? = {
        let env = ProcessInfo.processInfo.environment
        guard env["VINYL33_SNAPSHOT"] != nil else { return nil }
        return env["VINYL33_SNAPSHOT_VINYL"].flatMap(Forced.init(rawValue:))
    }()

    static let coverNames = ["teal", "warm", "grey", "rose", "forest"]

    /// Fake covers: the default teal/indigo gradient, a warm sunset, a
    /// greyscale photo-ish one (should press black), a pink/violet one and
    /// a green-and-gold two-tone (a real second colour for marble).
    static func cover(named name: String) -> NSImage {
        NSImage(size: NSSize(width: 544, height: 544), flipped: false) { rect in
            switch name {
            case "warm":
                NSGradient(colors: [NSColor(red: 0.98, green: 0.78, blue: 0.35, alpha: 1),
                                    NSColor(red: 0.93, green: 0.42, blue: 0.20, alpha: 1),
                                    NSColor(red: 0.45, green: 0.10, blue: 0.12, alpha: 1)])?
                    .draw(in: rect, angle: -90)
                NSColor(white: 0.05, alpha: 1).setFill()
                NSBezierPath(ovalIn: NSRect(x: 170, y: -120, width: 420, height: 300)).fill()
            case "grey":
                NSGradient(colors: [NSColor(white: 0.85, alpha: 1), NSColor(white: 0.12, alpha: 1)])?
                    .draw(in: rect, angle: 60)
                NSColor(white: 0.3, alpha: 1).setFill()
                NSBezierPath(ovalIn: NSRect(x: 140, y: 160, width: 260, height: 260)).fill()
                NSColor(red: 0.8, green: 0.1, blue: 0.1, alpha: 1).setFill() // a small red logo
                NSBezierPath(rect: NSRect(x: 30, y: 490, width: 60, height: 24)).fill()
            case "rose":
                NSGradient(colors: [NSColor(red: 0.98, green: 0.62, blue: 0.75, alpha: 1),
                                    NSColor(red: 0.62, green: 0.32, blue: 0.82, alpha: 1)])?
                    .draw(in: rect, angle: 30)
            case "forest":
                NSColor(red: 0.12, green: 0.42, blue: 0.30, alpha: 1).setFill()
                rect.fill()
                NSColor(red: 0.93, green: 0.72, blue: 0.22, alpha: 1).setFill()
                NSBezierPath(rect: NSRect(x: 0, y: 0, width: 544, height: 210)).fill()
            default:
                NSGradient(colors: [.systemTeal, .systemIndigo, .black])?.draw(in: rect, angle: 45)
            }
            return true
        }
    }

    /// Gives the fake state the chosen cover, gives the queue fake covers,
    /// and analyses them all up front: projected snapshots render in a single
    /// pass, before any task could run.
    static func prepare(_ state: PlayerState) {
        let env = ProcessInfo.processInfo.environment
        if let name = env["VINYL33_SNAPSHOT_COVER"] { state.artwork = cover(named: name) }
        let palette = VinylPalette.shared
        if let artwork = state.artwork { palette.analyze(artwork) }
        for index in state.queue.indices where state.queue[index].artwork.isEmpty {
            let name = coverNames[(index + 1) % coverNames.count]
            let key = "snapshot:cover/\(name)"
            state.queue[index].artwork = key
            palette.seed(artwork: key, image: cover(named: name))
        }
        palette.prepareAllMarblesNow()
    }

    /// VINYL33_SNAPSHOT_VIEW=vinyls: renders the gallery and quits.
    static func renderGalleryIfAsked(to path: String) -> Bool {
        guard ProcessInfo.processInfo.environment["VINYL33_SNAPSHOT_VIEW"] == "vinyls" else { return false }
        VinylPalette.shared.prepareAllMarblesNow()
        let covers = coverNames.map { ($0, cover(named: $0)) }
        for (_, image) in covers { VinylPalette.shared.analyze(image) }
        let content = Gallery(covers: covers)
            .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        if let cg = renderer.cgImage {
            try? NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: path))
        }
        NSApp.terminate(nil)
        return true
    }

    private struct Gallery: View {
        let covers: [(String, NSImage)]

        var body: some View {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(covers, id: \.0) { name, image in
                    let colors = VinylPalette.shared.colors(for: image) ?? .greyscale
                    HStack(spacing: 18) {
                        Image(nsImage: image).resizable().frame(width: 120, height: 120)
                        ForEach(["black", "solid", "marble", "splatter"], id: \.self) { style in
                            RecordDiscFace(title: name.capitalized, artist: style,
                                           diameter: 240, angle: 24,
                                           pressing: pressing(colors, style: style, name: name))
                        }
                        VStack(spacing: 10) {
                            SleeveWithRecord(artwork: image, angle: 24, size: 84, title: name)
                            HStack(spacing: 10) {
                                MiniRecord(artwork: image, angle: 0, diameter: 38, title: name)
                                MiniRecord(artwork: image, angle: 0, diameter: 20, title: name)
                            }
                        }
                    }
                }
            }
            .padding(24)
            .background(LinearGradient(colors: [Color(red: 0.12, green: 0.12, blue: 0.22), .black],
                                       startPoint: .top, endPoint: .bottom))
        }

        private func pressing(_ colors: CoverColors, style: String, name: String) -> VinylPressing? {
            guard let base = colors.base, let style = VinylPressing.Style(rawValue: style) else { return nil }
            return VinylPressing(debugStyle: style, base: base, colors: colors, name: name)
        }
    }
}

extension VinylPressing {
    /// The gallery shows every style whatever the title's own pick.
    init(debugStyle: Style, base: VinylTone, colors: CoverColors, name: String) {
        style = debugStyle
        self.base = base
        accent = Self.accent(base: base, second: colors.second)
        seed = Self.seed(for: name)
    }
}
