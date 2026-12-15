import AppKit

/// Tells the album wall where the pointer really is, and when it being
/// outside the window doesn't mean leaving: while a menu is open (choosing
/// View → Show Album Wall puts it in the menu bar) and while the window is
/// resizing, moving or going in or out of full screen.
@MainActor
final class WallWindowWatch {
    /// After the window changes size or place, this long before the
    /// pointer being outside counts again.
    nonisolated static let settle: TimeInterval = 0.8

    private weak var window: NSWindow?
    private var menusOpen = 0
    private var windowChangedAt = Date.distantPast
    private var observers: [NSObjectProtocol] = []

    init(window: NSWindow) {
        self.window = window
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSMenu.didBeginTrackingNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.menusOpen += 1 }
        })
        observers.append(center.addObserver(forName: NSMenu.didEndTrackingNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.menusOpen = max(0, self.menusOpen - 1)
                self.windowChangedAt = .now   // a moment to get back over the window
            }
        })
        let changes: [Notification.Name] = [
            NSWindow.didResizeNotification, NSWindow.didMoveNotification,
            NSWindow.willEnterFullScreenNotification, NSWindow.didEnterFullScreenNotification,
            NSWindow.willExitFullScreenNotification, NSWindow.didExitFullScreenNotification,
            NSWindow.didDeminiaturizeNotification, NSWindow.didBecomeKeyNotification,
        ]
        for name in changes {
            observers.append(center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.windowChangedAt = .now }
            })
        }
    }

    isolated deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    /// The pointer is over the window, title bar included.
    var pointerInside: Bool {
        guard let window else { return false }
        return window.frame.contains(NSEvent.mouseLocation)
    }

    func isSuspended(now: Date = .now) -> Bool {
        Self.suspended(menusOpen: menusOpen, inLiveResize: window?.inLiveResize == true,
                       sinceWindowChange: now.timeIntervalSince(windowChangedAt))
    }

    nonisolated static func suspended(menusOpen: Int, inLiveResize: Bool, sinceWindowChange: TimeInterval) -> Bool {
        menusOpen > 0 || inLiveResize || sinceWindowChange < settle
    }
}
