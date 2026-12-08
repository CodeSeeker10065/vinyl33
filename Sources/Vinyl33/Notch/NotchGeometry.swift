import AppKit

/// Island geometry, shared by the window layer (hit-testing) and the views
/// (visible frame) so the clickable region and the shape never disagree.
/// Ported from NotchTune.
struct NotchMetrics: Equatable {
    let hasNotch: Bool
    /// Physical notch width, or a synthetic pill width on notchless screens.
    let notchWidth: CGFloat
    let notchHeight: CGFloat
    /// User-picked size (right-click → Size). The part in the menu bar stays
    /// the notch's height; only what hangs below it scales.
    var scale: CGFloat = 1

    /// Idle: exactly covers the notch (small anti-aliasing bleed).
    var collapsedSize: CGSize {
        CGSize(width: notchWidth + (hasNotch ? 4 : 0), height: notchHeight)
    }

    /// Playing: extends past the notch so the record + audio bars show.
    var collapsedPlayingSize: CGSize {
        CGSize(width: collapsedSize.width + 84, height: notchHeight)
    }

    /// Height of the lyric strip hung under the collapsed island.
    var lyricStripHeight: CGFloat { 30 * scale }

    /// Playing with synced lyrics: a one-line lyric strip under the notch
    /// (karaoke, like the dock pill). Only a little wider than playing, as
    /// the top row still sits in the menu bar over its status icons.
    var collapsedLyricSize: CGSize {
        CGSize(width: collapsedPlayingSize.width + 100 * scale,
               height: notchHeight + lyricStripHeight)
    }

    /// Expanded content is laid out at this size, then scaled.
    var expandedContentBaseSize: CGSize {
        CGSize(width: notchWidth + 360, height: hasNotch ? 92 : 102)
    }

    /// Content sits below the physical notch (camera housing).
    var expandedTopInset: CGFloat { hasNotch ? notchHeight : 0 }

    var expandedSize: CGSize {
        let base = expandedContentBaseSize
        return CGSize(width: base.width * scale, height: expandedTopInset + base.height * scale)
    }

    /// Max footprint; the panel is framed once and never resized.
    var panelSize: CGSize {
        CGSize(width: expandedSize.width + 40, height: expandedSize.height + 40)
    }

    func islandSize(expanded: Bool, hasTrack: Bool, showsLyric: Bool = false) -> CGSize {
        if expanded { return expandedSize }
        guard hasTrack else { return collapsedSize }
        return showsLyric ? collapsedLyricSize : collapsedPlayingSize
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
                                   notchHeight: notch.height,
                                   scale: DisplayModeController.scale(for: .notch))
            anchorX = notch.midX
        } else {
            metrics = NotchMetrics(hasNotch: false, notchWidth: 190, notchHeight: 30,
                                   scale: DisplayModeController.scale(for: .notch))
            anchorX = screen.frame.midX
        }

        let size = metrics.panelSize
        let frame = NSRect(x: anchorX - size.width / 2, y: screen.frame.maxY - size.height,
                           width: size.width, height: size.height)
        return Target(metrics: metrics, panelFrame: frame)
    }
}
