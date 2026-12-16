import AppKit
import Observation
import SwiftUI

/// The printed slip that hangs from the deck's Update pill: whether it's
/// out, how it swings down and folds away, and what sends it away. It never
/// comes out by itself.
@MainActor
@Observable
final class UpdateSlip {
    /// Hanging, or folding away (it's gone once this turns false).
    private(set) var isShown = false
    private(set) var isFolding = false
    var isOpen: Bool { isShown && !isFolding }

    /// How far it has swung down and folded away, both running evenly from
    /// 0 to 1 (`SlipSwing` eases them).
    private(set) var swing = 0.0
    private(set) var fold = 0.0
    private(set) var reduceMotion = false
    /// Counts the times it came out: each one swings down anew.
    private(set) var times = 0
    /// An offscreen render: held where it is.
    private(set) var isStill = false

    enum Pace {
        static let swing = 1.1
        static let fold = 0.5
        /// Reduce Motion: a plain fade in and out.
        static let fade = 0.4
    }

    /// The full player is on screen (not mini, pill or notch; not minimised).
    @ObservationIgnored var isFullWindow: () -> Bool = { false }
    /// The deck is the face showing, with no wall or What's New over it.
    @ObservationIgnored private var isDeckFree = false
    /// Where the slip and its pill are in the window: a click anywhere else
    /// folds it.
    @ObservationIgnored var frame = CGRect.zero
    @ObservationIgnored var pillFrame = CGRect.zero
    @ObservationIgnored private var foldTask: Task<Void, Never>?
    @ObservationIgnored private var monitor: Any?

    /// There's a pill in sight to hang from.
    var canHang: Bool { isFullWindow() && isDeckFree }

    // MARK: Coming and going

    func open() {
        guard canHang, !isOpen else { return }
        foldTask?.cancel()
        reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        (swing, fold) = (0, 0)
        isFolding = false
        isShown = true
        times += 1
        installMonitor()
    }

    /// The view is up: down it swings.
    func swingDown() {
        guard isOpen, swing == 0, !isStill else { return }
        withAnimation(reduceMotion ? .easeInOut(duration: Pace.fade) : .linear(duration: Pace.swing)) { swing = 1 }
    }

    /// Folded away: Later, Esc, the pill again, a click elsewhere, or
    /// something else taking the deck.
    func foldAway() {
        guard isOpen else { return }
        isFolding = true
        removeMonitor()
        let length = reduceMotion ? Pace.fade : Pace.fold
        withAnimation(reduceMotion ? .easeInOut(duration: length) : .linear(duration: length)) { fold = 1 }
        foldTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(length))
            guard !Task.isCancelled else { return }
            // (A pill that was hidden came back only for the slip.)
            withAnimation(.easeOut(duration: 0.2)) { self?.gone() }
        }
    }

    /// Nothing left to hang from: the full player or the pill went.
    func closeAtOnce() {
        guard isShown else { return }
        foldTask?.cancel()
        gone()
    }

    private func gone() {
        removeMonitor()
        isShown = false
        isFolding = false
    }

    /// The deck is showing with nothing over it, or not any more.
    func deckIsFree(_ free: Bool) {
        isDeckFree = free
        if !free { foldAway() }
    }

    /// The idle album wall doesn't come up over the slip.
    func holdsBack(_ wall: AlbumWallModel) {
        let others = wall.isHeldBack
        wall.isHeldBack = { [weak self] in others() || self?.isShown == true }
    }

    /// Held still for a render.
    func stage(swing: Double = 1) {
        (self.swing, fold, isStill, isShown) = (swing, 0, true, true)
    }

    // MARK: Keys and clicks

    private func installMonitor() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown, .leftMouseDown, .rightMouseDown]
        ) { [weak self] event in
            // Local monitors run on the main thread. Only the verdict
            // crosses the isolation boundary (NSEvent isn't Sendable).
            nonisolated(unsafe) let unsafeEvent = event
            let used = MainActor.assumeIsolated { self?.handle(unsafeEvent) ?? false }
            return used ? nil : event
        }
    }

    private func removeMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    /// True when the slip used the event.
    private func handle(_ event: NSEvent) -> Bool {
        guard let window = event.window, window.isVisible, !(window is NSPanel) else { return false }
        if event.type == .keyDown { return press(event.keyCode) }
        if let content = window.contentView, window.styleMask.contains(.titled) {
            clicked(CGPoint(x: event.locationInWindow.x, y: content.bounds.height - event.locationInWindow.y))
        }
        return false // what was clicked still gets it: the deck stays usable
    }

    func press(_ keyCode: UInt16) -> Bool {
        guard keyCode == 53, isOpen else { return false } // esc
        foldAway()
        return true
    }

    /// A click in the window, from its top left. (The pill's own button
    /// folds the slip.)
    func clicked(_ point: CGPoint) {
        if !frame.insetBy(dx: -4, dy: -4).contains(point), !pillFrame.contains(point) { foldAway() }
    }
}
