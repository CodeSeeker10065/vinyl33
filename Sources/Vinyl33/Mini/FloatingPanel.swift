import AppKit
import SwiftUI

/// Borderless, always-on-top panel for the mini player and the dock pill.
/// Non-activating: clicking it never steals focus from the app you're in.
final class FloatingPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(contentRect: contentRect,
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        // Follow the user across Spaces and over full-screen apps.
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        animationBehavior = .utilityWindow
        appearance = NSAppearance(named: .darkAqua)
    }

    override var canBecomeMain: Bool { false }
}

/// Buttons must work on the first click even while another app is active.
/// Also the panel's top-level view: SwiftUI resets the pointer to an arrow
/// on its own mouse-moved / cursor-update handling, so the edge-resize
/// cursor is re-applied here, after SwiftUI has had its say.
final class PanelHostingView<Content: View>: NSHostingView<Content> {
    private weak var chrome: PanelChromeView?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        applyResizeCursor(for: event)
    }

    override func cursorUpdate(with event: NSEvent) {
        if !applyResizeCursor(for: event) { super.cursorUpdate(with: event) }
    }

    @discardableResult
    private func applyResizeCursor(for event: NSEvent) -> Bool {
        guard let chrome = findChrome(),
              let cursor = chrome.resizeCursor(atWindowPoint: event.locationInWindow)
        else { return false }
        cursor.set()
        return true
    }

    private func findChrome() -> PanelChromeView? {
        if let chrome, chrome.window === window { return chrome }
        func search(_ view: NSView) -> PanelChromeView? {
            if let match = view as? PanelChromeView { return match }
            for sub in view.subviews { if let match = search(sub) { return match } }
            return nil
        }
        chrome = search(self)
        return chrome
    }
}

/// The panel's frosted backdrop, and also its "handle": drag anywhere that
/// isn't a control to move the panel, double-click to go back to the full
/// player, right-click for the mode menu.
struct PanelChrome: NSViewRepresentable {
    let cornerRadius: CGFloat
    let onDoubleClick: () -> Void
    let menu: () -> NSMenu
    var onResizeEnd: () -> Void = {}

    func makeNSView(context: Context) -> PanelChromeView {
        let view = PanelChromeView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.cornerRadius = cornerRadius
        view.maskImage = PanelChromeView.roundedMask(radius: cornerRadius)
        return view
    }

    func updateNSView(_ view: PanelChromeView, context: Context) {
        if view.cornerRadius != cornerRadius { // panel was resized
            view.cornerRadius = cornerRadius
            view.maskImage = PanelChromeView.roundedMask(radius: cornerRadius)
        }
        view.onDoubleClick = onDoubleClick
        view.menuProvider = menu
        view.onResizeEnd = onResizeEnd
    }
}

final class PanelChromeView: NSVisualEffectView {
    var onDoubleClick: (() -> Void)?
    var menuProvider: (() -> NSMenu)?
    var onResizeEnd: (() -> Void)?
    var cornerRadius: CGFloat = 0

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let edge = edge(at: point) {
            resize(from: edge)
        } else if event.clickCount == 2 {
            onDoubleClick?()
        } else {
            window?.performDrag(with: event)
        }
    }

    // MARK: Edge resizing (borderless windows get no resize cursors from
    // AppKit, so the panel handles its own edges)

    private static let band: CGFloat = 9
    private var trackingArea: NSTrackingArea?
    private var showingResizeCursor = false

    /// Which edge or corner of the rounded shape a point is on, if within
    /// `band` of it. On the pill's round ends that's a corner (diagonal).
    private func edge(at p: NSPoint) -> NSCursor.FrameResizePosition? {
        let w = bounds.width, h = bounds.height
        let r = min(cornerRadius, w / 2, h / 2)
        let band = Self.band
        guard bounds.contains(p) else { return nil }
        let inCornerX = p.x < r || p.x > w - r
        let inCornerY = p.y < r || p.y > h - r
        let left = p.x < w / 2
        let bottom = p.y < h / 2 // not flipped: y grows upward
        if inCornerX, inCornerY {
            let center = NSPoint(x: left ? r : w - r, y: bottom ? r : h - r)
            let depth = r - hypot(p.x - center.x, p.y - center.y)
            guard depth > -1, depth < band else { return nil }
            switch (left, bottom) {
            case (true, true): return .bottomLeft
            case (false, true): return .bottomRight
            case (true, false): return .topLeft
            case (false, false): return .topRight
            }
        }
        let sides: [(NSCursor.FrameResizePosition, CGFloat)] =
            [(.left, p.x), (.right, w - p.x), (.bottom, p.y), (.top, h - p.y)]
        guard let nearest = sides.min(by: { $0.1 < $1.1 }), nearest.1 < band else { return nil }
        return nearest.0
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds,
                                  options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited,
                                            .cursorUpdate],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    /// The resize cursor for a point in window coordinates, if it's on an edge.
    func resizeCursor(atWindowPoint point: NSPoint) -> NSCursor? {
        edge(at: convert(point, from: nil)).map {
            NSCursor.frameResize(position: $0, directions: .all)
        }
    }

    override func cursorUpdate(with event: NSEvent) {
        if let cursor = resizeCursor(atWindowPoint: event.locationInWindow) {
            cursor.set()
            showingResizeCursor = true
        } else {
            super.cursorUpdate(with: event)
        }
    }

    override func mouseMoved(with event: NSEvent) {
        updateCursor(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseEntered(with event: NSEvent) {
        updateCursor(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        if showingResizeCursor {
            NSCursor.arrow.set()
            showingResizeCursor = false
        }
    }

    private func updateCursor(at point: NSPoint) {
        if let edge = edge(at: point) {
            NSCursor.frameResize(position: edge, directions: .all).set()
            showingResizeCursor = true
        } else if showingResizeCursor {
            NSCursor.arrow.set()
            showingResizeCursor = false
        }
    }

    /// Drag loop: the opposite edge stays put, the proportions stay locked
    /// (contentAspectRatio) within contentMinSize…contentMaxSize.
    private func resize(from edge: NSCursor.FrameResizePosition) {
        guard let window else { return }
        let start = window.frame
        let startMouse = NSEvent.mouseLocation
        let aspect = window.contentAspectRatio.width > 0
            ? window.contentAspectRatio.width / window.contentAspectRatio.height
            : start.width / start.height
        let minWidth = max(window.contentMinSize.width, 1)
        let maxWidth = window.contentMaxSize.width > 0 ? window.contentMaxSize.width : .greatestFiniteMagnitude
        let movesLeft = [.left, .topLeft, .bottomLeft].contains(edge)
        let movesRight = [.right, .topRight, .bottomRight].contains(edge)
        let movesTop = [.top, .topLeft, .topRight].contains(edge)
        let movesBottom = [.bottom, .bottomLeft, .bottomRight].contains(edge)

        NSCursor.frameResize(position: edge, directions: .all).push()
        defer { NSCursor.pop() }
        while let event = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if event.type == .leftMouseUp { break }
            let mouse = NSEvent.mouseLocation
            let dx = mouse.x - startMouse.x
            let dy = mouse.y - startMouse.y
            // Width the drag asks for, from whichever axes the edge moves.
            var widths: [CGFloat] = []
            if movesRight { widths.append(start.width + dx) }
            if movesLeft { widths.append(start.width - dx) }
            if movesTop { widths.append((start.height + dy) * aspect) }
            if movesBottom { widths.append((start.height - dy) * aspect) }
            let wanted = widths.max() ?? start.width
            let width = min(max(wanted, minWidth), maxWidth)
            let height = width / aspect
            var frame = NSRect(x: start.minX, y: start.maxY - height, width: width, height: height)
            if movesLeft { frame.origin.x = start.maxX - width }
            if movesTop, !movesBottom { frame.origin.y = start.minY } // grow upward
            window.setFrame(frame, display: true)
        }
        onResizeEnd?()
    }

    override func menu(for event: NSEvent) -> NSMenu? { menuProvider?() }

    /// Stretchable rounded-rect mask: shapes the behind-window blur and,
    /// through the window's alpha, its shadow.
    static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}

/// Renders a panel's SwiftUI content at its default size and scales it to
/// whatever size the panel is (drag-resized or picked from the Size menu),
/// so the layout never reflows. The frosted backdrop (an AppKit view, which
/// SwiftUI can't scale) is drawn at the real size behind it.
struct ScaledPanelRoot<Content: View>: View {
    let state: PlayerState
    let modes: DisplayModeController
    let baseWidth: CGFloat
    let baseCornerRadius: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { geo in
            let scale = max(geo.size.width / baseWidth, 0.1)
            content()
                .frame(width: baseWidth, height: geo.size.height / scale)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                .background {
                    // Clipped like the content, or its tint fills the
                    // panel's square corners.
                    PanelBackdrop(artwork: state.artwork,
                                  cornerRadius: baseCornerRadius * scale, modes: modes)
                        .clipShape(RoundedRectangle(cornerRadius: baseCornerRadius * scale))
                }
        }
    }
}

/// Closure-backed menu item for the panels' right-click menu.
final class ActionMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, checked: Bool = false, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(ActionMenuItem.fire), keyEquivalent: "")
        target = self
        state = checked ? .on : .off
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func fire() { handler() }
}
