import AppKit
import SwiftUI

/// The mailer over the deck, in the window's own stack of views.
struct MailerLayer: NSViewRepresentable {
    let arrival: GiftArrival

    func makeNSView(context: Context) -> MailerView { MailerView(arrival: arrival) }
    func updateNSView(_ view: MailerView, context: Context) {}
    static func dismantleNSView(_ view: MailerView, coordinator: ()) { view.tearDown() }
}

/// A record arriving in the post: the mailer lands on the dimmed deck, its
/// red tab is pulled, and the record and the note come out. Each piece is
/// drawn once into a picture; from then on Core Animation only moves and
/// fades those, so the deck under it keeps its frames, and nothing runs
/// while it lies there.
final class MailerView: NSView {
    private let arrival: GiftArrival
    private let host = FromTheTop()
    /// Everything there is of it.
    let root = CALayer()
    private let dim = CALayer()
    /// Laid out as the design is, 1280 × 720, and scaled to the window.
    private let stage = CALayer()
    // What moves as one. Each is a point, its pieces round it.
    /// The back of the mailer, and its front: the record lies between them.
    private let behind = CALayer(), before = CALayer()
    private let sleeve = CALayer()
    // The pictures.
    private let back = CALayer(), front = CALayer(), flap = CALayer(), strip = CALayer(), tab = CALayer()
    private let inside = CALayer(), disc = CALayer(), cover = CALayer(), note = CALayer()
    /// What's left of the strip: it comes off from the left.
    private let stripLeft = CALayer()

    private var task: Task<Void, Never>?
    private var drawnAt: CGFloat = 0
    private var hasCome = false
    /// Where the pointer took hold of the tab, and how far it's torn.
    private var grip: CGPoint?
    private(set) var torn: CGFloat = 0
    private weak var hadKeys: NSResponder?

    enum Place {
        static let design = CGSize(width: 1280, height: 720)
        static let mailer = CGPoint(x: 640, y: 344)
        static let sleeve: CGFloat = 410, disc: CGFloat = 392
        static let sleeveOut = (at: CGPoint(x: 325, y: 345), tilt: -2.0)
        static let discOut = (x: CGFloat(196), turn: 24.0)
        static let noteIn = (at: CGPoint(x: 741, y: 276), tilt: -6.0)
        static let noteOut = (at: CGPoint(x: 1001, y: 236), tilt: 2.0)
        /// How far the tab comes with the strip.
        static let pull = (x: CGFloat(118), turn: 16.0)
        /// Dragged this far, the strip is right off.
        static let reach: CGFloat = 210
        /// The flap, lifted off.
        static let flapOff = (at: CGPoint(x: -26, y: -74), tilt: -7.0)
    }

    @MainActor private enum Ease {
        /// Off gently, and a long settle.
        static let calm = CAMediaTimingFunction(controlPoints: 0.45, 0.05, 0.2, 1)
        /// A strip coming off: nearly even.
        static let even = CAMediaTimingFunction(controlPoints: 0.4, 0.1, 0.55, 0.95)
        static let fade = CAMediaTimingFunction(name: .easeInEaseOut)
    }

    init(arrival: GiftArrival) {
        self.arrival = arrival
        super.init(frame: .zero)
        wantsLayer = true
        host.layer = root // its own layers: AppKit leaves them be
        host.wantsLayer = true
        addSubview(host)
        dim.backgroundColor = CGColor(srgbRed: 0.043, green: 0.02, blue: 0.016, alpha: 1)
        stage.bounds = CGRect(origin: .zero, size: Place.design)
        for layer in [dim, stage] { root.addSublayer(layer) }
        for layer in [behind, sleeve, note, before] { stage.addSublayer(layer) }
        behind.addSublayer(back)
        for layer in [inside, disc, cover] { sleeve.addSublayer(layer) }
        for layer in [front, flap, strip, tab] { before.addSublayer(layer) }
        stripLeft.backgroundColor = .black
        strip.mask = stripLeft
        tab.position = CGPoint(x: MailerCard.tabCentre.x - MailerCard.side / 2, y: MailerCard.tabCentre.y - MailerCard.side / 2)
        for layer in [behind, before, sleeve] { layer.position = Place.mailer }
        (dim.opacity, sleeve.opacity, note.opacity) = (0, 0, 0)
        arrival.onPull = { [weak self] in self?.open() }
        arrival.onLeave = { [weak self] in self?.leave() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Counts from the top left, as SwiftUI does (and so do its layers).
    private final class FromTheTop: NSView {
        override var isFlipped: Bool { true }
    }

    override var isFlipped: Bool { true }

    /// Nothing left of it: no animation, no picture, no task.
    func tearDown() {
        task?.cancel()
        task = nil
        func clear(_ layer: CALayer) {
            for layer in layer.sublayers ?? [] { clear(layer) }
            layer.removeAllAnimations()
            layer.contents = nil
            layer.removeFromSuperlayer()
        }
        for layer in root.sublayers ?? [] { clear(layer) }
        (arrival.onPull, arrival.onLeave) = ({}, {})
        giveKeysBack()
    }

    // MARK: Laying out, and drawing

    override func layout() {
        super.layout()
        guard bounds.width > 1, bounds.height > 1 else { return }
        host.frame = bounds
        Self.quietly {
            dim.frame = bounds
            stage.position = CGPoint(x: bounds.midX, y: bounds.midY)
            stage.transform = CATransform3DMakeScale(scale, scale, 1)
        }
        if !inLiveResize || drawnAt == 0 { draw() }
        if !hasCome {
            hasCome = true
            comeIn()
        }
        window?.invalidateCursorRects(for: self)
    }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        draw()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        if drawnAt > 0 { draw() }
    }

    /// The design's size to the window's.
    private var scale: CGFloat { min(bounds.width / Place.design.width, bounds.height / Place.design.height) }
    /// Above and below the design in the window, in the design's measure.
    private var spare: CGFloat { max((bounds.height / scale - Place.design.height) / 2, 0) }

    /// Every piece into a picture, sharp at this window's size.
    private func draw() {
        let sharp = scale * (window?.backingScaleFactor ?? 2)
        guard let card = arrival.gift?.card, abs(sharp - drawnAt) > 0.01 else { return }
        drawnAt = sharp
        Self.quietly {
            picture(MailerCard(piece: .back, card: card).shadow(color: .black.opacity(0.7), radius: 25, y: 24), in: back, room: 90)
            picture(MailerCard(piece: .front, card: card), in: front)
            picture(MailerCard(piece: .flap, card: card), in: flap)
            picture(MailerCard(piece: .strip, card: card), in: strip)
            picture(MailerCard.Tab(), in: tab, room: 16)
            picture(WhiteSleeveInside(size: Place.sleeve).shadow(color: .black.opacity(0.62), radius: 16, y: 17), in: inside, room: 60)
            picture(RecordDiscFace(title: "", artist: "", diameter: Place.disc, written: card)
                .shadow(color: .black.opacity(0.4), radius: 8, x: 3, y: 5), in: disc, room: 30)
            picture(WhiteSleeve(card: card, size: Place.sleeve, inside: false), in: cover)
            picture(GiftNotePaper(card: card), in: note, room: 50)
            stripLeft.bounds = strip.bounds
            placeStrip()
        }
    }

    /// `view`, with `room` round it for its shadow.
    private func picture(_ view: some View, in layer: CALayer, room: CGFloat = 0) {
        let renderer = ImageRenderer(content: view.padding(room).environment(\.colorScheme, .dark))
        renderer.scale = drawnAt
        guard let picture = renderer.cgImage else { return }
        layer.contents = picture
        layer.contentsScale = drawnAt
        layer.bounds = CGRect(x: 0, y: 0, width: CGFloat(picture.width) / drawnAt, height: CGFloat(picture.height) / drawnAt)
        layer.allowsEdgeAntialiasing = true // (some lie a little askew)
    }

    private static func quietly(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    // MARK: Moving

    /// To its new place: from wherever it is now, `delay` from now. With no
    /// length it's simply there.
    private func move(_ layer: CALayer, _ key: String, from start: Any? = nil, to value: Any, after delay: Double = 0, for length: Double = 0,
                      _ ease: CAMediaTimingFunction = Ease.calm) {
        let now = start ?? layer.presentation()?.value(forKeyPath: key) ?? layer.value(forKeyPath: key)
        Self.quietly { layer.setValue(value, forKeyPath: key) }
        guard length > 0, let now else { layer.removeAnimation(forKey: key); return }
        let move = CABasicAnimation(keyPath: key)
        move.fromValue = now
        move.toValue = value
        move.duration = length
        move.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
        move.fillMode = .backwards
        move.timingFunction = ease
        layer.add(move, forKey: key)
    }

    private static let tilt = "transform.rotation.z"
    private func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }

    private func after(_ length: Double, _ then: @escaping @MainActor () -> Void) {
        task?.cancel()
        task = Task {
            try? await Task.sleep(for: .seconds(length))
            guard !Task.isCancelled else { return }
            then()
        }
    }

    /// Down onto the deck it comes, or (Reduce Motion) up it fades.
    private func comeIn() {
        guard arrival.stage == .landing else { return }
        takeKeys()
        typealias Pace = GiftArrival.Pace
        if arrival.reduceMotion {
            move(dim, "opacity", to: Float(0.79), for: Pace.fade, Ease.fade)
            for group in [behind, before] { move(group, "opacity", from: Float(0), to: Float(1), for: Pace.fade, Ease.fade) }
            after(Pace.fade) { [weak self] in self?.settled() }
            return
        }
        move(dim, "opacity", to: Float(0.79), for: Pace.dim, Ease.fade)
        for group in [behind, before] {
            move(group, "position", from: CGPoint(x: Place.mailer.x, y: -MailerCard.side * 0.6 - spare), to: Place.mailer,
                 after: 0.15, for: Pace.land)
            move(group, Self.tilt, from: radians(-5), to: 0.0, after: 0.15, for: Pace.land)
        }
        after(0.15 + Pace.land) { [weak self] in self?.settled() }
    }

    private func settled() {
        task = nil
        arrival.landed()
        window?.invalidateCursorRects(for: self)
    }

    /// The strip and its tab, torn as far as `torn`, at once (the pointer
    /// has it).
    private func placeStrip() {
        Self.quietly {
            for layer in [strip, stripLeft, tab] { layer.removeAllAnimations() }
            strip.position.x = Place.pull.x * torn
            stripLeft.position = CGPoint(x: strip.bounds.midX + strip.bounds.width * 1.04 * torn, y: strip.bounds.midY)
            tab.position.x = MailerCard.tabCentre.x - MailerCard.side / 2 + Place.pull.x * torn
            tab.setValue(radians(Place.pull.turn * torn), forKeyPath: Self.tilt)
            tab.opacity = 1
        }
    }

    private func tear(to share: CGFloat, for length: Double) {
        torn = share
        move(strip, "position.x", to: Place.pull.x * share, for: length, Ease.even)
        move(stripLeft, "position.x", to: strip.bounds.midX + strip.bounds.width * 1.04 * share, for: length, Ease.even)
        move(tab, "position.x", to: MailerCard.tabCentre.x - MailerCard.side / 2 + Place.pull.x * share, for: length, Ease.even)
        move(tab, Self.tilt, to: radians(Place.pull.turn * share), for: length, Ease.even)
    }

    /// The strip comes off and the top with it; the mailer sinks away from
    /// the record; the record slides over, its vinyl part way out, and the
    /// note is beside it.
    private func open() {
        typealias Pace = GiftArrival.Pace
        window?.invalidateCursorRects(for: self)
        if arrival.reduceMotion {
            for layer in [behind, before] { move(layer, "opacity", to: Float(0), for: Pace.fade, Ease.fade) }
            spread(after: 0, for: 0)
            for layer in [sleeve, note] { move(layer, "opacity", to: Float(1), for: Pace.fade, Ease.fade) }
            after(Pace.fade) { [weak self] in self?.isOut() }
            return
        }
        // What the pointer tore already needn't be torn again.
        let left = Double(1 - torn)
        let strip = Pace.tear * 0.8 * left, tear = Pace.tear * (0.45 + 0.55 * left)
        self.tear(to: 1, for: max(strip, 0.2))
        move(tab, "opacity", to: Float(0), after: strip * 0.72, for: max(strip * 0.28, 0.2), Ease.fade)
        Self.quietly { sleeve.opacity = 1 } // (still hidden, in the mailer)
        let lift = Pace.tear * 0.45
        move(flap, "position", to: Place.flapOff.at, after: tear - lift, for: lift + 0.3)
        move(flap, Self.tilt, to: radians(Place.flapOff.tilt), after: tear - lift, for: lift + 0.3)
        move(flap, "opacity", to: Float(0), after: tear - lift * 0.6, for: lift * 0.6 + 0.3, Ease.fade)

        let gone = CGPoint(x: Place.mailer.x, y: Place.design.height + spare + MailerCard.side * 0.62)
        for group in [behind, before] { move(group, "position", to: gone, after: tear, for: Pace.out) }
        spread(after: tear + Pace.spread, for: Pace.out)
        after(tear + Pace.spread + Pace.out * 0.8) { [weak self] in self?.isOut() }
    }

    private func spread(after delay: Double, for length: Double) {
        move(sleeve, "position", to: Place.sleeveOut.at, after: delay, for: length)
        move(sleeve, Self.tilt, to: radians(Place.sleeveOut.tilt), after: delay, for: length)
        move(disc, "position.x", to: Place.discOut.x, after: delay, for: length)
        move(disc, Self.tilt, to: radians(Place.discOut.turn), after: delay, for: length)
        move(note, "position", from: Place.noteIn.at, to: Place.noteOut.at, after: delay, for: length)
        move(note, Self.tilt, from: radians(Place.noteIn.tilt), to: radians(Place.noteOut.tilt), after: delay, for: length)
        guard length > 0 else { return }
        move(note, "opacity", from: Float(0), to: Float(1), after: delay, for: length * 0.5, Ease.fade)
    }

    private func isOut() {
        task = nil
        arrival.opened()
        NSAccessibility.post(element: self, notification: .layoutChanged)
    }

    /// All of it fades, back to the deck.
    private func leave() {
        task?.cancel()
        task = nil
        move(root, "opacity", to: Float(0), for: arrival.reduceMotion ? GiftArrival.Pace.fade : GiftArrival.Pace.leave * 0.9, Ease.fade)
        giveKeysBack()
        window?.invalidateCursorRects(for: self)
    }

    // MARK: The pointer

    /// Takes every click on the deck under it, until it leaves.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard arrival.stage != .leaving, bounds.contains(convert(point, from: superview)) else { return nil }
        return self
    }

    /// In the design's measure.
    private func designed(_ point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x - bounds.midX) / scale + Place.design.width / 2,
                y: (point.y - bounds.midY) / scale + Place.design.height / 2)
    }

    /// The mailer with its tab, in this view.
    var mailerFrame: CGRect {
        let side = MailerCard.side * scale
        return CGRect(x: bounds.midX - side / 2, y: bounds.midY + (Place.mailer.y - Place.design.height / 2) * scale - side / 2,
                      width: side + 20 * scale, height: side)
    }

    override func mouseDown(with event: NSEvent) { take(convert(event.locationInWindow, from: nil)) }
    override func mouseDragged(with event: NSEvent) { pull(to: convert(event.locationInWindow, from: nil)) }
    override func mouseUp(with event: NSEvent) { letGo() }

    func take(_ point: CGPoint) {
        guard arrival.stage == .sealed, mailerFrame.contains(point) else { return }
        grip = designed(point)
    }

    /// The strip follows the pointer.
    func pull(to point: CGPoint) {
        guard let grip, arrival.stage == .sealed, !arrival.reduceMotion else { return }
        torn = min(max((designed(point).x - grip.x) / Place.reach, 0), 1)
        placeStrip()
    }

    /// A click, or pulled far enough: it opens. Otherwise the strip lies
    /// back down.
    func letGo() {
        guard grip != nil else { return }
        grip = nil
        if torn == 0 || torn > 0.3 { arrival.pull() } else { tear(to: 0, for: 0.4) }
    }

    override func rightMouseDown(with event: NSEvent) {}
    override func otherMouseDown(with event: NSEvent) {}
    override func scrollWheel(with event: NSEvent) {}
    override func magnify(with event: NSEvent) {}
    override func swipe(with event: NSEvent) {}
    override var mouseDownCanMoveWindow: Bool { false }
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) {} // no beep for a stray one

    override func resetCursorRects() {
        guard arrival.stage != .leaving else { return }
        addCursorRect(bounds, cursor: .arrow)
        if arrival.stage == .sealed { addCursorRect(mailerFrame.intersection(bounds), cursor: .pointingHand) }
    }

    /// The keys come here meanwhile, not to the search field or the web player.
    private func takeKeys() {
        guard let window, window.firstResponder !== self else { return }
        hadKeys = window.firstResponder
        window.makeFirstResponder(self)
    }

    private func giveKeysBack() {
        guard let window, window.firstResponder === self else { return }
        // A field's text was being edited by the window's shared editor.
        let before = (hadKeys as? NSTextView)?.delegate as? NSResponder ?? hadKeys
        window.makeFirstResponder(before)
        hadKeys = nil
    }

    // MARK: VoiceOver

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { arrival.stage == .open ? .group : .button }
    override func accessibilityLabel() -> String? {
        guard let card = arrival.gift?.card else { return nil }
        let sender = card.from.isEmpty ? "" : " from \(card.from)"
        guard arrival.stage == .open else { return "A record\(sender), in the post. Open it" }
        return "A record\(sender): \(card.label). \(card.note)"
    }
    override func accessibilityPerformPress() -> Bool {
        guard arrival.stage == .sealed else { return false }
        arrival.pull()
        return true
    }
}
