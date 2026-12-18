import SwiftUI

/// Both kinds of input report physical finger travel, left for next.
enum DeckSwipe {
    static func offset(_ travel: CGSize) -> CGFloat {
        guard abs(travel.width) > abs(travel.height) * 1.5 else { return 0 }
        return 64 * tanh(travel.width / 128)
    }

    static func direction(_ travel: CGSize) -> RecordDirection? {
        guard abs(travel.width) >= 64, offset(travel) != 0 else { return nil }
        return travel.width < 0 ? .next : .previous
    }
}

/// Tracks the bounds of the record and cover without covering any controls.
/// As with the queue, watch local scroll events. Follow only gestures that
/// began here, through release even if the pointer leaves the cover.
struct DeckScroll: NSViewRepresentable {
    let onMove: (CGFloat) -> Void
    let onEnd: (RecordDirection?) -> Void

    func makeNSView(context: Context) -> ScrollTarget { ScrollTarget() }
    func updateNSView(_ view: ScrollTarget, context: Context) {
        view.onMove = onMove
        view.onEnd = onEnd
    }

    static func dismantleNSView(_ view: ScrollTarget, coordinator: ()) {
        view.stop()
    }

    final class ScrollTarget: NSView {
        var onMove: ((CGFloat) -> Void)?
        var onEnd: ((RecordDirection?) -> Void)?
        private var travel: CGSize?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                nonisolated(unsafe) let local = event
                let handled = MainActor.assumeIsolated { self?.handle(local) ?? false }
                return handled ? nil : event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            travel = nil
        }

        private func handle(_ event: NSEvent) -> Bool {
            guard let window, event.window === window, window.isVisible, window.attachedSheet == nil,
                  event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return false }
            return track(event, inside: bounds.contains(convert(event.locationInWindow, from: nil)))
        }

        func track(_ event: NSEvent, inside: Bool) -> Bool {
            guard event.momentumPhase.isEmpty else { return false }
            if event.phase.contains(.began) {
                travel = inside && event.hasPreciseScrollingDeltas ? .zero : nil
            }
            guard var total = travel else { return false }
            let sign: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
            total.width += sign * event.scrollingDeltaX
            total.height += sign * event.scrollingDeltaY
            if event.phase.contains(.cancelled) || event.phase.contains(.ended) {
                travel = nil
                onEnd?(event.phase.contains(.cancelled) ? nil : DeckSwipe.direction(total))
            } else {
                travel = total
                onMove?(DeckSwipe.offset(total))
            }
            return DeckSwipe.offset(total) != 0
        }
    }
}
