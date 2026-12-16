import AppKit
import SwiftUI
import Testing
import WebKit
@testable import Vinyl33

/// Offscreen renders of everything that shows lyrics, with timed and with
/// plain ones (made up), in windows that are never ordered front:
///   VINYL33_LYRICS_RENDER=<folder> swift test --filter LyricsRender
@MainActor @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["VINYL33_LYRICS_RENDER"] != nil))
struct LyricsRenderTests {
    let out = ProcessInfo.processInfo.environment["VINYL33_LYRICS_RENDER"] ?? ""
    static let lines: [(Double, String)] = [
        (12, "Streetlights hum a slower tune"), (18, "Paper cups and half a moon"),
        (24, "You kept the window open wide"), (30, "I kept the rain from coming inside"), (37, ""),
        (41, "Turn it over, turn it slow"), (47, "There's a side we don't yet know"),
        (53, "Let the needle find its way"), (59, "Round and round to yesterday"), (66, ""),
        (70, "Coffee rings on borrowed books"), (76, "All the long way home it took"),
        (82, "Say the part you always skip"), (88, "Hold the note and let it slip"),
    ]

    @Test func all() async throws {
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        for timed in [true, false] {
            let name = timed ? "timed" : "plain"
            let (state, controller) = make(timed: timed)
            let modes = DisplayModeController(state: state, commands: controller, mainWindow: nil, miniShowsLyrics: true)
            try await shoot("panel-\(name)-1280x720", AnyView(VinylView(
                state: state, history: HistoryStore(), commands: controller, onBrowse: {}, onChangeMode: { _ in },
                initialShowLyrics: true)), CGSize(width: 1280, height: 720))
            try await shoot("mini-\(name)", modes.makePanelRoot(for: .mini), CGSize(width: 340, height: 464))
            try await shoot("pill-\(name)", modes.makePanelRoot(for: .pill), DisplayModeController.pillSize)
            let metrics = NotchMetrics(hasNotch: true, notchWidth: 185, notchHeight: 32)
            for open in [false, true] {
                let model = NotchIslandModel()
                model.isExpanded = open
                try await shoot("notch-\(open ? "open-" : "")\(name)", AnyView(NotchView(
                    state: state, model: model, metrics: metrics, commands: controller, onSwitch: { _ in })
                    .background(Color(white: 0.85))), metrics.panelSize)
            }
        }
    }

    func make(timed: Bool, late: LyricsFinderTests.Gate<LyricsProvider.Answer>? = nil) -> (PlayerState, PlayerController) {
        let state = PlayerState()
        state.isReady = true
        (state.title, state.artist, state.isPlaying) = ("Slow Rotation", "Nova Lane", false)
        (state.position, state.duration, state.fetchedAt) = (49, 214, .distantPast)
        state.artwork = WhatsNewRenderTests.cover
        let lines = Self.timedLines
        let words = lines.map(\.text).joined(separator: "\n")
        let controller = PlayerController(
            state: state, bridge: WebBridge(webView: WKWebView(frame: .zero)), history: HistoryStore(),
            lyrics: LyricsFinder.Sources(
                page: { .init(status: "ok", lyrics: words, source: "Source: Example Lyrics") },
                timed: { _ in
                    if let late { return await late.ask() }
                    return timed ? .found(.init(lines: lines, plain: words)) : .nothing
                },
                grace: {}))
        state.syncedLyricsPreferred = true
        controller.lyrics.polled()
        controller.setLyricsEnabled(true, by: .mini)
        return (state, controller)
    }

    /// Timed lines turning up after the plain words: halfway through the
    /// fade, and after it.
    @Test func swap() async throws {
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        for (name, size) in [("panel-swap", CGSize(width: 1280, height: 720)), ("mini-swap", CGSize(width: 340, height: 464))] {
            let late = LyricsFinderTests.Gate<LyricsProvider.Answer>()
            let (state, controller) = make(timed: true, late: late)
            let modes = DisplayModeController(state: state, commands: controller, mainWindow: nil, miniShowsLyrics: true)
            let stage = Stage(size.width < 1000 ? modes.makePanelRoot(for: .mini) : AnyView(VinylView(
                state: state, history: HistoryStore(), commands: controller, onBrowse: {}, onChangeMode: { _ in },
                initialShowLyrics: true)), size)
            try await Task.sleep(for: .seconds(1))
            #expect(state.lyricsStatus == .loaded && state.lyricsLines.isEmpty)
            await late.answer(.found(.init(lines: Self.timedLines, plain: nil)))
            #expect(!state.currentSyncedLines.isEmpty)
            for frame in 1...4 {
                try await Task.sleep(for: .milliseconds(50))
                try await stage.shoot(to: out, name + "-1-during-\(frame)")
            }
            try await Task.sleep(for: .seconds(1.5))
            try await stage.shoot(to: out, name + "-2-after")
        }
    }

    static var timedLines: [LyricLine] { lines.map { LyricLine(time: $0.0, text: $0.1) } }

    private func shoot(_ name: String, _ view: AnyView, _ size: CGSize) async throws {
        let stage = Stage(view, size)
        try await Task.sleep(for: .seconds(1.5))
        try await stage.shoot(to: out, name)
    }

    /// A window that's never ordered front, as Core Animation draws it.
    @MainActor struct Stage {
        let window: NSWindow
        let hosting: NSHostingView<AnyView>

        init(_ view: AnyView, _ size: CGSize) {
            hosting = NSHostingView(rootView: view)
            hosting.sizingOptions = []
            hosting.frame = CGRect(origin: .zero, size: size)
            window = NSWindow(contentRect: hosting.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = hosting
            hosting.layoutSubtreeIfNeeded()
        }

        func shoot(to folder: String, _ name: String) async throws {
            let layer = try #require(hosting.layer)
            let camera = try #require(TourRig.Camera(layer, size: hosting.bounds.size))
            try #require(await camera.png()).write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
        }
    }
}
