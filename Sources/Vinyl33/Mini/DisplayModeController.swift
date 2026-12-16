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

    /// Called once another mode is on screen.
    @ObservationIgnored var onSwitched: (DisplayMode) -> Void = { _ in }

    @ObservationIgnored private let state: PlayerState
    @ObservationIgnored private let commands: PlayerController
    @ObservationIgnored private weak var mainWindow: NSWindow?
    @ObservationIgnored private var panel: FloatingPanel?
    @ObservationIgnored private var panelMode: DisplayMode?
    @ObservationIgnored private var fullScreenObserver: NSObjectProtocol?
    @ObservationIgnored private var notchIsland: NotchIslandController?

    static let pillSize = NSSize(width: 540, height: 60)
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
                                            onSwitch: { [weak self] in self?.switchTo($0) },
                                            menu: { [weak self] in self?.contextMenu() ?? NSMenu() })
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
        onSwitched(target)
    }

    func setMiniLyrics(_ on: Bool) {
        guard on != miniShowsLyrics else { return }
        miniShowsLyrics = on
        Settings.shared.miniShowsLyrics = on
        updateLyricsDemand()
        guard mode == .mini, let panel else { return }

        // Grow/shrink downward from a fixed top edge, staying on screen.
        let height = Self.size(for: .mini, lyrics: on).height * Self.scale(for: .mini)
        configureResizing(panel, for: .mini)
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

    /// The small players' menu, and View ▸ Synced Lyrics (LRCLIB).
    func toggleSyncedLyrics() {
        commands.setSyncedLyricsEnabled(!state.syncedLyricsPreferred)
        updateLyricsDemand()
    }

    /// Lyrics fetching only runs while someone shows them: the mini player's
    /// drawer, or the pill / notch unless Synced Lyrics is off (plain text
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

    /// The SwiftUI content of the mini / pill panel, scaled to the panel.
    func makePanelRoot(for target: DisplayMode) -> AnyView {
        if target == .pill {
            return AnyView(ScaledPanelRoot(state: state, modes: self,
                                           baseWidth: Self.pillSize.width,
                                           baseCornerRadius: Self.pillSize.height / 2) {
                DockPillView(state: self.state, commands: self.commands, modes: self)
            })
        }
        return AnyView(ScaledPanelRoot(state: state, modes: self,
                                       baseWidth: Self.miniWidth,
                                       baseCornerRadius: MiniPlayerView.cornerRadius) {
            MiniPlayerView(state: self.state, commands: self.commands, modes: self)
        })
    }

    private func showPanel(for target: DisplayMode) {
        closePanel()
        let panel = FloatingPanel(contentRect: initialFrame(for: target))
        let hosting = PanelHostingView(rootView: makePanelRoot(for: target))
        hosting.sizingOptions = [] // the controller owns the panel's size
        panel.contentView = hosting
        configureResizing(panel, for: target)
        panel.orderFrontRegardless()
        self.panel = panel
        panelMode = target
    }

    /// An edge drag ended: remember the new size.
    func panelDidResize() {
        guard let panel, let panelMode else { return }
        let base = Self.size(for: panelMode, lyrics: miniShowsLyrics)
        Settings.shared.setPanelScale(panel.frame.width / base.width, for: panelMode)
        panel.invalidateShadow()
    }

    /// Drag-resizing keeps the default proportions, within the size limits.
    private func configureResizing(_ panel: NSPanel, for target: DisplayMode) {
        let base = Self.size(for: target, lyrics: miniShowsLyrics)
        let limits = Self.scaleLimits(for: target)
        panel.contentAspectRatio = base
        panel.contentMinSize = NSSize(width: base.width * limits.lowerBound,
                                      height: base.height * limits.lowerBound)
        panel.contentMaxSize = NSSize(width: base.width * limits.upperBound,
                                      height: base.height * limits.upperBound)
    }

    private func closePanel() {
        guard let panel else { return }
        savePanelPosition()
        panel.orderOut(nil)
        panel.contentView = nil // tears the SwiftUI views down
        self.panel = nil
        panelMode = nil
    }

    // MARK: Size

    static let sizePresets: [(label: String, scale: CGFloat)] = [
        ("Small", 0.8), ("Default", 1.0), ("Large", 1.25), ("Extra Large", 1.5),
    ]

    static func scaleLimits(for mode: DisplayMode) -> ClosedRange<CGFloat> {
        mode == .notch ? 0.8...1.5 : 0.8...2.0
    }

    static func scale(for mode: DisplayMode) -> CGFloat {
        let limits = scaleLimits(for: mode)
        return min(max(Settings.shared.panelScale(for: mode), limits.lowerBound), limits.upperBound)
    }

    /// Size menu: resize the mini / pill in place (top-left corner fixed)
    /// or rebuild the notch island at the new size.
    func setScale(_ scale: CGFloat, for target: DisplayMode) {
        let limits = Self.scaleLimits(for: target)
        Settings.shared.setPanelScale(min(max(scale, limits.lowerBound), limits.upperBound),
                                      for: target)
        switch target {
        case .mini, .pill:
            guard let panel, panelMode == target else { return }
            let size = Self.size(for: target, lyrics: miniShowsLyrics)
            let s = Self.scale(for: target)
            var frame = panel.frame
            frame.origin.y = frame.maxY - size.height * s
            frame.size = NSSize(width: size.width * s, height: size.height * s)
            if let visible = (panel.screen ?? NSScreen.main)?.visibleFrame {
                frame.origin.x = min(max(frame.minX, visible.minX), visible.maxX - frame.width)
                frame.origin.y = max(frame.minY, visible.minY)
            }
            panel.setFrame(frame, display: true, animate: true)
            panel.invalidateShadow()
        case .notch:
            notchIsland?.refreshSize()
        case .full:
            break
        }
    }

    static func size(for mode: DisplayMode, lyrics: Bool) -> NSSize {
        switch mode {
        case .pill: pillSize
        default: NSSize(width: miniWidth,
                        height: miniCompactHeight + (lyrics ? miniLyricsHeight : 0))
        }
    }

    private func initialFrame(for target: DisplayMode) -> NSRect {
        let base = Self.size(for: target, lyrics: miniShowsLyrics)
        let scale = Self.scale(for: target)
        let size = NSSize(width: base.width * scale, height: base.height * scale)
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
        for option in ModeSwitcher.options {
            menu.addItem(ActionMenuItem(option.label, checked: mode == option.mode) { [weak self] in
                self?.switchTo(option.mode)
            })
        }
        menu.addItem(sizeMenuItem(for: mode))
        menu.addItem(.separator())
        if mode == .mini {
            menu.addItem(ActionMenuItem("Show Lyrics", checked: miniShowsLyrics) { [weak self] in
                guard let self else { return }
                self.setMiniLyrics(!self.miniShowsLyrics)
            })
        }
        let synced = ActionMenuItem(LyricsProvider.menuTitle,
                                    checked: state.syncedLyricsPreferred) { [weak self] in
            self?.toggleSyncedLyrics()
        }
        synced.toolTip = LyricsProvider.menuHelp
        menu.addItem(synced)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Vinyl 33⅓",
                     action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        return menu
    }

    private func sizeMenuItem(for target: DisplayMode) -> NSMenuItem {
        let item = NSMenuItem(title: "Size", action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        let current = Self.scale(for: target)
        for preset in Self.sizePresets {
            submenu.addItem(ActionMenuItem(preset.label,
                                           checked: abs(current - preset.scale) < 0.02) { [weak self] in
                self?.setScale(preset.scale, for: target)
            })
        }
        if target == .mini || target == .pill {
            submenu.addItem(.separator())
            let tip = NSMenuItem(title: "Or drag an edge to resize", action: nil, keyEquivalent: "")
            tip.isEnabled = false
            submenu.addItem(tip)
        }
        item.submenu = submenu
        return item
    }
}
