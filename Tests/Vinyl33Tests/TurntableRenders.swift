import AppKit
import SwiftUI
import Testing
import WebKit
@testable import Vinyl33

/// Offscreen renders of the turntables, in a window that's never ordered
/// front (the real deck view, Core Animation drawing it into a texture):
/// every deck playing at three window sizes, the turntable button close
/// up, the dust cover half down and shut, a deck in a light window, and the
/// welcome tour's stops on a turntable. Runs only when
/// VINYL33_TURNTABLE_RENDER names an output folder:
///   VINYL33_TURNTABLE_RENDER=<folder> swift test --filter TurntableRender
@MainActor @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["VINYL33_TURNTABLE_RENDER"] != nil))
struct TurntableRenders {
    let out = ProcessInfo.processInfo.environment["VINYL33_TURNTABLE_RENDER"] ?? ""

    static let sizes = [CGSize(width: 1280, height: 720), CGSize(width: 900, height: 580),
                        CGSize(width: 1920, height: 1080)]
    static let names: [Turntable: String] = [
        .original: "01-todays-deck", .silverDJ: "02-silver-dj", .whiteSixties: "03-white-sixties",
        .walnutSeventies: "04-walnut-seventies", .suitcase: "05-suitcase",
    ]

    @Test func everyDeck() async throws {
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        for size in Self.sizes {
            for table in Turntable.allCases {
                let png = try await shoot(table: table, size: size)
                try png.write(to: file("B-\(Self.names[table]!)-\(Int(size.width))x\(Int(size.height))"))
            }
        }
        try sheet()
    }

    /// The new button beside the vinyl looks record, close up.
    @Test func button() async throws {
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        for table in [Turntable.original, .silverDJ, .suitcase] {
            for size in [Self.sizes[0], Self.sizes[1]] {
                let png = try await shoot(table: table, size: size)
                let image = try #require(NSBitmapImageRep(data: png)?.cgImage)
                // Round the two buttons: the pivot's corner of the window.
                let scale = CGFloat(image.width) / size.width
                let pivot = layout(size).pivot(table)
                let rect = CGRect(x: pivot.x - 170, y: max(pivot.y - 60, 0), width: 250, height: 130)
                let crop = try #require(image.cropping(to: CGRect(x: rect.minX * scale, y: rect.minY * scale,
                                                                   width: rect.width * scale, height: rect.height * scale)))
                try #require(NSBitmapImageRep(cgImage: crop).representation(using: .png, properties: [:]))
                    .write(to: file("B-button-\(Self.names[table]!.dropFirst(3))-\(Int(size.width))"))
            }
        }
    }

    @Test func dustCover() async throws {
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        for size in [Self.sizes[0], Self.sizes[1]] {
            let tag = "\(Int(size.width))x\(Int(size.height))"
            try await shoot(table: .original, size: size, playing: false, cover: 0.5)
                .write(to: file("B-lid-half-down-todays-deck-\(tag)"))
            try await shoot(table: .original, size: size, playing: false, cover: 1)
                .write(to: file("B-lid-shut-todays-deck-\(tag)"))
        }
        try await shoot(table: .whiteSixties, size: Self.sizes[0], playing: false, cover: 1)
            .write(to: file("B-lid-shut-white-sixties-1280x720"))
        try await shoot(table: .walnutSeventies, size: Self.sizes[0], playing: false, cover: 0.5)
            .write(to: file("B-lid-half-down-walnut-seventies-1280x720"))
    }

    /// The deck keeps its own dark look in a light window.
    @Test func light() async throws {
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try await shoot(table: .silverDJ, size: Self.sizes[0], appearance: .aqua)
            .write(to: file("B-light-window-silver-dj-1280x720"))
    }

    /// The welcome tour on a turntable: every stop still lit where its control is.
    @Test func tourOnATurntable() async throws {
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let defaults = UserDefaults.standard
        let before = defaults.string(forKey: Settings.turntableKey)
        defaults.set(Turntable.walnutSeventies.rawValue, forKey: Settings.turntableKey)
        defer { defaults.set(before, forKey: Settings.turntableKey) }
        for size in [Self.sizes[0], Self.sizes[1]] {
            let rig = TourRig(size: size, still: true)
            try await rig.play()
            rig.tour.begin()
            #expect(try await rig.wait { rig.tour.stop != nil })
            while rig.tour.isOn {
                let stop = try #require(rig.tour.stop)
                try await rig.settle(stop == .wall ? 2.6 : 1.2)
                if [.cover, .looks, .sizes, .wall].contains(stop) {
                    try #require(await rig.camera()?.png())
                        .write(to: file("B-tour-walnut-\(Int(size.width))-\(rig.tour.count.index)-\(stop)"))
                }
                rig.tour.next()
            }
        }
    }

    // MARK: -

    private func file(_ name: String) -> URL { URL(fileURLWithPath: out).appendingPathComponent(name + ".png") }

    private func layout(_ size: CGSize) -> TurntableLayout {
        // As the deck works it out (the bottom bar is 88 pt).
        let stage = CGSize(width: size.width, height: size.height - 88)
        let sleeveSize = min(stage.height * 0.80, stage.width * 0.44)
        let sleeveCenter = CGPoint(x: stage.width * 0.29, y: stage.height * 0.54)
        let disc = sleeveSize * 1.02
        let center = CGPoint(x: sleeveCenter.x + sleeveSize / 2 + disc * 0.34, y: sleeveCenter.y)
        let pivot = CGPoint(x: min(center.x + disc * 0.60, stage.width - 40), y: max(sleeveCenter.y - disc * 0.66, 40))
        return TurntableLayout(stage: stage, discCenter: center, discDiameter: disc, originalPivot: pivot)
    }

    private func shoot(table: Turntable, size: CGSize, playing: Bool = true, cover: Double? = nil,
                       appearance: NSAppearance.Name = .darkAqua) async throws -> Data {
        let state = PlayerState()
        state.isReady = true
        (state.title, state.artist, state.isPlaying, state.likeStatus) = ("Slow Rotation", "Nova Lane", playing, .indifferent)
        // A third of the way in, the needle well onto the record.
        (state.position, state.duration, state.fetchedAt) = (118, 332, .now)
        state.artwork = WhatsNewRenderTests.cover // made up, no real album art
        let controller = PlayerController(state: state, bridge: WebBridge(webView: WKWebView(frame: .zero)),
                                          history: HistoryStore())
        let view = VinylView(state: state, history: HistoryStore(), commands: controller, onBrowse: {},
                             onChangeMode: { _ in }, turntable: table, dustCover: cover)
        let hosting = NSHostingView(rootView: AnyView(view))
        hosting.sizingOptions = []
        hosting.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: hosting.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .seconds(1.6))
        let layer = try #require(hosting.layer)
        let camera = try #require(TourRig.Camera(layer, size: size))
        return try #require(await camera.png())
    }

    /// The five side by side at the usual size, named, on one dark sheet.
    private func sheet() throws {
        let images = try Turntable.allCases.map { table -> (Turntable, NSImage) in
            (table, try #require(NSImage(contentsOf: file("B-\(Self.names[table]!)-1280x720"))))
        }
        let w: CGFloat = 640, h: CGFloat = 360
        let sheet = VStack(alignment: .leading, spacing: 26) {
            Text("Pick your turntable").font(.system(size: 34, weight: .bold, design: .serif))
            HStack(alignment: .top, spacing: 22) {
                ForEach(images, id: \.0) { table, image in
                    VStack(alignment: .leading, spacing: 10) {
                        Image(nsImage: image).resizable().interpolation(.high)
                            .frame(width: w, height: h)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.12)))
                        Text(table.name).font(.system(size: 20, weight: .semibold, design: .serif))
                        Text(table.blurb).font(.system(size: 13)).opacity(0.55)
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .padding(44)
        .background(Color(0.07, 0.06, 0.06))
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        let cg = try #require(renderer.cgImage)
        try #require(NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]))
            .write(to: file("B-00-contact-sheet"))
    }
}
