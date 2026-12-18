import AppKit
import SwiftUI
import Testing
import WebKit
@testable import Vinyl33

/// Offscreen renders of the Vinyl Looks dialog (Mix, One look, a turn of
/// the wheel) and the deck with a record in the one look, in a window that
/// is never shown:
///   VINYL33_LOOKS_RENDER=build/looks swift test --filter VinylLooksRenders
@MainActor @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["VINYL33_LOOKS_RENDER"] != nil))
struct VinylLooksRenders {
    let out = ProcessInfo.processInfo.environment["VINYL33_LOOKS_RENDER"] ?? ""
    private let typical: Set<VinylLook> = [.translucent, .opaque, .marble, .marbleMixed, .splatter,
                                           .starburst, .smoke, .halfHalf, .glitter, .picture, .halo]

    private func store(_ setUp: (inout VinylLookChoice) -> Void) -> UserDefaults {
        let name = "vinyl33-looks-render"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let settings = Settings(defaults: defaults)
        var choice = settings.vinylLookChoice
        choice.setMix(typical)
        setUp(&choice)
        settings.vinylLookChoice = choice
        return defaults
    }

    private func preparePatterns() {
        for pressing in LookSamples.pressings.values { VinylPalette.shared.prepareTextureNow(for: pressing) }
        for look in VinylLook.allCases {
            if let pressing = LookSamples.bigPressing(look) { VinylPalette.shared.prepareTextureNow(for: pressing) }
        }
    }

    @Test func dialog() async throws {
        _ = NSApplication.shared
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        preparePatterns()
        let mix = store { _ in }
        try await snap("E1-dialog-mix", VinylLooksPicker().defaultAppStorage(mix))
        let one = store { $0.pick(.marble) }
        try await snap("E2-dialog-one-look", VinylLooksPicker().defaultAppStorage(one))
        let width = VinylLooksPicker.width
        let start = Double(OneLookWheelFace.index(of: .marble))
        let frames = [0, 0.5, 1].map { p in p * p * (3 - 2 * p) }.map { eased in
            OneLookWheelFace(focus: start + eased).frame(width: width, height: 315)
        }
        try await snap("E3-turn-one-step", HStack(spacing: 0) {
            ForEach(frames.indices, id: \.self) { i in
                VStack(spacing: 4) {
                    frames[i].padding(.horizontal, 14).padding(.top, 14)
                    Text(["click Marble Mixed", "0.25 s", "0.5 s: in the middle, every record re-pressed"][i])
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                        .padding(.bottom, 12)
                }
                if i < 2 { Rectangle().fill(.black.opacity(0.6)).frame(width: 2) }
            }
        })
    }

    /// The deck, its record pressed in the one look (Marble Swirl).
    @Test func deck() async throws {
        _ = NSApplication.shared
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let defaults = store { $0.pick(.marble) }
        let state = PlayerState()
        (state.title, state.artist, state.isPlaying, state.likeStatus) = ("Slow Rotation", "Nova Lane", true, .indifferent)
        (state.position, state.duration, state.fetchedAt) = (332, 332, .distantPast)
        state.artwork = WhatsNewRenderTests.cover
        let controller = PlayerController(state: state, bridge: WebBridge(webView: WKWebView(frame: .zero)),
                                          history: HistoryStore())
        let view = VinylView(state: state, history: HistoryStore(), commands: controller, onBrowse: {}, onChangeMode: { _ in })
            .frame(width: 1280, height: 720)
            .environment(\.colorScheme, .dark)
            .defaultAppStorage(defaults)
        // ImageRenderer runs no tasks: the record's pattern is drawn here.
        let pressing = try #require(VinylPressing.make(colors: VinylPalette.shared.analyze(WhatsNewRenderTests.cover),
                                                       title: state.title, mix: Settings(defaults: defaults).vinylLookChoice.looks,
                                                       picture: WhatsNewRenderTests.cover))
        #expect(pressing.look == .marble)
        VinylPalette.shared.prepareTextureNow(for: pressing)
        _ = ImageRenderer(content: view).cgImage
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let cg = try #require(renderer.cgImage)
        try #require(NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]))
            .write(to: URL(fileURLWithPath: out).appendingPathComponent("E4-deck-one-look-marble.png"))
    }

    private func snap<V: View>(_ name: String, _ view: V) async throws {
        let hosting = NSHostingView(rootView: view.background(Color(white: 0.16)))
        hosting.frame = NSRect(origin: .zero, size: hosting.fittingSize)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = hosting // never ordered front
        hosting.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(400))
        hosting.layoutSubtreeIfNeeded()
        let rep = try #require(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        try #require(rep.representation(using: .png, properties: [:]))
            .write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
    }
}
