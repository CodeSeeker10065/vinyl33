import AppKit
import SwiftUI
import Testing
import WebKit
@testable import Vinyl33

/// Offscreen renders of the turntables, in a window that's never ordered
/// front (the real deck view, Core Animation drawing it into a texture):
/// every deck playing at three window sizes, the two buttons (turntable,
/// vinyl looks) close up on every deck, all in one spot, a deck in a light
/// window, and the welcome tour on every deck. Runs only when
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
                try png.write(to: file("C-\(Self.names[table]!)-\(Int(size.width))x\(Int(size.height))"))
            }
        }
        try buttons()
        try sheet()
    }

    /// The two buttons close up on every deck, cut from the same spot of
    /// each picture: they stay put whatever the deck.
    private func buttons() throws {
        for size in [Self.sizes[0], Self.sizes[1]] {
            for table in Turntable.allCases {
                let image = try #require(NSBitmapImageRep(
                    data: Data(contentsOf: file("C-\(Self.names[table]!)-\(Int(size.width))x\(Int(size.height))")))?.cgImage)
                let scale = CGFloat(image.width) / size.width
                let crop = try #require(image.cropping(to: Self.buttonRect(size).applying(.init(scaleX: scale, y: scale))))
                try #require(NSBitmapImageRep(cgImage: crop).representation(using: .png, properties: [:]))
                    .write(to: file("C-buttons-\(Self.names[table]!)-\(Int(size.width))"))
            }
        }
    }

    /// Round the two buttons: beside today's tonearm pivot.
    static func buttonRect(_ size: CGSize) -> CGRect {
        let pivot = layout(size).originalPivot
        return CGRect(x: pivot.x - 150, y: 0, width: 210, height: 110)
    }

    /// The deck keeps its own dark look in a light window.
    @Test func light() async throws {
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try await shoot(table: .silverDJ, size: Self.sizes[0], appearance: .aqua)
            .write(to: file("C-light-window-silver-dj-1280x720"))
    }

    /// The welcome tour on every turntable, at the usual size and 900 wide:
    /// every stop lit inside the window, its note beside it (not over it,
    /// not off the window). The stop that lights the turntable and vinyl
    /// looks buttons is kept as a picture for each.
    @Test func tourOnEveryDeck() async throws {
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let defaults = UserDefaults.standard
        let before = defaults.string(forKey: Settings.turntableKey)
        defer { defaults.set(before, forKey: Settings.turntableKey) }
        for table in Turntable.allCases {
            defaults.set(table.rawValue, forKey: Settings.turntableKey)
            for size in [Self.sizes[0], Self.sizes[1]] {
                let rig = TourRig(size: size, still: true)
                try await rig.play()
                rig.tour.begin()
                #expect(try await rig.wait { rig.tour.stop != nil })
                var seen: [TourStop] = []
                while rig.tour.isOn {
                    let stop = try #require(rig.tour.stop)
                    seen.append(stop)
                    try await rig.settle(stop == .wall ? 2.6 : 1.2)
                    let window = CGRect(origin: .zero, size: size)
                    let paper = try #require(rig.view?.paper)
                    #expect(window.insetBy(dx: 4, dy: 4).contains(paper), "\(table) \(Int(size.width)) \(stop): note \(paper)")
                    if stop != .wall {
                        let spot = try #require(rig.tour.spot)
                        #expect(window.contains(spot.box), "\(table) \(Int(size.width)) \(stop): spot \(spot.box)")
                        #expect(!paper.intersects(spot.box), "\(table) \(Int(size.width)) \(stop): note \(paper) over \(spot.box)")
                    }
                    if stop == .looks {
                        try #require(await rig.camera()?.png())
                            .write(to: file("C-tour-\(Self.names[table]!)-\(Int(size.width))-\(rig.tour.count.index)-looks"))
                    }
                    rig.tour.next()
                }
                #expect(seen.contains(.looks), "\(table) \(Int(size.width)): \(seen)")
            }
        }
    }

    // MARK: -

    private func file(_ name: String) -> URL { URL(fileURLWithPath: out).appendingPathComponent(name + ".png") }

    private static func layout(_ size: CGSize) -> TurntableLayout {
        // As the deck works it out (the bottom bar is 88 pt).
        let stage = CGSize(width: size.width, height: size.height - 88)
        let sleeveSize = min(stage.height * 0.80, stage.width * 0.44)
        let sleeveCenter = CGPoint(x: stage.width * 0.29, y: stage.height * 0.54)
        let disc = sleeveSize * 1.02
        let center = CGPoint(x: sleeveCenter.x + sleeveSize / 2 + disc * 0.34, y: sleeveCenter.y)
        let pivot = CGPoint(x: min(center.x + disc * 0.60, stage.width - 40), y: max(sleeveCenter.y - disc * 0.66, 40))
        return TurntableLayout(stage: stage, discCenter: center, discDiameter: disc, originalPivot: pivot)
    }

    private func shoot(table: Turntable, size: CGSize, playing: Bool = true,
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
                             onChangeMode: { _ in }, turntable: table)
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

    /// The five side by side at the usual size and at 900 wide, named, with
    /// the two buttons close up under each: one dark sheet.
    private func sheet() throws {
        func image(_ name: String) throws -> NSImage {
            try #require(NSImage(contentsOf: file(name)))
        }
        let rows = try Turntable.allCases.map { table in
            (table: table,
             wide: try image("C-\(Self.names[table]!)-1280x720"),
             small: try image("C-\(Self.names[table]!)-900x580"),
             wideButtons: try image("C-buttons-\(Self.names[table]!)-1280"),
             smallButtons: try image("C-buttons-\(Self.names[table]!)-900"))
        }
        let w: CGFloat = 640
        let sheet = VStack(alignment: .leading, spacing: 26) {
            Text("Pick your turntable: the two buttons stay put").font(.system(size: 34, weight: .bold, design: .serif))
            HStack(alignment: .top, spacing: 22) {
                ForEach(rows, id: \.table) { row in
                    VStack(alignment: .leading, spacing: 10) {
                        shot(row.wide, width: w, height: w * 720 / 1280)
                        Text(row.table.name).font(.system(size: 20, weight: .semibold, design: .serif))
                        Text("1280 wide, then 900 wide").font(.system(size: 13)).opacity(0.55)
                        shot(row.small, width: w, height: w * 580 / 900)
                        HStack(spacing: 10) {
                            shot(row.wideButtons, width: (w - 10) / 2, height: (w - 10) / 2 * 110 / 210)
                            shot(row.smallButtons, width: (w - 10) / 2, height: (w - 10) / 2 * 110 / 210)
                        }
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
            .write(to: file("C-00-contact-sheet"))
    }

    private func shot(_ image: NSImage, width: CGFloat, height: CGFloat) -> some View {
        Image(nsImage: image).resizable().interpolation(.high)
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.12)))
    }
}
