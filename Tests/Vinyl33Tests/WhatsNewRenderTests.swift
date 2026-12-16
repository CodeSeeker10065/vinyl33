import AppKit
import SwiftUI
import Testing
import WebKit
@testable import Vinyl33

/// Offscreen renders of the What's New crate over the deck (ImageRenderer
/// only: nothing on screen, no web page, no network). Runs only when
/// VINYL33_WHATSNEW_RENDER names an output folder:
///   VINYL33_WHATSNEW_RENDER=build/whats-new swift test --filter WhatsNewRender
@MainActor @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["VINYL33_WHATSNEW_RENDER"] != nil))
struct WhatsNewRenderTests {
    let out = ProcessInfo.processInfo.environment["VINYL33_WHATSNEW_RENDER"] ?? ""
    static let hd = CGSize(width: 1280, height: 720)

    @Test func stills() throws {
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let notes = WhatsNewNotes.bundled(in: WhatsNewFiles.folder)
        let first = notes.release("1.1.6")?.features ?? []
        let everything = notes.features(after: "1.1.5", upTo: "1.1.11")
        let one = Array((notes.release("1.1.11")?.features ?? []).prefix(1))

        try render("1-picture-1280x720", first)
        try render("2-minimum-900x580", first, size: CGSize(width: 900, height: 580))
        try render("3-large-2560x1440", first, size: CGSize(width: 2560, height: 1440))
        try render("3b-wide-1920x800", first, size: CGSize(width: 1920, height: 800))
        try render("4-second-record", first, index: 1)
        try render("5-printed-cover", first, index: 2)
        try render("6-mid-slide", first, still: .init(arrive: 0.36, text: 0, ring: -1))
        try render("7-mid-ring", first, still: .init(ring: 0.5))
        for (index, t) in [0.3, 0.6, 0.85].enumerated() {
            try render("8-mid-flip-\(index + 1)", first, index: 1, still: .init(flip: (0, 1, t)))
        }
        try render("9-no-song", first, song: false)
        try render("10-one-feature", one)
        try render("11-every-version", everything, index: 6)
        for index in everything.indices { try render("all/\(index)", everything, index: index) }

        let latest = notes.releases.first?.features ?? []
        for index in latest.indices { try render("latest/\(index + 1)-1280x720", latest, index: index) }
        try render("latest-minimum-900x580", latest, index: max(latest.count - 1, 0), size: CGSize(width: 900, height: 580))
    }

    private func render(_ name: String, _ features: [WhatsNewFeature], index: Int = 0,
                        still: WhatsNewModel.Still = .init(), size: CGSize = Self.hd, song: Bool = true) throws {
        let model = WhatsNewModel(version: "1.1.6", notes: .empty,
                                  memory: WhatsNewMemory(defaults: WhatsNewFiles.scratchDefaults()),
                                  folder: WhatsNewFiles.folder)
        model.stage(features, index: index, still: still)
        let state = PlayerState()
        if song {
            (state.title, state.artist, state.isPlaying) = ("Slow Rotation", "Nova Lane", true)
            (state.position, state.duration, state.fetchedAt) = (292, 332, .now)
            state.artwork = Self.cover
        }
        let controller = PlayerController(state: state, bridge: WebBridge(webView: WKWebView(frame: .zero)),
                                          history: HistoryStore())
        let renderer = ImageRenderer(content: ZStack {
            VinylView(state: state, history: HistoryStore(), commands: controller, onBrowse: {}, onChangeMode: { _ in })
            WhatsNewView(model: model)
        }
        .frame(width: size.width, height: size.height)
        .environment(\.colorScheme, .dark))
        renderer.scale = size.width > 2000 ? 1 : 2
        let cg = try #require(renderer.cgImage)
        let png = try #require(NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]))
        let url = URL(fileURLWithPath: out).appendingPathComponent(name + ".png")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try png.write(to: url)
    }

    /// A made-up record's cover.
    static let cover = NSImage(size: NSSize(width: 544, height: 544), flipped: false) { rect in
        NSGradient(colors: [NSColor(red: 0.30, green: 0.05, blue: 0.08, alpha: 1),
                            NSColor(red: 0.88, green: 0.28, blue: 0.14, alpha: 1)])?.draw(in: rect, angle: 90)
        NSColor(red: 0.93, green: 0.87, blue: 0.74, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: -60, y: 180, width: 420, height: 420)).fill()
        return true
    }
}

/// Where the notes and pictures are in the repository.
enum WhatsNewFiles {
    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let folder = root.appendingPathComponent("Resources/WhatsNew")

    /// Defaults of a test's own, empty.
    static func scratchDefaults() -> UserDefaults {
        let name = "vinyl33-whats-new-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }
}
