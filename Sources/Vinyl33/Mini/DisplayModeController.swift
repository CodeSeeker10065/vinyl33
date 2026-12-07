import AppKit
import SwiftUI

enum DisplayMode: String {
    case full, mini, pill, notch
}

/// Swaps between the full window (deck/browse), the floating mini player,
/// the dock pill and the notch island. Only one of them is on screen at a
/// time. The main window is only ordered out — never closed — so the
/// embedded web player, and the music, keeps running underneath.
@MainActor
@Observable
final class DisplayModeController {
    private(set) var mode: DisplayMode = .full
    /// Whether the mini player has its lyrics drawer open (persisted).
    private(set) var miniShowsLyrics: Bool

    @ObservationIgnored private let state: PlayerState
    @ObservationIgnored private let commands: PlayerController
    @ObservationIgnored private weak var mainWindow: NSWindow?
    @ObservationIgnored private var panel: FloatingPanel?
    @ObservationIgnored private var panelMode: DisplayMode?
    @ObservationIgnored private var fullScreenObserver: NSObjectProtocol?
    @ObservationIgnored private var notchIsland: NotchIslandController?

    static let pillSize = NSSize(width: 460, height: 60)
    static let miniWidth: CGFloat = 340
    static let miniCompactHeight: CGFloat = 164
    static let miniLyricsHeight: CGFloat = 300 // added below the compact part

    init(state: PlayerState, commands: PlayerController, mainWindow: NSWindow?,
         miniShowsLyrics: Bool? = nil) {
        self.state = state
        self.commands = commands
        self.mainWindow = mainWindow
        self.miniShowsLyrics = miniShowsLyrics ?? Settings.shared.miniShowsLyrics
        notchIsland = NotchIslandController(state: state, commands: commands,
                                            onOpenDeck: { [weak self] in self?.switchTo(.full) })
    }

    // MARK: Switching

    func switchTo(_ target: DisplayMode) {
        guard target != mode else {
            if target == .full {
                mainWindow?.makeKeyAndOrderFront(nil)
                NSApp.activate()
            }
            panel?.orderFrontRegardless()
            return
        }
        // A full-screen window can't just be hidden: leave full screen first.
        if target != .full, let mainWindow, mainWindow.styleMask.contains(.fullScreen) {
            guard fullScreenObserver == nil else { return }
            fullScreenObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didExitFullScreenNotification, object: mainWindow, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if let observer = self.fullScreenObserver {
                        NotificationCenter.default.removeObserver(observer)
                    }
                    self.fullScreenObserver = nil
                    self.switchTo(target)
                }
            }
            mainWindow.toggleFullScreen(nil)
            return
        }

        let previous = mode
        mode = target
        switch target {
        case .full:
            closePanel()
            notchIsland?.hide()
            mainWindow?.makeKeyAndOrderFront(nil)
            NSApp.activate()
        case .mini, .pill:
            notchIsland?.hide()
            showPanel(for: target)
            if previous == .full { mainWindow?.orderOut(nil) }
        case .notch:
            closePanel()
            notchIsland?.show()
            if previous == .full { mainWindow?.orderOut(nil) }
        }
        updateLyricsDemand()
    }

    func setMiniLyrics(_ on: Bool) {
        guard on != miniShowsLyrics else { return }
        miniShowsLyrics = on
        Settings.shared.miniShowsLyrics = on
        updateLyricsDemand()
        guard mode == .mini, let panel else { return }

        // Grow/shrink downward from a fixed top edge, staying on screen.
        let height = Self.size(for: .mini, lyrics: on).height
        var frame = panel.frame
        frame.origin.y = frame.maxY - height
        frame.size.height = height
        if let visible = (panel.screen ?? NSScreen.main)?.visibleFrame,
           frame.minY < visible.minY {
            frame.origin.y = visible.minY
        }
        panel.setFrame(frame, display: true, animate: true)
        panel.invalidateShadow()
    }

    func setSyncedLyrics(_ on: Bool) {
        commands.setSyncedLyricsEnabled(on)
        updateLyricsDemand()
    }

    /// Lyrics fetching only runs while someone shows them: the mini player's
    /// drawer, or the pill / notch when synced lines are wanted (plain text
    /// is useless in a one-line view).
    private func updateLyricsDemand() {
        let wantsLine = state.syncedLyricsPreferred
        commands.setLyricsEnabled(mode == .mini && miniShowsLyrics, by: .mini)
        commands.setLyricsEnabled(mode == .pill && wantsLine, by: .pill)
        commands.setLyricsEnabled(mode == .notch && wantsLine, by: .notch)
    }

    /// Remember where the panel sits (called on switch and on quit).
    func savePanelPosition() {
        guard let panel, let panelMode else { return }
        Settings.shared.setPanelTopLeft(NSPoint(x: panel.frame.minX, y: panel.frame.maxY),
                                        for: panelMode)
    }

    // MARK: Panel

    private func showPanel(for target: DisplayMode) {
        closePanel()
        let panel = FloatingPanel(contentRect: initialFrame(for: target))
        let root: AnyView = target == .pill
            ? AnyView(DockPillView(state: state, commands: commands, modes: self))
            : AnyView(MiniPlayerView(state: state, commands: commands, modes: self))
        let hosting = PanelHostingView(rootView: root)
        hosting.sizingOptions = [] // the controller owns the panel's size
        panel.contentView = hosting
        panel.orderFrontRegardless()
        self.panel = panel
        panelMode = target
    }

    private func closePanel() {
        guard let panel else { return }
        savePanelPosition()
        panel.orderOut(nil)
        panel.contentView = nil // tears the SwiftUI views down
        self.panel = nil
        panelMode = nil
    }

    private static func size(for mode: DisplayMode, lyrics: Bool) -> NSSize {
        switch mode {
        case .pill: pillSize
        default: NSSize(width: miniWidth,
                        height: miniCompactHeight + (lyrics ? miniLyricsHeight : 0))
        }
    }

    private func initialFrame(for target: DisplayMode) -> NSRect {
        let size = Self.size(for: target, lyrics: miniShowsLyrics)
        if let topLeft = Settings.shared.panelTopLeft(for: target) {
            let frame = NSRect(x: topLeft.x, y: topLeft.y - size.height,
                               width: size.width, height: size.height)
            let center = NSPoint(x: frame.midX, y: frame.midY)
            if NSScreen.screens.contains(where: { $0.visibleFrame.contains(center) }) {
                return frame
            }
        }
        let visible = (mainWindow?.screen ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        switch target {
        case .pill: // centred, just above the Dock
            return NSRect(x: visible.midX - size.width / 2, y: visible.minY + 14,
                          width: size.width, height: size.height)
        default: // top-right corner
            return NSRect(x: visible.maxX - size.width - 20,
                          y: visible.maxY - size.height - 20,
                          width: size.width, height: size.height)
        }
    }

    // MARK: Right-click menu

    func contextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(ActionMenuItem("Full Player") { [weak self] in self?.switchTo(.full) })
        if mode != .mini {
            menu.addItem(ActionMenuItem("Mini Player") { [weak self] in self?.switchTo(.mini) })
        }
        if mode != .pill {
            menu.addItem(ActionMenuItem("Dock Pill") { [weak self] in self?.switchTo(.pill) })
        }
        menu.addItem(ActionMenuItem("Notch Island") { [weak self] in self?.switchTo(.notch) })
        menu.addItem(.separator())
        if mode == .mini {
            menu.addItem(ActionMenuItem("Show Lyrics", checked: miniShowsLyrics) { [weak self] in
                guard let self else { return }
                self.setMiniLyrics(!self.miniShowsLyrics)
            })
        }
        menu.addItem(ActionMenuItem("Synced Lyrics (LRCLIB)",
                                    checked: state.syncedLyricsPreferred) { [weak self] in
            guard let self else { return }
            self.setSyncedLyrics(!self.state.syncedLyricsPreferred)
        })
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Vinyl 33⅓",
                     action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        return menu
    }
}
