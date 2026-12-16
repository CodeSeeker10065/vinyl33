import SwiftUI

/// Where the crate and its text stand in the window: side by side, the
/// pair centred across it and in the space above the bottom bar, as big as
/// fits clear of the bar, the mode switcher and the edges.
struct WhatsNewLayout {
    let size: CGSize
    let camera: CrateCamera
    let box: CrateBox
    /// How the divider stands: right behind the records.
    let divider: RecordPose
    /// Everything written scales with the crate (1 in a 1280×720 window).
    let scale: CGFloat
    let textFrame: CGRect
    /// The crate on screen, its divider included.
    let crateFrame: CGRect

    /// The deck's bottom bar, and the line of hints above it.
    static let bottomBar: CGFloat = 88
    static let hintRise: CGFloat = 16
    /// The mode switcher at the top (a little more than its own size).
    static let switcher = CGSize(width: 300, height: 44)
    /// The close pill at the top right, with a little air.
    static let closePill = CGRect(x: -118, y: 46, width: 118, height: 44)

    static let dividerTab: (CGFloat, CGFloat) = (0.09, 0.83)
    static let dividerTabHeight: CGFloat = 0.125
    private static let dividerHeight = 1.14
    private static let textWidth: CGFloat = 380
    private static let between: CGFloat = 22
    /// The record's size in a 1280×720 window, as designed.
    private static let designSize: CGFloat = 283
    private static let largest: CGFloat = 520

    init(size: CGSize, records: Int) {
        self.size = size
        // Only as deep as the records standing in it need.
        let behind = Double(min(max(records - 1, 0), QueueCrateView.depthBehind - 1))
        // (and far enough back that the open one doesn't hide the tab).
        let dividerZ = -(max(behind * Self.gap(records: records), 0.2) + 0.07)
        divider = RecordPose(z: dividerZ, tilt: CrateDivider.lean, scale: Self.dividerHeight)
        box = CrateBox(frontZ: 0.88, backZ: dividerZ - 0.09)

        let unit = Self.bounds(camera: CrateCamera(size: 1, center: .zero), box: box, divider: divider)
        let stage = size.height - Self.bottomBar
        /// The pair laid out with this much kept clear above and below.
        func fit(margin: CGFloat) -> (scale: CGFloat, record: CGFloat, text: CGRect, crate: CGRect) {
            let widthAtOne = Self.textWidth + Self.between + unit.width * Self.designSize
            let scale = min((stage - margin * 2) / (unit.height * Self.designSize),
                            (size.width - 68) / widthAtOne, Self.largest / Self.designSize)
            let record = Self.designSize * scale
            let left = (size.width - widthAtOne * scale) / 2
            let crate = CGRect(x: left + (Self.textWidth + Self.between) * scale,
                               y: (stage - unit.height * record) / 2,
                               width: unit.width * record, height: unit.height * record)
            return (scale, record, CGRect(x: left, y: 0, width: Self.textWidth * scale, height: stage), crate)
        }
        var fitted = fit(margin: 26)
        // Reaching up beside the switcher is fine, over it isn't.
        let reach = fitted.crate.minX + Self.tabLeft(divider: divider, bounds: unit) * fitted.record
        if fitted.crate.minY < Self.switcher.height, reach < (size.width + Self.switcher.width) / 2 {
            fitted = fit(margin: Self.switcher.height)
        }
        scale = fitted.scale
        textFrame = fitted.text
        crateFrame = fitted.crate
        camera = CrateCamera(size: fitted.record,
                             center: CGPoint(x: fitted.crate.minX - unit.minX * fitted.record,
                                             y: fitted.crate.minY - unit.minY * fitted.record))
    }

    /// How far apart the records behind the open one stand: as in Up next
    /// when there are many, further when only a few would hide behind it.
    static func gap(records: Int) -> Double {
        max(CrateBin.gapBehind, min(0.1, 0.3 / Double(max(records - 1, 1))))
    }

    /// The front plank's middle, and its slope on screen.
    var plank: (middle: CGPoint, slope: Angle, height: CGFloat) {
        let z = box.frontZ + CrateBox.thickness, y = box.wallHeight / 2
        let a = camera.project(x: -box.halfWidth, y: y, z: z), b = camera.project(x: box.halfWidth, y: y, z: z)
        let top = camera.project(x: 0, y: box.wallHeight, z: z), bottom = camera.project(x: 0, y: 0, z: z)
        return (camera.project(x: 0, y: y, z: z), Angle(radians: atan2(b.y - a.y, b.x - a.x)), bottom.y - top.y)
    }

    private static func bounds(camera: CrateCamera, box: CrateBox, divider: RecordPose) -> CGRect {
        var points: [CGPoint] = []
        for x in [-box.halfWidth, box.halfWidth] {
            points.append(camera.project(x: x, y: 0, z: box.frontZ + CrateBox.thickness))
            points.append(camera.project(x: x, y: box.wallHeight, z: box.frontZ + CrateBox.thickness))
            points.append(camera.project(x: x, y: box.backHeight, z: box.backZ))
        }
        points += card(camera: camera, divider: divider)
        points += camera.quad(RecordPose(tilt: CrateBin.openLean))
        let x = points.map(\.x), y = points.map(\.y)
        return CGRect(x: x.min()!, y: y.min()!, width: x.max()! - x.min()!, height: y.max()! - y.min()!)
    }

    /// The divider's outline: the tab's top, then the shoulders below it.
    private static func card(camera: CrateCamera, divider: RecordPose) -> [CGPoint] {
        let s = camera.size, shoulder = s * dividerTabHeight
        return [camera.project(divider, u: s * dividerTab.0, v: 0), camera.project(divider, u: s * dividerTab.1, v: 0),
                camera.project(divider, u: 0, v: shoulder), camera.project(divider, u: s, v: shoulder)]
    }

    /// The divider's left edge, in record sizes from the crate's.
    private static func tabLeft(divider: RecordPose, bounds: CGRect) -> CGFloat {
        card(camera: CrateCamera(size: 1, center: .zero), divider: divider).map(\.x).min()! - bounds.minX
    }

    /// The divider's outline on screen (tests check what it clears).
    var dividerOutline: [CGPoint] { Self.card(camera: camera, divider: divider) }
}
