import SwiftUI

/// What's New: a crate of new arrivals slid in over the deck, each new
/// feature a record to flip to and try. Up next's crate (its camera, wood,
/// kraft divider and flip), with words beside it.
struct WhatsNewView: View {
    let model: WhatsNewModel

    var body: some View {
        GeometryReader { geo in
            let layout = WhatsNewLayout(size: geo.size, records: model.features.count)
            ZStack {
                // Up next's scrim, over the bars too.
                Color.black.opacity(0.92 * model.scrim)
                    .contentShape(Rectangle())
                    .onTapGesture {}

                crate(layout)
                    .modifier(CrateSlide(arrive: model.arrive, leave: model.leave,
                                         distance: geo.size.width - layout.crateFrame.minX + 40,
                                         anchor: UnitPoint(x: layout.crateFrame.midX / geo.size.width,
                                                           y: layout.crateFrame.maxY / geo.size.height)))
                    // Reduce Motion: it stays where it is and fades.
                    .opacity(model.reduceMotion ? model.scrim : 1)

                words(layout)
                    .opacity(model.text)

                Text(model.features.count > 1
                     ? "↑ ↓ to flip · click the record to see the next one · esc to close"
                     : "esc to close")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.44))
                    .position(x: geo.size.width / 2,
                              y: geo.size.height - WhatsNewLayout.bottomBar - WhatsNewLayout.hintRise)
                    .opacity(model.hint)
                    .allowsHitTesting(false)

                ClosePill(title: "Close") { model.close() }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(.top, 54)
                    .padding(.trailing, 34)
                    .opacity(model.text)
            }
        }
        .allowsHitTesting(!model.isLeaving)
        .onAppear { model.comeIn() }
    }

    // MARK: The crate

    /// Two flat pictures, as Up next draws its own: the ring being drawn
    /// redraws only the back one, a flip only the front one, and sliding
    /// neither.
    private func crate(_ layout: WhatsNewLayout) -> some View {
        ZStack {
            ZStack {
                BinBackView(camera: layout.camera, box: layout.box)
                ArrivalsDivider(version: model.open?.version ?? "", model: model, size: layout.camera.size)
                    .stood(at: layout.divider, by: layout.camera)
            }
            .drawingGroup()

            ZStack {
                records(layout)
                BinFrontView(camera: layout.camera, box: layout.box)
                    .zIndex(150)
                plankLabel(layout)
                    .zIndex(160)
            }
            .drawingGroup()
        }
        .allowsHitTesting(false)
        .overlay {
            if model.features.count > 1 {
                Color.clear
                    .contentShape(Rectangle().path(in: layout.crateFrame))
                    .onTapGesture(coordinateSpace: .local) { model.tapped(record(at: $0, layout)) }
                    .accessibilityElement()
                    .accessibilityLabel("Next new feature")
                    .accessibilityAddTraits(.isButton)
            }
        }
    }

    @ViewBuilder
    private func records(_ layout: WhatsNewLayout) -> some View {
        if model.reduceMotion {
            // The next one fades in where it stands.
            ZStack {
                ForEach(slots, id: \.feature.id) { sleeve($0, layout) }
            }
            .id(model.index)
            .transition(.opacity)
        } else {
            ForEach(slots, id: \.feature.id) { sleeve($0, layout) }
        }
    }

    private func sleeve(_ entry: (feature: WhatsNewFeature, slot: CrateSlot), _ layout: WhatsNewLayout) -> some View {
        StandingSleeve(pose: entry.slot.pose, camera: layout.camera, feature: entry.feature,
                       picture: entry.feature.picture.flatMap { model.pictures[$0] })
            .brightness(entry.slot.brightness)
            .opacity(entry.slot.hidden ? 0 : 1)
            .zIndex(entry.slot.z)
    }

    /// Every record where Up next's crate would stand it (a few with more
    /// room between them).
    private var slots: [(feature: WhatsNewFeature, slot: CrateSlot)] {
        func stand(_ depth: Int) -> CrateSlot {
            var slot = QueueCrateView.slot(depth: depth)
            if depth > 0 { slot.pose.z = -Double(depth) * WhatsNewLayout.gap(records: model.features.count) }
            // This crate is shallower: past a few, flipped ones lie on the same spot.
            if depth < -3 { slot.pose = QueueCrateView.slot(depth: -3).pose }
            return slot
        }
        return model.features.enumerated().map { index, feature in
            guard let flip = model.still?.flip else { return (feature, stand(index - model.index)) }
            // A render, part-way through a flip.
            let from = stand(index - flip.from)
            var slot = stand(index - flip.to)
            slot.pose = from.pose + (slot.pose - from.pose).scaled(flip.t)
            return (feature, slot)
        }
    }

    /// The record under the pointer, topmost first.
    private func record(at point: CGPoint, _ layout: WhatsNewLayout) -> Int? {
        slots.indices
            .filter { !slots[$0].slot.hidden }
            .sorted { slots[$0].slot.z > slots[$1].slot.z }
            .first { CrateCamera.contains(layout.camera.quad(slots[$0].slot.pose), point) }
    }

    /// New arrivals, tacked along the front plank.
    private func plankLabel(_ layout: WhatsNewLayout) -> some View {
        let plank = layout.plank
        return Text("New arrivals")
            .font(.system(size: 15, weight: .heavy, design: .serif))
            .foregroundStyle(CrateInk.ink)
            .padding(.horizontal, 30)
            .wallPaper()
            .fixedSize()
            .scaleEffect(plank.height * 0.6 / 28)
            .rotationEffect(plank.slope)
            .position(plank.middle)
    }

    // MARK: The words

    private func words(_ layout: WhatsNewLayout) -> some View {
        let s = layout.scale
        return VStack(alignment: .leading, spacing: 0) {
            LabelBadge(text: "JUST IN", color: CrateInk.red, size: 11 * s, room: 1.4)
                .padding(.bottom, 16 * s)
            // Room for the longest description, so the buttons stay put.
            ZStack(alignment: .topLeading) {
                ForEach(model.features) { feature in
                    if feature.id == model.open?.id {
                        told(feature, s).transition(.opacity)
                    } else {
                        told(feature, s).hidden().accessibilityHidden(true)
                    }
                }
            }
            .animation(.easeInOut(duration: 0.4), value: model.index)
            if model.features.count > 1 {
                Text("\(model.index + 1) of \(model.features.count)")
                    .font(.system(size: 13 * s, weight: .semibold, design: .monospaced))
                    .kerning(0.4)
                    .foregroundStyle(.white.opacity(0.52))
                    .padding(.top, 14 * s)
            }
            if model.features.count > 1 || model.open?.action != nil {
                HStack(spacing: 10 * s) {
                    if model.open?.action != nil {
                        CratePill(title: "Show me", primary: true, scale: 1.18 * s) { model.showMe() }
                            .transition(.opacity)
                    }
                    if model.features.count > 1 {
                        CratePill(title: "Next", primary: false, scale: 1.18 * s) { model.next() }
                    }
                }
                .padding(.top, 22 * s)
            }
        }
        .frame(width: layout.textFrame.width, alignment: .leading)
        .position(x: layout.textFrame.midX, y: layout.textFrame.midY)
    }

    private func told(_ feature: WhatsNewFeature, _ s: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 12 * s) {
            Text(feature.title)
                .font(.system(size: 42 * s, weight: .heavy, design: .serif))
                .kerning(-0.5 * s)
                .foregroundStyle(Color(red: 0.95, green: 0.91, blue: 0.85))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            KeyCapText.text(feature.text, size: 18 * s)
                .foregroundStyle(.white.opacity(0.82))
                .lineSpacing(4 * s)
                .fixedSize(horizontal: false, vertical: true)
                .textRenderer(KeyCapRenderer())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Coming and going

/// The crate's slide: in from the right, a touch past its place and back,
/// tipping upright as it settles; out to the right, gathering speed.
/// `arrive` and `leave` run evenly from 0 to 1.
struct CrateSlide: ViewModifier, @preconcurrency Animatable {
    var arrive: Double
    var leave: Double
    let distance: CGFloat
    let anchor: UnitPoint

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(arrive, leave) }
        set { (arrive, leave) = (newValue.first, newValue.second) }
    }

    func body(content: Content) -> some View {
        let place = Self.place(arrive: arrive, leave: leave, distance: distance)
        content
            .rotationEffect(.degrees(place.tip), anchor: anchor)
            .offset(x: place.x)
    }

    /// Off gently, and a long settle (the update slip swings down with it too).
    static let slideIn = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.3, y: 0.05),
                                          endControlPoint: UnitPoint(x: 0.2, y: 1))
    private static let slideOut = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.5, y: 0),
                                                   endControlPoint: UnitPoint(x: 0.75, y: 0.5))

    /// How far right of its place it is, and its tip in degrees.
    static func place(arrive: Double, leave: Double, distance: CGFloat) -> (x: CGFloat, tip: Double) {
        let overshoot = 8.0, settleFrom = 0.86
        let way = slideIn.value(at: arrive)
        var x: Double, tip: Double
        if way < settleFrom {
            let t = way / settleFrom
            x = Double(distance) + (-overshoot - Double(distance)) * t
            tip = 5 + (-0.6 - 5) * t
        } else {
            let t = (way - settleFrom) / (1 - settleFrom)
            x = -overshoot * (1 - t)
            tip = -0.6 * (1 - t)
        }
        let out = slideOut.value(at: leave)
        x += Double(distance) * out
        tip += 4 * out
        return (CGFloat(x), tip)
    }
}

/// A sleeve placed by the camera. Animatable, so a flip is projected frame
/// by frame and shows the sleeve's back once it tips past, as in Up next.
private struct StandingSleeve: View, @preconcurrency Animatable {
    var pose: RecordPose
    let camera: CrateCamera
    let feature: WhatsNewFeature
    let picture: NSImage?

    var animatableData: RecordPose {
        get { pose }
        set { pose = newValue }
    }

    var body: some View {
        Group {
            if camera.facesFront(pose) {
                FeatureSleeve(feature: feature, picture: picture, size: camera.size)
            } else {
                // Seen from behind, the projection turns it upside down.
                SleeveCard(kraft: feature.number % 3 == 1, title: feature.title, seed: feature.number, size: camera.size)
                    .scaleEffect(x: 1, y: -1)
            }
        }
        .stood(at: pose, by: camera)
    }
}

// MARK: - The divider

/// NEW IN 1.1.6 on a kraft divider, the number ringed in silver pen.
private struct ArrivalsDivider: View {
    let version: String
    let model: WhatsNewModel
    let size: CGFloat

    var body: some View {
        let tab = size * WhatsNewLayout.dividerTabHeight
        KraftCard(tab: WhatsNewLayout.dividerTab, tabHeight: WhatsNewLayout.dividerTabHeight, size: size) {
            HStack(spacing: tab * 0.32) {
                Text("NEW IN")
                Text(version)
                    .overlay {
                        ring(width: max(tab * 0.07, 1.4))
                            .padding(.horizontal, -tab * 0.17)
                            .padding(.vertical, -tab * 0.3)
                    }
                    .padding(.trailing, tab * 0.14)
                    .id(version)
                    .transition(.opacity)
            }
            .font(.system(size: tab * 0.36, weight: .heavy, design: .monospaced))
            .kerning(tab * 0.035)
            .fixedSize()
            .padding(.horizontal, tab * 0.08)
            .tabPaper(height: tab)
            .rotationEffect(.degrees(-0.8))
        }
    }

    @ViewBuilder
    private func ring(width: CGFloat) -> some View {
        if let t = model.still?.ring {
            ring(width: width, at: t)
        } else if model.ringDrawn {
            PenStroke(shape: PenRingShape(), width: width)
        } else if let start = model.ringStart {
            TimelineView(.animation) { timeline in
                ring(width: width, at: timeline.date.timeIntervalSince(start))
            }
        }
    }

    /// `t` seconds into drawing it (the pen isn't out before that).
    private func ring(width: CGFloat, at t: Double) -> some View {
        PenStroke(shape: PenRingShape(), width: width, progress: PenTiming.progress(t),
                  pen: t > 0 ? PenTiming.penLift(t) : nil)
    }
}

// MARK: - Key caps in the text

struct KeyCap: TextAttribute {}

enum KeyCapText {
    /// Plain text, `keys` between backticks marked to be drawn as caps and
    /// **bold** between stars.
    static func text(_ string: String, size: CGFloat) -> Text {
        string.split(separator: "`", omittingEmptySubsequences: false).enumerated()
            .reduce(Text("")) { text, part in
                let piece = part.offset % 2 == 0
                    ? words(part.element, size: size)
                    : Text("\u{2009}\(String(part.element))\u{2009}")
                        .font(.system(size: size * 0.83, weight: .semibold))
                        .customAttribute(KeyCap())
                return Text("\(text)\(piece)")
            }
    }

    private static func words(_ string: Substring, size: CGFloat) -> Text {
        string.split(separator: "**", omittingEmptySubsequences: false).enumerated()
            .reduce(Text("")) { text, part in
                let piece = Text(String(part.element))
                    .font(.system(size: size, weight: part.offset % 2 == 0 ? .regular : .bold, design: .serif))
                return Text("\(text)\(piece)")
            }
    }
}

struct KeyCapRenderer: TextRenderer {
    /// The cap: light on the dark crate, ink on paper.
    var cap = Color.white.opacity(0.14)

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            for run in line {
                if run[KeyCap.self] != nil {
                    let box = run.typographicBounds.rect
                    // (A cap's own thin space, left behind at a line's end.)
                    guard box.width > box.height * 0.4 else { continue }
                    context.fill(Path(roundedRect: box.insetBy(dx: -box.height * 0.12, dy: -box.height * 0.06),
                                      cornerRadius: box.height * 0.24),
                                 with: .color(cap))
                }
                context.draw(run)
            }
        }
    }
}
