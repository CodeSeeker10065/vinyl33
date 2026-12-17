import AppKit
import SwiftUI

/// The mailer over the deck, in the window's own stack of views.
struct MailerLayer: NSViewRepresentable {
    let arrival: GiftArrival

    func makeNSView(context: Context) -> MailerView { MailerView(arrival: arrival) }
    func updateNSView(_ view: MailerView, context: Context) {}
    static func dismantleNSView(_ view: MailerView, coordinator: ()) { view.tearDown() }
}

/// Where everything on the strip is once it's torn some of the way, from the
/// mailer's middle. The tab goes to the left, the whole way across and a
/// little past, and the strip comes off behind it: what's left of it lies to
/// the left of the fold, the opening shows to the right, and what's loose
/// doubles back from the fold to the tab.
struct StripPose {
    /// 0: sealed. 1: right off.
    let torn: CGFloat

    private static let half = MailerCard.side / 2
    static let start = MailerCard.tabCentre.x - half
    /// How far the tab goes: past the left edge by as much as hangs loose then.
    static let travel = start + half + mostLoose
    private static let mostLoose: CGFloat = 110

    /// The tab's middle: as far left as the pointer took it.
    var tab: CGFloat { Self.start - Self.travel * torn }
    /// How much of the loose strip is seen. It stands up more and more, so
    /// it's less than what's come off.
    var loose: CGFloat {
        let least = Self.half - Self.start
        return least + (Self.mostLoose - least) * (1 - (1 - torn) * (1 - torn))
    }
    /// Where it comes off: the strip lies to the left of this.
    var fold: CGFloat { tab + loose }
    /// It bends round rather than folds flat.
    var bend: CGFloat { 7 * min(torn * 8, 1) }
    /// How much nearer the tab is than the mailer.
    var near: CGFloat { 1 + 0.16 * (1 - (1 - torn) * (1 - torn)) }
    /// A hand goes up a little as it pulls.
    var rise: CGFloat { -12 * (1 - (1 - torn) * (1 - torn)) }
    var tilt: CGFloat { 5 * min(torn * 5, 1) }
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
    private let loose = CALayer(), shade = CALayer()
    private let disc = CALayer(), cover = CALayer(), note = CALayer()
    /// What's left of the strip: it comes off from the right.
    private let stripLeft = CALayer()
    /// What's in the hand: the tab, the strip that's come off with it, and
    /// its shadow.
    private let inHand = CALayer()

    private var task: Task<Void, Never>?
    private var drawnAt: CGFloat = 0
    private var hasCome = false
    /// Where the pointer took hold of the tab, how far it's gone (nil: it's
    /// only a click so far), and how far the strip's torn.
    private var grip: CGPoint?
    private var dragged: CGFloat?
    private(set) var torn: CGFloat = 0
    private weak var hadKeys: NSResponder?

    enum Place {
        static let design = CGSize(width: 1280, height: 720)
        static let mailer = CGPoint(x: 640, y: 344)
        static let sleeve: CGFloat = 410, disc: CGFloat = 392
        /// Down in the parcel: the opening shows its white inside.
        static let sleeveIn = CGPoint(x: 640, y: 384)
        static let sleeveOut = (at: CGPoint(x: 325, y: 345), tilt: -2.0)
        static let discOut = (x: CGFloat(196), turn: 24.0)
        static let noteIn = (at: CGPoint(x: 741, y: 276), tilt: -6.0)
        static let noteOut = (at: CGPoint(x: 1001, y: 245), tilt: 2.0)
        /// Let go past this much of the way, it's torn right off.
        static let enough: CGFloat = 1 / 3
        /// The middle of the strip's left end: the last of it to come off.
        static let stripEnd = CGPoint(x: -MailerCard.side / 2, y: MailerCard.strip.top + MailerCard.strip.height / 2 - MailerCard.side / 2)
        /// The strip and its tab, falling away from there.
        static let fallen = (at: CGPoint(x: stripEnd.x - 60, y: stripEnd.y + 430), tilt: -62.0)
        /// The flap, lifted off: its right end, free first, goes up first.
        static let flapOff = (at: CGPoint(x: stripEnd.x - 14, y: stripEnd.y - 58), tilt: -8.0)
    }

    @MainActor private enum Ease {
        /// Off gently, and a long settle.
        static let calm = CAMediaTimingFunction(controlPoints: 0.45, 0.05, 0.2, 1)
        /// A strip coming off: nearly even.
        static let even = CAMediaTimingFunction(controlPoints: 0.4, 0.1, 0.55, 0.95)
        static let fade = CAMediaTimingFunction(name: .easeInEaseOut)
        /// Let go of.
        static let drop = CAMediaTimingFunction(controlPoints: 0.5, 0, 0.85, 0.6)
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
        for layer in [disc, cover] { sleeve.addSublayer(layer) }
        for layer in [front, flap, strip, inHand] { before.addSublayer(layer) }
        for layer in [shade, loose, tab] { inHand.addSublayer(layer) }
        stripLeft.backgroundColor = .black
        strip.mask = stripLeft
        loose.anchorPoint = CGPoint(x: 1, y: 0.5) // its fold
        flap.anchorPoint = CGPoint(x: 0, y: (MailerCard.strip.top + MailerCard.strip.height / 2) / MailerCard.side)
        for layer in [flap, inHand] { layer.position = Place.stripEnd }
        for layer in [behind, before] { layer.position = Place.mailer }
        sleeve.position = Place.sleeveIn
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
        guard let gift = arrival.gift, abs(sharp - drawnAt) > 0.01 else { return }
        let card = gift.card, face = GiftFace(card: card, songs: gift.songs.count)
        drawnAt = sharp
        Self.quietly {
            picture(MailerCard(piece: .back, card: card).shadow(color: .black.opacity(0.7), radius: 25, y: 24), in: back, room: 90)
            picture(MailerCard(piece: .front, card: card), in: front)
            picture(MailerCard(piece: .flap, card: card), in: flap)
            picture(MailerCard(piece: .strip, card: card), in: strip)
            picture(MailerCard.Tab(), in: tab, room: 16)
            picture(LooseStrip(), in: loose)
            picture(Capsule().fill(.black.opacity(0.5)).frame(width: LooseStrip.size.width, height: 26).blur(radius: 7), in: shade, room: 22)
            picture(RecordDiscFace(title: "", artist: "", diameter: Place.disc, written: face)
                .shadow(color: .black.opacity(0.4), radius: 8, x: 3, y: 5), in: disc, room: 30)
            picture(GiftSleeve(face: face, size: Place.sleeve).shadow(color: .black.opacity(0.6), radius: 15, y: 14), in: cover, room: 60)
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
        if !arrival.reduceMotion { Self.quietly { sleeve.opacity = 1 } } // (in the mailer: seen once it's torn)
        arrival.landed()
        window?.invalidateCursorRects(for: self)
    }

    /// One thing that changes as the strip comes off.
    private struct Part {
        let layer: CALayer
        let key: String
        let value: (StripPose) -> Any
    }

    private var parts: [Part] {
        let end = Place.stripEnd.x
        return [
            Part(layer: stripLeft, key: "position.x") { [strip] in strip.bounds.midX + $0.fold - strip.bounds.width / 2 },
            Part(layer: tab, key: "position") { CGPoint(x: $0.tab - end, y: $0.rise) },
            Part(layer: tab, key: "transform") {
                CATransform3DRotate(CATransform3DMakeScale($0.near, $0.near, 1), $0.tilt * .pi / 180, 0, 0, 1)
            },
            Part(layer: loose, key: "position.x") { $0.fold + $0.bend - end },
            Part(layer: loose, key: "transform") { pose in
                // From the fold to the tab, taller towards it: it's nearer.
                let seen = pose.loose + pose.bend, width = LooseStrip.size.width, far = 1 / pose.near
                var shape = CATransform3DMakeScale(seen * far / width, 1, 1)
                shape.m12 = -pose.rise * far / width
                shape.m14 = (1 - far) / width
                return shape
            },
            Part(layer: shade, key: "position") { CGPoint(x: ($0.tab + $0.fold) / 2 + 4 - end, y: 12 * min($0.torn * 4, 1)) },
            Part(layer: shade, key: "transform") { CATransform3DMakeScale(($0.loose + $0.bend) / LooseStrip.size.width, 1, 1) },
            Part(layer: shade, key: "opacity") { Float(min($0.torn * 10, 1)) },
            Part(layer: loose, key: "opacity") { Float(min($0.torn * 60, 1)) }, // (under the tab until then)
        ]
    }

    /// The strip and its tab, torn as far as `torn`, at once (the pointer
    /// has it).
    private func placeStrip() {
        let pose = StripPose(torn: torn)
        Self.quietly {
            for part in parts {
                part.layer.removeAnimation(forKey: part.key)
                part.layer.setValue(part.value(pose), forKeyPath: part.key)
            }
        }
    }

    /// From as far as it's torn now, every part keeping to the others.
    private func tear(to share: CGFloat, for length: Double) {
        let from = torn, steps = 48
        torn = share
        placeStrip()
        guard length > 0 else { return }
        let now = CACurrentMediaTime()
        for part in parts {
            let move = CAKeyframeAnimation(keyPath: part.key)
            move.values = (0...steps).map { part.value(StripPose(torn: from + (share - from) * CGFloat($0) / CGFloat(steps))) }
            move.duration = length
            move.beginTime = part.layer.convertTime(now, from: nil)
            move.fillMode = .backwards
            move.timingFunction = Ease.even
            part.layer.add(move, forKey: part.key)
        }
    }

    /// The strip comes off to the left and drops away there; the flap above
    /// it, let go from the right, lifts off; the mailer sinks away from the
    /// record; the record slides over, its vinyl part way out, and the note
    /// is beside it.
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
        let off = Pace.tear * Double(1 - torn)
        tear(to: 1, for: off)
        move(inHand, "position", to: Place.fallen.at, after: off, for: Pace.fall, Ease.drop)
        move(inHand, Self.tilt, to: radians(Place.fallen.tilt), after: off, for: Pace.fall, Ease.drop)
        move(inHand, "opacity", to: Float(0), after: off + Pace.fall * 0.5, for: Pace.fall * 0.5, Ease.fade)

        let free = off * 0.8 // (only its left end is still held)
        move(flap, Self.tilt, to: radians(Place.flapOff.tilt), after: free, for: off - free + Pace.fall)
        move(flap, "position", to: Place.flapOff.at, after: off, for: Pace.fall)
        move(flap, "opacity", to: Float(0), after: off + Pace.fall * 0.4, for: Pace.fall * 0.6, Ease.fade)

        let sinks = off + Pace.lift
        let gone = CGPoint(x: Place.mailer.x, y: Place.design.height + spare + MailerCard.side * 0.62)
        for group in [behind, before] { move(group, "position", to: gone, after: sinks, for: Pace.out) }
        spread(after: sinks + Pace.spread, for: Pace.out)
        after(sinks + Pace.spread + Pace.out * 0.8) { [weak self] in self?.isOut() }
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
        (grip, dragged) = (designed(point), nil)
    }

    /// The tab follows the pointer to the left, the strip coming off behind it.
    func pull(to point: CGPoint) {
        guard let grip, arrival.stage == .sealed else { return }
        let gone = grip.x - designed(point).x
        guard dragged != nil || abs(gone) > 4 else { return } // (a click isn't always quite still)
        let share = min(max(gone / StripPose.travel, 0), 1)
        dragged = share
        guard !arrival.reduceMotion else { return }
        torn = share
        placeStrip()
    }

    /// A click, or pulled far enough: it opens. Otherwise the strip lies
    /// back down.
    func letGo() {
        guard grip != nil else { return }
        let share = dragged
        (grip, dragged) = (nil, nil)
        if share.map({ $0 > Place.enough }) ?? true { arrival.pull() } else if torn > 0 { tear(to: 0, for: 0.5) }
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
