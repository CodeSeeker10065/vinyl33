import AppKit
import SwiftUI
import Testing
import WebKit
@testable import Vinyl33

/// Offscreen renders of the Update pill's slip on the deck (ImageRenderer
/// only: nothing on screen, no web page, no network). Runs only when
/// VINYL33_SLIP_RENDER names an output folder:
///   VINYL33_SLIP_RENDER=build/update-slip swift test --filter UpdateSlipRender
@MainActor @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["VINYL33_SLIP_RENDER"] != nil))
struct UpdateSlipRenderTests {
    let out = ProcessInfo.processInfo.environment["VINYL33_SLIP_RENDER"] ?? ""
    static let hd = CGSize(width: 1280, height: 720)
    static let minimum = CGSize(width: 900, height: 580)

    static func notes(_ count: Int) -> String {
        (1...count).map { "- **New thing \($0)**: what it does, told in a sentence that may well run on to a second line." }
            .joined(separator: "\n")
    }

    @Test func stills() throws {
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try render("1-slip-1280x720")
        try render("2-slip-minimum-900x580", size: Self.minimum)
        try render("3-one-feature", notes: Self.notes(1))
        try render("4-twelve-features", notes: Self.notes(12))
        try render("4b-twelve-features-minimum", notes: Self.notes(12), size: Self.minimum)
        try render("5-no-bullets", notes: try releaseBody("1.1.8"))
        try render("6-cannot-install", installs: false)
        try render("6b-cannot-install-no-bullets", notes: "", installs: false)
        for (index, swing) in [0.12, 0.2, 0.3, 0.45].enumerated() {
            try render("7-mid-swing-\(index + 1)", swing: swing)
        }
        try render("8-the-real-1.1.10-notes", notes: try releaseBody("1.1.10"))
        try render("9-long-words", notes: "- **\(String(repeating: "Wide", count: 30))**: \(String(repeating: "long", count: 60)).")
    }

    private func render(_ name: String, notes: String = PretendUpdate.notes, installs: Bool = true,
                        swing: Double = 1, size: CGSize = Self.hd) throws {
        let updates = UpdateChecker(pretend: PretendUpdate(version: "1.1.11", notes: notes, installs: installs))
        updates.slip.stage(swing: swing)
        let state = PlayerState()
        (state.title, state.artist, state.isPlaying) = ("Slow Rotation", "Nova Lane", true)
        (state.position, state.duration, state.fetchedAt) = (292, 332, .now)
        state.artwork = WhatsNewRenderTests.cover
        let controller = PlayerController(state: state, bridge: WebBridge(webView: WKWebView(frame: .zero)),
                                          history: HistoryStore())
        let renderer = ImageRenderer(content: VinylView(
            state: state, history: HistoryStore(), commands: controller, onBrowse: {},
            onChangeMode: { _ in }, updates: updates)
            .frame(width: size.width, height: size.height)
            .environment(\.colorScheme, .dark))
        renderer.scale = 2
        let cg = try #require(renderer.cgImage)
        try #require(NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]))
            .write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
    }
}
