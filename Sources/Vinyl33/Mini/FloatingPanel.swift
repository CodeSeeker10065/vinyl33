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
final class PanelHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The panel's frosted backdrop, and also its "handle": drag anywhere that
/// isn't a control to move the panel, double-click to go back to the full
/// player, right-click for the mode menu.
struct PanelChrome: NSViewRepresentable {
    let cornerRadius: CGFloat
    let onDoubleClick: () -> Void
    let menu: () -> NSMenu

    func makeNSView(context: Context) -> PanelChromeView {
        let view = PanelChromeView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.maskImage = PanelChromeView.roundedMask(radius: cornerRadius)
        return view
    }

    func updateNSView(_ view: PanelChromeView, context: Context) {
        view.onDoubleClick = onDoubleClick
        view.menuProvider = menu
    }
}

final class PanelChromeView: NSVisualEffectView {
    var onDoubleClick: (() -> Void)?
    var menuProvider: (() -> NSMenu)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onDoubleClick?()
        } else {
            window?.performDrag(with: event)
        }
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
