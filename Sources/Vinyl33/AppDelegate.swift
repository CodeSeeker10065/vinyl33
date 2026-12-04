import AppKit
import SwiftUI
import WebKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let state = PlayerState()
    private let history = HistoryStore()
    private var webView: WKWebView!
    private var bridge: WebBridge!
    private var controller: PlayerController!
    private var window: NSWindow!

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Headless debug renderer: writes a PNG of the deck view and exits.
        if let snapshotPath = ProcessInfo.processInfo.environment["VINYL33_SNAPSHOT"] {
            renderDeckSnapshot(to: snapshotPath)
            return
        }

        webView = PlayerWebView.make()
        bridge = WebBridge(webView: webView)
        controller = PlayerController(state: state, bridge: bridge, history: history)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1120, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Vinyl 33⅓"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.collectionBehavior = [.fullScreenPrimary]
        window.minSize = NSSize(width: 900, height: 580)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = .black
        window.center()
        window.contentView = NSHostingView(rootView: RootView(
            state: state, history: history, commands: controller, webView: webView
        ))
        window.makeKeyAndOrderFront(nil)
        self.window = window

        NSApp.activate(ignoringOtherApps: true)
        controller.start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true // it's a music player: closing the window stops the music
    }

    func applicationShouldHandleReopen(_ sender: NSApplication,
                                       hasVisibleWindows flag: Bool) -> Bool {
        if !flag { window?.makeKeyAndOrderFront(nil) }
        return true
    }

    // MARK: Headless snapshot (debug)

    private func renderDeckSnapshot(to path: String) {
        let fakeState = PlayerState()
        fakeState.isReady = true
        fakeState.title = "Less than a Lover"
        fakeState.artist = "JENNIE"
        fakeState.isPlaying = true
        fakeState.position = 291
        fakeState.duration = 332
        fakeState.fetchedAt = .now
        fakeState.artwork = NSImage(size: NSSize(width: 544, height: 544),
                                    flipped: false) { rect in
            NSGradient(colors: [.systemTeal, .systemIndigo, .black])?
                .draw(in: rect, angle: 45)
            return true
        }
        let fakeWebView = PlayerWebView.make()
        let fakeBridge = WebBridge(webView: fakeWebView)
        let fakeController = PlayerController(state: fakeState, bridge: fakeBridge,
                                              history: history)

        let hosting = NSHostingView(rootView: VinylView(
            state: fakeState, history: history, commands: fakeController,
            onBrowse: {}
        ))
        var size = CGSize(width: 1120, height: 700)
        if let raw = ProcessInfo.processInfo.environment["VINYL33_SNAPSHOT_SIZE"] {
            let parts = raw.split(separator: "x").compactMap { Double($0) }
            if parts.count == 2 { size = CGSize(width: parts[0], height: parts[1]) }
        }
        hosting.frame = NSRect(origin: .zero, size: size)

        let window = NSWindow(contentRect: hosting.frame,
                              styleMask: [.titled, .closable, .miniaturizable,
                                          .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = hosting // never ordered front — stays invisible
        hosting.layoutSubtreeIfNeeded()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            if let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) {
                hosting.cacheDisplay(in: hosting.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: path))
            }
            NSApp.terminate(nil)
        }
    }
}
