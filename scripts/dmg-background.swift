// Draws the disk image window's background: kraft card like the crate's
// divider cards, three numbered steps over the three icons build-app.sh lays
// out (the app, Applications, the Security Settings shortcut) and an arrow
// from the app to Applications. Writes <out>.png and <out>@2x.png.
//   swift scripts/dmg-background.swift build/dmg-background
import AppKit

let size = NSSize(width: 640, height: 400)
/// Icon centres build-app.sh places the items at (Finder's coordinates, top-left origin).
let columns: [CGFloat] = [120, 320, 520]
let iconY: CGFloat = 230

let kraft = NSColor(srgbRed: 0.72, green: 0.57, blue: 0.38, alpha: 1)
let ink = NSColor(srgbRed: 0.17, green: 0.11, blue: 0.06, alpha: 1)

func font(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    return base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
}

func draw() {
    // Flipped drawing would flip the text too, so work bottom-up: y = height - finderY.
    let top = { (y: CGFloat) in size.height - y }
    kraft.setFill()
    NSRect(origin: .zero, size: size).fill()

    // A record's grooves peeking in at the bottom right corner.
    ink.withAlphaComponent(0.07).setStroke()
    for r in stride(from: 70.0, through: 260.0, by: 9.0) {
        let ring = NSBezierPath(ovalIn: NSRect(x: 600 - r, y: -60 - r, width: r * 2, height: r * 2))
        ring.lineWidth = 1
        ring.stroke()
    }

    let title = NSAttributedString(string: "Install Vinyl 33⅓", attributes: [
        .font: font(22, .bold), .foregroundColor: ink])
    title.draw(at: NSPoint(x: (size.width - title.size().width) / 2, y: top(52)))

    let steps = ["Drag Vinyl 33⅓\nonto Applications",
                 "Then open it\nfrom Applications",
                 "Blocked? Open this,\nthen click Open Anyway"]
    let centred = NSMutableParagraphStyle()
    centred.alignment = .center
    for (i, (x, text)) in zip(columns, steps).enumerated() {
        let badge = NSRect(x: x - 13, y: top(98), width: 26, height: 26)
        ink.setFill()
        NSBezierPath(ovalIn: badge).fill()
        let number = NSAttributedString(string: "\(i + 1)", attributes: [
            .font: font(15, .bold), .foregroundColor: kraft])
        number.draw(at: NSPoint(x: x - number.size().width / 2,
                                y: badge.midY - number.size().height / 2))
        let line = NSAttributedString(string: text, attributes: [
            .font: font(13, .medium), .foregroundColor: ink, .paragraphStyle: centred])
        line.draw(in: NSRect(x: x - 95, y: top(150), width: 190, height: 40))
    }

    // Arrow: the app → Applications.
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: columns[0] + 66, y: top(iconY)))
    arrow.line(to: NSPoint(x: columns[1] - 66, y: top(iconY)))
    arrow.move(to: NSPoint(x: columns[1] - 78, y: top(iconY) + 10))
    arrow.line(to: NSPoint(x: columns[1] - 66, y: top(iconY)))
    arrow.line(to: NSPoint(x: columns[1] - 78, y: top(iconY) - 10))
    arrow.lineWidth = 3.5
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    ink.withAlphaComponent(0.75).setStroke()
    arrow.stroke()

    let note = NSAttributedString(
        string: "Vinyl 33⅓ isn't notarized by Apple, so macOS asks once before it first opens.",
        attributes: [.font: font(11, .regular), .foregroundColor: ink.withAlphaComponent(0.75)])
    note.draw(at: NSPoint(x: (size.width - note.size().width) / 2, y: top(372)))
}

func write(scale: CGFloat, to path: String) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                               pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    draw()
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let out = CommandLine.arguments.dropFirst().first ?? "dmg-background"
write(scale: 1, to: out + ".png")
write(scale: 2, to: out + "@2x.png")
