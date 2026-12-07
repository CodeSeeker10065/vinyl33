import AppKit

/// Island geometry, shared by the window layer (hit-testing) and the views
/// (visible frame) so the clickable region and the shape never disagree.
/// Ported from NotchTune.
struct NotchMetrics: Equatable {
    let hasNotch: Bool
    /// Physical notch width, or a synthetic pill width on notchless screens.
    let notchWidth: CGFloat
    let notchHeight: CGFloat

    /// Idle: exactly covers the notch (small anti-aliasing bleed).
    var collapsedSize: CGSize {
        CGSize(width: notchWidth + (hasNotch ? 4 : 0), height: notchHeight)
    }

    /// Playing: extends past the notch so the record + audio bars show.
    var collapsedPlayingSize: CGSize {
        CGSize(width: collapsedSize.width + 84, height: notchHeight)
    }

    /// Content sits below the physical notch (camera housing).
    var expandedSize: CGSize {
        CGSize(width: notchWidth + 280, height: (hasNotch ? notchHeight : 10) + 92)
    }

    /// Max footprint; the panel is framed once and never resized.
    var panelSize: CGSize {
        CGSize(width: expandedSize.width + 40, height: expandedSize.height + 40)
    }

    func islandSize(expanded: Bool, hasTrack: Bool) -> CGSize {
        if expanded { return expandedSize }
        return hasTrack ? collapsedPlayingSize : collapsedSize
    }
}

extension NSScreen {
    /// The notch rect in screen coordinates, or nil on notchless screens.
    var notchRect: NSRect? {
        guard safeAreaInsets.top > 0,
              let left = auxiliaryTopLeftArea,
              let right = auxiliaryTopRightArea else { return nil }
        return NSRect(x: left.maxX,
                      y: frame.maxY - safeAreaInsets.top,
                      width: right.minX - left.maxX,
                      height: safeAreaInsets.top)
    }
}

@MainActor
enum NotchPositioner {
    struct Target {
        let metrics: NotchMetrics
        let panelFrame: NSRect
    }

    /// Prefers the screen with a notch; notchless setups get a top-centre pill.
    static func target() -> Target? {
        let screen = NSScreen.screens.first(where: { $0.notchRect != nil }) ?? NSScreen.main
        guard let screen else { return nil }

        let metrics: NotchMetrics
        let anchorX: CGFloat
        if let notch = screen.notchRect {
            metrics = NotchMetrics(hasNotch: true, notchWidth: notch.width,
                                   notchHeight: notch.height)
            anchorX = notch.midX
        } else {
            metrics = NotchMetrics(hasNotch: false, notchWidth: 190, notchHeight: 30)
            anchorX = screen.frame.midX
        }

        let size = metrics.panelSize
        let frame = NSRect(x: anchorX - size.width / 2, y: screen.frame.maxY - size.height,
                           width: size.width, height: size.height)
        return Target(metrics: metrics, panelFrame: frame)
    }
}
