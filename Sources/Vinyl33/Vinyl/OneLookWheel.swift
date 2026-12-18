import AppKit
import SwiftUI

/// One look in the Vinyl Looks dialog: a made-up song's record half out of
/// its sleeve, pressed in the chosen look, and a wheel of five looks around
/// it with the chosen one in the middle. Clicking a look or scrolling turns
/// the wheel a step at a time (0.5 s, eased); the look is applied once the
/// wheel comes to rest, so scrolling past five looks re-presses records once.
/// Nothing animates while the wheel is still.
struct OneLookWheel: View {
    /// The look in the middle (from the settings).
    let chosen: VinylLook
    let onPick: (VinylLook) -> Void

    /// Steps turned, unbounded (the wheel goes round); the look in the
    /// middle is this modulo the number of looks.
    @State private var target: Int
    /// Where the wheel is, animated toward `target`.
    @State private var focus: Double
    @State private var pending: VinylLook?
    @State private var commit: Task<Void, Never>?

    init(chosen: VinylLook, onPick: @escaping (VinylLook) -> Void) {
        self.chosen = chosen
        self.onPick = onPick
        let index = OneLookWheelFace.index(of: chosen)
        _target = State(initialValue: index)
        _focus = State(initialValue: Double(index))
    }

    var body: some View {
        OneLookWheelFace(focus: focus) { steps in turn(by: steps) }
            .background(ScrollCatcher { steps in turn(by: steps) })
            .onChange(of: chosen) { _, look in
                // Changed elsewhere (View ▸ Vinyl Looks): turn to it, quietly.
                let steps = OneLookWheelFace.wrapped(OneLookWheelFace.index(of: look) - target)
                if steps != 0, pending == nil { turn(by: steps, commits: false) }
            }
            .task(id: OneLookWheelFace.mod(target)) {
                // The big record's patterns, for the look and its neighbours.
                for offset in [0, 1, -1] {
                    let look = OneLookWheelFace.looks[OneLookWheelFace.mod(target + offset)]
                    if let pressing = LookSamples.bigPressing(look) {
                        await VinylPalette.shared.prepareTexture(for: pressing)
                    }
                }
            }
            .onDisappear {
                // Closed mid-turn: the look clicked still counts.
                commit?.cancel()
                if let pending { onPick(pending) }
                pending = nil
            }
    }

    private func turn(by steps: Int, commits: Bool = true) {
        guard steps != 0 else {
            // The middle one clicked (colour off shows Classic Black there).
            if commits { onPick(OneLookWheelFace.looks[OneLookWheelFace.mod(target)]) }
            return
        }
        target += steps
        let duration = 0.5 + 0.2 * Double(min(abs(steps), 4) - 1)
        withAnimation(.easeInOut(duration: duration)) { focus = Double(target) }
        guard commits else { return }
        let look = OneLookWheelFace.looks[OneLookWheelFace.mod(target)]
        pending = look
        commit?.cancel()
        commit = Task { @MainActor in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            pending = nil
            onPick(look)
        }
    }
}

/// The wheel drawn at a point of its turn (`focus`: the look in the middle,
/// fractional while turning). Only redrawn while it turns.
struct OneLookWheelFace: View, @preconcurrency Animatable {
    var focus: Double
    /// A look clicked, as steps from the middle.
    var onTap: (Int) -> Void = { _ in }

    var animatableData: Double {
        get { focus }
        set { focus = newValue }
    }

    static let looks = VinylLook.allCases
    static func index(of look: VinylLook) -> Int { looks.firstIndex(of: look) ?? 0 }
    static func mod(_ i: Int) -> Int { ((i % looks.count) + looks.count) % looks.count }

    /// The shortest way round the wheel, in steps.
    static func wrapped(_ steps: Int) -> Int {
        let n = looks.count
        let k = mod(steps)
        return k > n / 2 ? k - n : k
    }

    private static func wrapped(_ steps: Double) -> Double {
        let n = Double(looks.count)
        var k = steps.truncatingRemainder(dividingBy: n)
        if k > n / 2 { k -= n }
        if k < -n / 2 { k += n }
        return k
    }

    private static let sleeveSide: CGFloat = 172
    private static let sleeveX: CGFloat = 90
    private static let disc: CGFloat = 176
    private static let discX: CGFloat = 166
    private static let radius: CGFloat = 156
    private static let step = 30 * Double.pi / 180
    private static let labelWidth: CGFloat = 150

    /// The middle at full strength, its neighbours clearly dimmer, the
    /// outer two faint, so the eye goes to the middle.
    static func strength(_ k: Double) -> Double {
        let a = abs(k)
        switch a {
        case ..<1: return 1 - 0.5 * a
        case ..<2: return 0.5 - 0.3 * (a - 1)
        case ..<2.6: return 0.2 * (1 - (a - 2) / 0.6)
        default: return 0
        }
    }

    private static func size(_ k: Double) -> CGFloat { 56 - 10 * CGFloat(min(abs(k), 2.6)) }

    var body: some View {
        GeometryReader { geo in
            let center = CGPoint(x: Self.discX, y: geo.size.height / 2)
            ZStack(alignment: .topLeading) {
                sleeve.position(x: Self.sleeveX, y: center.y)
                groove(center).allowsHitTesting(false)
                bigRecord.position(center)
                // The middle slot: stays put while the records turn through it.
                Circle().strokeBorder(Color.accentColor, lineWidth: 2.5)
                    .frame(width: Self.size(0) + 9, height: Self.size(0) + 9)
                    .position(x: center.x + Self.radius, y: center.y)
                    .allowsHitTesting(false)
                ForEach(Self.looks.indices, id: \.self) { i in
                    record(i, center: center)
                }
                Text("Colours still come from each cover")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .fixedSize()
                    .position(x: Self.sleeveX, y: center.y + Self.sleeveSide / 2 + 16)
            }
        }
    }

    private var sleeve: some View {
        Image(nsImage: LookSamples.sleeve)
            .resizable()
            .frame(width: Self.sleeveSide, height: Self.sleeveSide)
            .overlay(LinearGradient(colors: [.white.opacity(0.10), .clear, .black.opacity(0.22)],
                                    startPoint: .top, endPoint: .bottom))
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(.black.opacity(0.45), lineWidth: 1))
            .shadow(color: .black.opacity(0.5), radius: 8, x: 2, y: 5)
            .accessibilityHidden(true)
    }

    /// The big record, fading from one look to the next as the wheel turns.
    private var bigRecord: some View {
        let lower = focus.rounded(.down)
        let fraction = focus - lower
        let from = Self.looks[Self.mod(Int(lower))]
        let to = Self.looks[Self.mod(Int(lower) + 1)]
        return ZStack {
            disc(from)
            if fraction > 0.001 { disc(to).opacity(fraction) }
        }
        .shadow(color: .black.opacity(0.55), radius: 10, x: 3, y: 7)
        .accessibilityLabel("A record pressed in \((fraction < 0.5 ? from : to).title)")
    }

    private func disc(_ look: VinylLook) -> some View {
        RecordDiscFace(title: LookSamples.songTitle, artist: LookSamples.songArtist,
                       diameter: Self.disc, angle: -18, pressing: LookSamples.bigPressing(look))
    }

    private func groove(_ center: CGPoint) -> some View {
        Path { path in
            let span = 2.45 * Self.step
            path.addArc(center: center, radius: Self.radius, startAngle: .radians(-span),
                        endAngle: .radians(span), clockwise: false)
        }
        .stroke(LinearGradient(stops: [.init(color: .white.opacity(0), location: 0.04),
                                       .init(color: .white.opacity(0.08), location: 0.5),
                                       .init(color: .white.opacity(0), location: 0.96)],
                               startPoint: .top, endPoint: .bottom),
                style: StrokeStyle(lineWidth: 20, lineCap: .round))
    }

    @ViewBuilder
    private func record(_ i: Int, center: CGPoint) -> some View {
        let k = Self.wrapped(Double(i) - focus)
        if abs(k) < 2.6 {
            let look = Self.looks[i]
            let angle = k * Self.step
            let point = CGPoint(x: center.x + Self.radius * cos(angle), y: center.y + Self.radius * sin(angle))
            let size = Self.size(k)
            let middle = abs(k) < 0.5
            let strength = Self.strength(k)
            Button { onTap(Int(k.rounded())) } label: {
                HStack(spacing: 12) {
                    RecordDiscFace(title: "", artist: "", diameter: size, angle: 24,
                                   pressing: LookSamples.pressings[look])
                        .shadow(color: .black.opacity(0.45), radius: 3, x: 1, y: 2)
                    Text(look.title)
                        .font(.system(size: middle ? 14 : 11, weight: middle ? .semibold : .regular))
                        .foregroundStyle(middle ? .primary : .secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(width: Self.labelWidth, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(strength)
            .disabled(abs(k) > 2.4)
            .help(middle ? "Every record is pressed in \(look.title)" : "Press every record in \(look.title)")
            .accessibilityLabel(look.title)
            .accessibilityAddTraits(middle ? .isSelected : [])
            // Centred on the record, the name to its right.
            .position(x: point.x + (12 + Self.labelWidth) / 2, y: point.y)
        }
    }
}

/// Catches the scroll wheel over the One look wheel (a step per notch, or
/// per ~28 pt of trackpad scroll; trackpad momentum is ignored, so it stays
/// calm). It takes no clicks.
private struct ScrollCatcher: NSViewRepresentable {
    let onStep: (Int) -> Void

    func makeNSView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.onStep = onStep
        return view
    }

    func updateNSView(_ view: CatcherView, context: Context) {
        view.onStep = onStep
    }

    final class CatcherView: NSView {
        var onStep: (Int) -> Void = { _ in }
        private var monitor: Any?
        private var scrolled: CGFloat = 0

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil {
                if let monitor { NSEvent.removeMonitor(monitor) }
                monitor = nil
            } else if monitor == nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                    // Only plain values cross into the view (NSEvent isn't Sendable).
                    let number = event.windowNumber, point = event.locationInWindow
                    let dy = event.scrollingDeltaY, precise = event.hasPreciseScrollingDeltas
                    let momentum = !event.momentumPhase.isEmpty, began = event.phase.contains(.began)
                    let used = MainActor.assumeIsolated { () -> Bool in
                        guard let self else { return false }
                        return self.scroll(window: number, at: point, dy: dy, precise: precise,
                                           momentum: momentum, began: began)
                    }
                    return used ? nil : event
                }
            }
        }

        private func scroll(window number: Int, at point: NSPoint, dy: CGFloat, precise: Bool,
                            momentum: Bool, began: Bool) -> Bool {
            guard let window, window.windowNumber == number,
                  bounds.contains(convert(point, from: nil)) else { return false }
            if momentum { return true }
            if !precise {
                if dy != 0 { onStep(dy > 0 ? -1 : 1) }
                return true
            }
            if began { scrolled = 0 }
            scrolled += dy
            if abs(scrolled) >= 28 {
                onStep(scrolled > 0 ? -1 : 1)
                scrolled = 0
            }
            return true
        }
    }
}
