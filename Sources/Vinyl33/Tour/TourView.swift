import AppKit
import SwiftUI

/// The tour over the deck, in the window's own stack of views.
struct TourLayer: NSViewRepresentable {
    let tour: WelcomeTour

    func makeNSView(context: Context) -> TourView { TourView(tour: tour) }
    func updateNSView(_ view: TourView, context: Context) {}
    static func dismantleNSView(_ view: TourView, coordinator: ()) { view.tearDown() }
}

/// The dimmed deck, the light round one control and the note beside it.
/// Everything that moves here is Core Animation's (opacities, paths and
/// shadow paths): once a stop has settled, no code of ours and no SwiftUI
/// runs until the next one.
final class TourView: NSView, TourStage {
    private weak var tour: WelcomeTour?
    private let light = TourLight()
    private let lightView = FromTheTop()
    /// Carries the note and its fades.
    private let noteView = FromTheTop()
    private var note: NSHostingView<TourNoteView>?
    /// What the note says now.
    var shown: TourNoteView? { note?.rootView }
    /// The paper, in this view.
    private(set) var paper = CGRect.zero
    /// The note takes clicks (not while one goes and the next comes: a
    /// double click on Next is one step).
    private(set) var isNoteUp = false
    private var noteTask: Task<Void, Never>?
    private weak var hadKeys: NSResponder?

    init(tour: WelcomeTour) {
        self.tour = tour
        super.init(frame: .zero)
        wantsLayer = true
        lightView.layer = light.root // its own layers: AppKit leaves them be
        lightView.wantsLayer = true
        noteView.wantsLayer = true
        noteView.isHidden = true
        addSubview(lightView)
        addSubview(noteView)
        tour.stage = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Counts from the top left, as SwiftUI does (and so do its layers).
    private final class FromTheTop: NSView {
        override var isFlipped: Bool { true }
    }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        guard lightView.frame != bounds else { return }
        lightView.frame = bounds
        light.size = bounds.size
        tour?.size = bounds.size
        refreshed()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        if let scale = window?.backingScaleFactor { light.scale = scale }
    }

    /// Nothing left of it: no animation, no layer, no task.
    func tearDown() {
        noteTask?.cancel()
        noteTask = nil
        note?.removeFromSuperview()
        note = nil
        noteView.layer?.removeAllAnimations()
        light.tearDown()
        giveKeysBack()
        if tour?.stage === self { tour?.stage = nil }
    }

    // MARK: From stop to stop

    func moved(from was: TourStop?) {
        guard let tour, let stop = tour.stop else { return }
        if was == nil { takeKeys() }
        let still = tour.reduceMotion
        let glides = !still && was != nil && was != .wall && stop != .wall
        light.breathes = !still
        light.go(to: tour.spot, glide: glides ? WelcomeTour.Pace.glide : 0)
        turnNote(leaving: was != nil && !still,
                 delay: still ? 0 : glides ? WelcomeTour.Pace.noteDelay : WelcomeTour.Pace.noteDelayStill)
        window?.invalidateCursorRects(for: self)
    }

    func refreshed() {
        guard let tour, tour.stop != nil else { return }
        light.follow(tour.spot)
        if isNoteUp { writeNote() }
        window?.invalidateCursorRects(for: self)
    }

    func ended() {
        isNoteUp = false
        noteTask?.cancel()
        noteTask = nil
        fadeNote(out: true, for: 0.25)
        light.goOut()
        giveKeysBack()
        window?.invalidateCursorRects(for: self)
    }

    // MARK: The note

    /// The old note goes, the new one comes in beside the next control.
    private func turnNote(leaving: Bool, delay: Double) {
        isNoteUp = false
        noteTask?.cancel()
        if leaving { fadeNote(out: true, for: WelcomeTour.Pace.noteLeaves) }
        noteTask = Task { [weak self] in
            if leaving {
                try? await Task.sleep(for: .seconds(WelcomeTour.Pace.noteLeaves))
                guard !Task.isCancelled else { return }
            }
            self?.writeNote()
            self?.noteView.isHidden = false
            let wait = max(delay - (leaving ? WelcomeTour.Pace.noteLeaves : 0), 0)
            self?.fadeNote(out: false, for: WelcomeTour.Pace.noteFade, after: wait)
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled else { return }
            self?.isNoteUp = true
            self?.noteTask = nil
            self?.refreshed() // the control may have moved meanwhile
        }
    }

    private func fadeNote(out: Bool, for length: Double, after delay: Double = 0) {
        guard let layer = noteView.layer else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = out ? layer.presentation()?.opacity ?? 1 : 0
        fade.toValue = out ? 0 : 1
        fade.duration = length
        fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        fade.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
        // Held at 0 before it starts; out, until the next one comes in.
        fade.fillMode = out ? .forwards : .backwards
        fade.isRemovedOnCompletion = !out
        layer.add(fade, forKey: "note")
    }

    private func writeNote() {
        guard let tour, let stop = tour.stop else { return }
        let view = TourNoteView(stop: stop, count: tour.count, isLast: tour.isLast,
                                next: { [weak tour] in tour?.next() }, skip: { [weak tour] in tour?.end() })
        let host: NSHostingView<TourNoteView>
        if let note {
            note.rootView = view
            host = note
        } else {
            host = NSHostingView(rootView: view)
            host.safeAreaRegions = [] // not pushed down by the title bar
            host.sizingOptions = [.intrinsicContentSize]
            noteView.addSubview(host)
            note = host
        }
        let size = host.fittingSize
        let room = TourNoteView.room
        let paperSize = CGSize(width: size.width - room * 2, height: size.height - room * 2)
        let place = tour.spot.map {
            TourNotePlace.frame(of: paperSize, beside: $0.box, side: stop.side, in: bounds.size)
        } ?? TourNotePlace.onWall(paperSize, in: bounds.size)
        paper = CGRect(x: place.minX.rounded(), y: place.minY.rounded(), width: place.width, height: place.height)
        noteView.frame = paper.insetBy(dx: -room, dy: -room)
        host.frame = noteView.bounds
    }

    // MARK: Clicks and keys

    /// Takes every click on the deck under it (until it's over), but the
    /// note's own.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let tour, tour.isOn else { return nil }
        let here = convert(point, from: superview)
        guard bounds.contains(here) else { return nil }
        if isNoteUp, paper.contains(here), let note {
            return note.hitTest(noteView.convert(here, from: self)) ?? self
        }
        return self
    }

    /// The lit control goes on to the next stop; the dimmed deck does nothing.
    override func mouseDown(with event: NSEvent) { clicked(convert(event.locationInWindow, from: nil)) }

    func clicked(_ point: CGPoint) {
        guard let tour, let spot = tour.spot, spot.contains(point, margin: 5), !paper.contains(point) else { return }
        tour.next()
    }

    override func rightMouseDown(with event: NSEvent) {}
    override func otherMouseDown(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) {}
    override func scrollWheel(with event: NSEvent) {}
    override func magnify(with event: NSEvent) {}
    override func swipe(with event: NSEvent) {}
    override var mouseDownCanMoveWindow: Bool { false }
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) {} // no beep for a stray one

    override func resetCursorRects() {
        guard let tour, tour.isOn else { return }
        // The deck's own pointers (the heart's hand) don't show through.
        addCursorRect(bounds, cursor: .arrow)
        if let box = tour.spot?.box { addCursorRect(box.intersection(bounds), cursor: .pointingHand) }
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
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { "Welcome tour" }
    /// The deck under it is out of reach meanwhile.
    override func isAccessibilityModal() -> Bool { tour?.isOn == true }
}

// MARK: - The light

/// The dimming with a hole over the control, and the warm light round its
/// edge, after the design's soft glow: a wide amber band, a tighter peach
/// one and a thin cream line.
@MainActor
final class TourLight {
    let root = CALayer()
    private let dim = CAShapeLayer()
    /// Fades in and out.
    private let lamp = CALayer()
    /// The two soft bands, which breathe together. Kept as one picture
    /// while the light stays put, so a breath only blends it in.
    private let halo = CALayer()
    private let bands = CALayer()
    private let wide = CALayer()
    private let tight = CALayer()
    /// Keeps the bands off the control itself.
    private let face = CAShapeLayer()
    private let line = CAShapeLayer()

    private(set) var spot: TourSpot?
    var breathes = true
    private var settleTask: Task<Void, Never>?

    enum Look {
        static let dimmed: Float = 0.66
        /// Over the album wall.
        static let dimmedWall: Float = 0.12
        /// How far outside the control: the hole's edge lies under the line.
        static let hole: CGFloat = 3, face: CGFloat = 0, line: CGFloat = 3
        static let wide: (from: CGFloat, to: CGFloat, blur: CGFloat) = (-11, 19, 17)
        static let tight: (from: CGFloat, to: CGFloat, blur: CGFloat) = (-1, 9, 5)
        /// Breathing between these; steady (Reduce Motion) at the last.
        static let halo: (low: Float, high: Float, steady: Float) = (0.24, 1, 0.89)
        static let lineGlow: (low: Float, high: Float, steady: Float) = (0.6, 1, 0.94)
        /// As far as the light reaches.
        static let reach: CGFloat = 80

        static func rgb(_ hex: Int) -> CGColor {
            CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                    blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
    }

    var size = CGSize.zero {
        didSet { if size != oldValue { draw(nil) } }
    }

    var scale: CGFloat = 2 {
        didSet {
            for layer in [dim, face, line] { layer.contentsScale = scale }
            for layer in [root, lamp, halo, bands, wide, tight] { layer.contentsScale = scale }
            halo.rasterizationScale = scale
        }
    }

    init() {
        dim.fillColor = Look.rgb(0x0a0303)
        dim.fillRule = .evenOdd
        dim.opacity = 0
        lamp.opacity = 0
        for (band, color, blur) in [(wide, 0xff9d5c, Look.wide.blur), (tight, 0xffb27d, Look.tight.blur)] {
            band.shadowColor = Look.rgb(color)
            band.shadowRadius = blur
            band.shadowOffset = .zero
            band.shadowOpacity = 1
            bands.addSublayer(band)
        }
        face.fillRule = .evenOdd
        bands.mask = face
        halo.addSublayer(bands)
        line.fillColor = nil
        line.strokeColor = Look.rgb(0xffe3cc)
        line.lineWidth = 2.2
        lamp.addSublayer(halo)
        lamp.addSublayer(line)
        root.addSublayer(dim)
        root.addSublayer(lamp)
        scale = 2
    }

    func tearDown() {
        settleTask?.cancel()
        settleTask = nil
        for layer in [dim, lamp, halo, bands, wide, tight, face, line] {
            layer.removeAllAnimations()
            layer.removeFromSuperlayer()
        }
        bands.mask = nil
    }

    // MARK: Moving

    /// On to the next control (nil: the wall, which has none).
    func go(to next: TourSpot?, glide: Double) {
        let was = spot
        spot = next
        if glide > 0, was != nil, next != nil {
            draw(glide)
        } else if next != nil {
            draw(nil)
        } else {
            // The hole closes as the light goes out.
            animate(dim, "path", to: dimPath(over: was, closed: true), for: WelcomeTour.Pace.dimFade)
        }
        fade(dim, to: next == nil ? Look.dimmedWall : Look.dimmed, for: breathes ? WelcomeTour.Pace.dimFade : 0)
        fade(lamp, to: next == nil ? 0 : 1, for: breathes ? WelcomeTour.Pace.lightFade : 0)
        if next == nil { restWhenDark() } else { breathe() }
    }

    /// The control moved under it (the window's size, a song's name).
    func follow(_ moved: TourSpot?) {
        guard let moved, moved != spot else { return }
        spot = moved
        draw(nil)
    }

    func goOut() {
        fade(dim, to: 0, for: WelcomeTour.Pace.dimFade)
        fade(lamp, to: 0, for: WelcomeTour.Pace.lightFade)
    }

    /// Everything round `spot`, at once or gliding there.
    private func draw(_ glide: Double?) {
        settleTask?.cancel()
        settleTask = nil
        animate(dim, "path", to: dimPath(over: spot), for: glide)
        guard let spot else { return }
        // One picture while it stays; drawn live while it glides.
        halo.shouldRasterize = glide == nil
        let around = CGMutablePath()
        around.addRect(spot.box.insetBy(dx: -Look.reach, dy: -Look.reach))
        spot.add(to: around, grown: Look.face)
        animate(face, "path", to: around, for: glide)
        animate(line, "path", to: spot.outline(grown: Look.line), for: glide)
        animate(wide, "shadowPath", to: spot.band(from: Look.wide.from, to: Look.wide.to), for: glide)
        animate(tight, "shadowPath", to: spot.band(from: Look.tight.from, to: Look.tight.to), for: glide)
        guard let glide else { return }
        settleTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(glide + 0.1))
            guard !Task.isCancelled, let self else { return }
            self.settleTask = nil
            Self.quietly { self.halo.shouldRasterize = true }
        }
    }

    private func dimPath(over spot: TourSpot?, closed: Bool = false) -> CGPath {
        let path = CGMutablePath()
        path.addRect(CGRect(origin: .zero, size: size))
        guard var spot else { return path }
        if closed { (spot.size, spot.corner) = (.zero, 0) }
        spot.add(to: path, grown: closed ? 0 : Look.hole)
        return path
    }

    private static func quietly(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    /// From wherever it is now, mid-glide or not.
    private func animate(_ layer: CALayer, _ key: String, to path: CGPath, for length: Double?) {
        let now = layer.presentation()?.value(forKey: key) ?? layer.value(forKey: key)
        Self.quietly { layer.setValue(path, forKey: key) }
        guard let length, let now else { layer.removeAnimation(forKey: key); return }
        let glide = CABasicAnimation(keyPath: key)
        glide.fromValue = now
        glide.toValue = path
        glide.duration = length
        // Ease in and out, as the design's (a cubic each way).
        glide.timingFunction = CAMediaTimingFunction(controlPoints: 0.65, 0, 0.35, 1)
        layer.add(glide, forKey: key)
    }

    private func fade(_ layer: CALayer, to opacity: Float, for length: Double) {
        let now = layer.presentation()?.opacity ?? layer.opacity
        Self.quietly { layer.opacity = opacity }
        guard length > 0, now != opacity else { layer.removeAnimation(forKey: "fade"); return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = now
        fade.duration = length
        fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(fade, forKey: "fade")
    }

    // MARK: Breathing

    private func breathe() {
        Self.quietly {
            halo.opacity = breathes ? Look.halo.high : Look.halo.steady
            line.opacity = breathes ? Look.lineGlow.high : Look.lineGlow.steady
        }
        guard breathes, halo.animation(forKey: "breath") == nil else { return }
        for (layer, low) in [(halo, Look.halo.low), (line, Look.lineGlow.low)] {
            let breath = CABasicAnimation(keyPath: "opacity")
            breath.toValue = low // out, then in again
            breath.duration = WelcomeTour.Pace.breath / 2
            breath.autoreverses = true
            breath.repeatCount = .infinity
            breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            // As often as the deck turns its record: no extra frames for it.
            breath.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
            layer.add(breath, forKey: "breath")
        }
    }

    /// Out at the album wall: it stops breathing once it can't be seen.
    private func restWhenDark() {
        settleTask?.cancel()
        settleTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(WelcomeTour.Pace.lightFade))
            guard !Task.isCancelled, let self else { return }
            self.settleTask = nil
            for layer in [self.halo, self.line] { layer.removeAnimation(forKey: "breath") }
        }
    }
}
