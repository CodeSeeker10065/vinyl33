import AppKit
import QuartzCore
import SwiftUI
import Testing
import WebKit
@testable import Vinyl33

/// Offscreen renders of the deck by itself in its usual states, the clock
/// taken out of them (ImageRenderer only), to compare the look before and
/// after a change pixel for pixel:
///   VINYL33_DECK_LOOK=build/deck-look swift test --filter DeckLook
@MainActor @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["VINYL33_DECK_LOOK"] != nil))
struct DeckLookRenders {
    let out = ProcessInfo.processInfo.environment["VINYL33_DECK_LOOK"] ?? ""

    @Test func states() async throws {
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let sizes = [CGSize(width: 1280, height: 720), CGSize(width: 900, height: 580), CGSize(width: 1920, height: 1080)]
        for size in sizes {
            let name = "\(Int(size.width))x\(Int(size.height))"
            try await render("\(name)-playing", size)
            try await render("\(name)-liked", size) { $0.likeStatus = .like }
            try await render("\(name)-signed-out", size) { $0.likeStatus = .unavailable }
            try await render("\(name)-paused", size) { $0.isPlaying = false }
            try await render("\(name)-no-song", size) { $0.title = ""; $0.artist = ""; $0.artwork = nil; $0.duration = 0; $0.isPlaying = false }
        }
        LikeHeartDebug.shared.hover = .sleeveFirst
        try await render("1280x720-pointer-on-sleeve", sizes[0])
        LikeHeartDebug.shared.hover = .heart
        try await render("1280x720-pointer-on-heart", sizes[0])
        LikeHeartDebug.shared.hover = nil
    }

    /// What one draw of the whole deck takes, from nothing.
    @Test func cost() async throws {
        let state = PlayerState()
        (state.title, state.artist, state.isPlaying, state.likeStatus) = ("Slow Rotation", "Nova Lane", true, .indifferent)
        (state.position, state.duration, state.fetchedAt) = (332, 332, .distantPast)
        state.artwork = WhatsNewRenderTests.cover
        let controller = PlayerController(state: state, bridge: WebBridge(webView: WKWebView(frame: .zero)),
                                          history: HistoryStore())
        var times: [Double] = []
        for pass in 0..<65 {
            let began = CACurrentMediaTime()
            let renderer = ImageRenderer(content: VinylView(state: state, history: HistoryStore(), commands: controller,
                                                            onBrowse: {}, onChangeMode: { _ in })
                .frame(width: 1280, height: 720).environment(\.colorScheme, .dark))
            renderer.scale = 2
            #expect(renderer.cgImage != nil)
            if pass >= 5 { times.append((CACurrentMediaTime() - began) * 1000) }
            try await Task.sleep(for: .milliseconds(10))
        }
        times.sort()
        print(String(format: "COST deck draw 1280x720 @2x: median %.2f ms, fastest %.2f ms", times[30], times[0]))
    }

    private func render(_ name: String, _ size: CGSize, _ setUp: (PlayerState) -> Void = { _ in }) async throws {
        let state = PlayerState()
        (state.title, state.artist, state.isPlaying, state.likeStatus) = ("Slow Rotation", "Nova Lane", true, .indifferent)
        // Run out: the needle stays where it is whatever the time.
        (state.position, state.duration, state.fetchedAt) = (332, 332, .distantPast)
        state.artwork = WhatsNewRenderTests.cover
        setUp(state)
        let controller = PlayerController(state: state, bridge: WebBridge(webView: WKWebView(frame: .zero)),
                                          history: HistoryStore())
        let view = VinylView(state: state, history: HistoryStore(), commands: controller, onBrowse: {}, onChangeMode: { _ in })
            .frame(width: size.width, height: size.height)
            .environment(\.colorScheme, .dark)
        // A first pass lets the pressing's texture settle.
        _ = ImageRenderer(content: view).cgImage
        try await Task.sleep(for: .milliseconds(700))
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let cg = try #require(renderer.cgImage)
        try #require(NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]))
            .write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
    }
}
