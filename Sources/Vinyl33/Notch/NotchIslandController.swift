import AppKit
import SwiftUI

@MainActor
@Observable
final class NotchIslandModel {
    var isExpanded = false
}

/// The notch island (from NotchTune), one of the display modes: hugs the
/// MacBook notch (a top-centre pill on notchless screens). Collapsed it shows a spinning record and audio
/// bars; hover it to expand into a player. Never takes focus.
@MainActor
final class NotchIslandController: NSObject {
    private let state: PlayerState
    private let commands: PlayerController
    private let onSwitch: (DisplayMode) -> Void
    private let menu: () -> NSMenu
    private let model = NotchIslandModel()
    private var panel: NotchPanel?
    private var hostingView: NotchHostingView?
    private var metrics: NotchMetrics?
    private var expandTask: Task<Void, Never>?
    private var collapseTask: Task<Void, Never>?
    private var repositionTask: Task<Void, Never>?

    init(state: PlayerState, commands: PlayerController,
         onSwitch: @escaping (DisplayMode) -> Void,
         menu: @escaping () -> NSMenu) {
        self.state = state
        self.commands = commands
        self.onSwitch = onSwitch
        self.menu = menu
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(screenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func show() {
        guard panel == nil, let target = NotchPositioner.target() else { return }
        metrics = target.metrics
        let panel = NotchPanel(contentRect: target.panelFrame)
        let hosting = NotchHostingView(rootView: makeView(metrics: target.metrics))
        hosting.sizingOptions = []
        hosting.interactiveSize = { [weak self] in self?.interactiveSize ?? .zero }
        hosting.onHoverChanged = { [weak self] inside in self?.hoverChanged(inside: inside) }
        hosting.menuProvider = { [weak self] in self?.menu() ?? NSMenu() }
        panel.contentView = hosting
        panel.setFrame(target.panelFrame, display: true)
        panel.orderFrontRegardless()
        self.panel = panel
        hostingView = hosting
    }

    func hide() {
        expandTask?.cancel()
        collapseTask?.cancel()
        expandTask = nil
        collapseTask = nil
        model.isExpanded = false
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
        hostingView = nil
    }

    private func makeView(metrics: NotchMetrics) -> NotchView {
        NotchView(state: state, model: model, metrics: metrics, commands: commands,
                  onSwitch: { [weak self] mode in
                      self?.model.isExpanded = false
                      self?.onSwitch(mode)
                  })
    }

    private var interactiveSize: CGSize {
        guard let metrics else { return .zero }
        return metrics.islandSize(expanded: model.isExpanded, hasTrack: state.hasTrack,
                                  showsLyric: !state.currentSyncedLines.isEmpty)
    }

    // MARK: Hover → expand / collapse (debounced)

    private func hoverChanged(inside: Bool) {
        if inside {
            collapseTask?.cancel()
            collapseTask = nil
            guard !model.isExpanded, expandTask == nil else { return }
            expandTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled, let self else { return }
                self.model.isExpanded = true
                self.expandTask = nil
            }
        } else {
            expandTask?.cancel()
            expandTask = nil
            guard model.isExpanded, collapseTask == nil else { return }
            collapseTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled, let self else { return }
                self.collapseTask = nil
                self.model.isExpanded = false
            }
        }
    }

    // MARK: Displays plugged/unplugged (notifications come in bursts)

    @objc private func screenParametersChanged() {
        repositionTask?.cancel()
        repositionTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.reposition()
        }
    }

    /// Size changed (right-click → Size): rebuild at the new metrics.
    func refreshSize() { reposition() }

    private func reposition() {
        guard let panel, let hostingView, let target = NotchPositioner.target() else { return }
        if target.metrics != metrics {
            metrics = target.metrics
            hostingView.rootView = makeView(metrics: target.metrics)
        }
        panel.setFrame(target.panelFrame, display: true)
        panel.orderFrontRegardless()
    }
}

final class NotchPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(contentRect: contentRect, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none // SwiftUI drives the animation
        appearance = NSAppearance(named: .darkAqua)
    }

    // Never steal focus from the frontmost app.
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Keeps the oversized transparent panel click-through outside the island's
/// current shape (so the menu bar beside the notch stays usable), and lets
/// buttons work without the panel being key.
final class NotchHostingView: NSHostingView<NotchView> {
    /// The island's current interactive size; .zero = fully click-through.
    var interactiveSize: () -> CGSize = { .zero }
    var onHoverChanged: (Bool) -> Void = { _ in }
    /// Right-click: the same mode / size / lyrics menu as the floating panels.
    var menuProvider: (() -> NSMenu)?
    private var trackingArea: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func menu(for event: NSEvent) -> NSMenu? { menuProvider?() }

    private var interactiveRect: NSRect {
        let size = interactiveSize()
        guard size.width > 0, size.height > 0 else { return .zero }
        let y = isFlipped ? 0 : bounds.height - size.height
        return NSRect(x: (bounds.width - size.width) / 2, y: y,
                      width: size.width, height: size.height)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        return interactiveRect.contains(local) ? super.hitTest(point) : nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds,
                                  options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseMoved(with event: NSEvent) { reportHover(for: event) }
    override func mouseEntered(with event: NSEvent) { reportHover(for: event) }
    override func mouseExited(with event: NSEvent) { onHoverChanged(false) }

    private func reportHover(for event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        onHoverChanged(interactiveRect.contains(local))
    }
}
