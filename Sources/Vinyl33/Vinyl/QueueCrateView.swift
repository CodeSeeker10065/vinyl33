import AppKit
import SwiftUI

/// The "Up next" queue as a record-store bin you dig through: looking down
/// into it from above-front, the records you've flipped past lean toward
/// you showing their backs, the one you're on leans back showing its
/// cover, and the rest stand packed behind it, top edges peeking. Swipe
/// down (or ↓) to flip the next one toward you. Click the open record to
/// pull it up and out — the vinyl slides half out of the sleeve — then play
/// it (the vinyl goes onto the turntable), play it next, remove it, or hold
/// it beside the bin, flip to another spot and slot it back in there.
struct QueueCrateView: View {
    let state: PlayerState
    let commands: PlayerController
    let onClose: () -> Void

    @State private var model: CrateModel

    init(state: PlayerState, commands: PlayerController,
         initialPull: CrateModel.Pull = .none,
         onClose: @escaping () -> Void,
         onPlay: @escaping (QueueItem, RecordDropOrigin?) -> Void) {
        self.state = state
        self.commands = commands
        self.onClose = onClose
        _model = State(initialValue: CrateModel(state: state, commands: commands,
                                                initialPull: initialPull,
                                                onClose: onClose, onPlay: onPlay))
    }

    /// Records drawn behind the open one (the last fades in/out), and
    /// flipped ones in front of it.
    nonisolated static let depthBehind = 7
    nonisolated static let depthFront = 5

    var body: some View {
        GeometryReader { geo in
            let bin = CrateBin(size: geo.size)
            let list = model.crateList
            let focus = model.focusIndex
            let entries = decorated(shownEntries(list: list, focus: focus, bin: bin))
            let dividers = shownDividers
            let dividerFit = CrateDivider.fit(camera: bin.camera)

            ZStack {
                // Scrim: the deck stays faintly visible behind the bin.
                Color.black.opacity(0.92)
                    .allowsHitTesting(false)

                BinBackView(bin: bin)
                    .zIndex(0)

                // Shuffle and repeat: dividers standing at the back.
                ForEach(dividers, id: \.divider) { shown in
                    ProjectedDivider(pose: shown.divider.pose(lift: dividerLift(shown.divider),
                                                              fit: dividerFit),
                                     camera: bin.camera, divider: shown.divider, status: shown.status,
                                     tabHeight: dividerFit.tabHeight)
                        .brightness(shown.divider == .shuffle ? -0.03 : -0.07)
                        .animation(.spring(response: 0.3, dampingFraction: 0.6),
                                   value: dividerLift(shown.divider))
                        .animation(.easeOut(duration: 0.25), value: shown.status)
                        .allowsHitTesting(false)
                        .zIndex(shown.divider == .shuffle ? 2 : 1)
                        .transition(.opacity)
                }

                ForEach(entries) { entry in
                    // A jolt through the records (repeat's riffle, repeat
                    // one's hop) rides on top of wherever each one stands.
                    KeyframeAnimator(initialValue: 0.0, trigger: model.nudgeTick) { amount in
                        ProjectedRecord(pose: entry.pose + entry.nudge.scaled(amount),
                                        camera: bin.camera, item: entry.item,
                                        vinylOut: entry.item.key == model.heldKey && model.pull == .out,
                                        played: isPlayed(entry.item), pegged: entry.pegged)
                    } keyframes: { _ in
                        Self.nudgeKeyframes(delay: entry.nudgeDelay)
                    }
                        .brightness(entry.brightness)
                        .opacity(entry.opacity)
                        // Shuffling, each record moves on its own beat.
                        .animation(entry.animation, value: model.motionTick)
                        .allowsHitTesting(false)
                        .zIndex(entry.z)
                        .transition(model.landing
                            ? .asymmetric(insertion: .opacity.combined(with: .offset(y: -bin.camera.size * 0.25)),
                                          removal: .opacity.combined(with: .scale(scale: 0.9)))
                            : .asymmetric(insertion: .opacity,
                                          removal: .opacity.combined(with: .scale(scale: 0.9))))
                }

                BinFrontView(bin: bin)
                    .zIndex(150)

                wallLabel(list: list, focus: focus)
                    .frame(maxWidth: bin.wallFaceWidth * 0.82)
                    .fixedSize(horizontal: false, vertical: true)
                    .scaleEffect(max(min(bin.wallFaceHeight / 30, 1), 0.85))
                    .position(bin.wallLabelPoint)
                    .allowsHitTesting(false)
                    .zIndex(160)

                // Pulled out: one shade over the whole bin, between it and
                // the record in your hands.
                if model.pull == .out {
                    Color.black.opacity(0.82)
                        .allowsHitTesting(false)
                        .zIndex(250)
                        .transition(.opacity)
                }

                // Clicks land on the projected records, topmost first.
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture(coordinateSpace: .local) { point in
                        let hit = entries
                            .filter { $0.opacity > 0.5 }
                            .sorted { $0.z > $1.z }
                            .first { CrateCamera.contains(bin.camera.quad($0.pose), point) }
                        model.tapped(key: hit?.item.key)
                    }
                    .zIndex(260)

                // The dividers' tabs: hover lifts one, a click presses it.
                if model.pull == .none, model.shuffleRun == nil {
                    ForEach(dividers, id: \.divider) { shown in
                        tabTarget(shown.divider, bin: bin, fit: dividerFit)
                            .zIndex(270)
                    }
                }

                if model.pull == .out, let held = model.heldItem {
                    details(held, bin: bin)
                        .zIndex(400)
                        .transition(.opacity.combined(with: .offset(x: 24)))
                }

                if model.pull == .none || model.pull == .lifting, !model.inTheAir,
                   list.indices.contains(focus), bin.cardWidth >= 170 {
                    focusCard(list[focus], position: focus, count: list.count)
                        .frame(width: bin.cardWidth, alignment: .leading)
                        .position(x: bin.cardOrigin.x + bin.cardWidth / 2, y: bin.cardOrigin.y)
                        .allowsHitTesting(false)
                        .zIndex(400)
                        .transition(.opacity)
                }

                if model.pull == .holding {
                    slotControls
                        .position(bin.slotControlsPoint)
                        .zIndex(400)
                        .transition(.opacity)
                }

                header(count: list.count, focus: focus)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(.top, 54)
                    .padding(.horizontal, 34)
                    .zIndex(450)

                footer
                    .position(x: geo.size.width / 2, y: geo.size.height - 14)
                    .zIndex(500)
            }
            .onAppear { model.playOrigin = bin.dropOrigin }
            .onChange(of: geo.size) { model.playOrigin = bin.dropOrigin }
        }
        .onAppear {
            model.installMonitor()
            commands.setQueueVisible(true)
        }
        .onDisappear {
            model.removeMonitor()
            commands.setQueueVisible(false)
        }
        // Switched here or in the web player: the crate acts it out.
        .onChange(of: state.shuffleMode) { old, new in
            if old != .unavailable, new != .unavailable, old != new { model.shuffleCrate() }
        }
        .onChange(of: state.repeatMode) { old, new in
            if old != .unavailable, new != .unavailable, old != new { model.repeatChanged(to: new) }
        }
    }

    private func isPlayed(_ item: QueueItem) -> Bool {
        state.queue.firstIndex { $0.key == item.key }.map { $0 < state.queueCurrentIndex } ?? false
    }

    // MARK: Records

    private struct Entry: Identifiable {
        let item: QueueItem
        var pose: RecordPose
        var z: Double
        var opacity: Double = 1
        var brightness: Double = 0
        /// Place in the bin (0 = open, <0 flipped toward you), for the
        /// staggered moves; nil while in the air or in your hand.
        var depth: Int?
        /// How it moves when the crate makes a staggered move (shuffling).
        var animation: Animation?
        /// A jolt's full swing from its pose, and when it starts.
        var nudge: RecordPose = .zero
        var nudgeDelay: Double = 0
        /// Repeat one: the peg on the record spinning.
        var pegged = false
        var id: String { item.key }
    }

    /// The records on screen: a window of the bin around the open one,
    /// plus the one in your hand while holding it beside the bin. One list,
    /// so a record keeps its identity (and animates) between the two.
    private func entries(list: [QueueItem], focus: Int, bin: CrateBin) -> [Entry] {
        var out: [Entry] = []
        let lower = max(focus - Self.depthFront - 1, 0)
        let upper = min(focus + Self.depthBehind, list.count - 1)
        if !list.isEmpty, lower <= upper {
            for index in lower...upper {
                let depth = index - focus
                let item = list[index]
                let isHeld = item.key == model.heldKey && depth == 0
                let pose = bin.pose(depth: depth, pull: isHeld ? model.pull : .none)
                let z: Double = if isHeld {
                    switch model.pull {
                    case .out: 300
                    case .lifting: 140
                    default: 100
                    }
                } else if depth < 0 {
                    // Flipped toward you: each one lands on top of the ones
                    // flipped before it, so the latest is uppermost.
                    100 + Double(Self.depthFront + 2 + depth)
                } else {
                    100 - Double(depth)
                }
                let hidden = depth < -Self.depthFront || depth >= Self.depthBehind
                    || (isHeld && model.handedOff)
                // The near-zero filter keeps every record on the same render
                // path (the headless snapshot misplaces unfiltered 3D layers).
                let brightness = depth > 0 ? -0.045 * Double(depth) : (depth < 0 ? -0.08 : -0.001)
                out.append(Entry(item: item, pose: pose, z: z,
                                 opacity: hidden ? 0 : 1, brightness: brightness,
                                 depth: isHeld && model.pull != .none ? nil : depth))
            }
        }
        if model.pull == .holding, let held = model.heldItem {
            out.append(Entry(item: held, pose: CrateBin.holdingPose, z: 300, brightness: -0.001))
        }
        return out
    }

    // MARK: Shuffle / repeat

    private var shownDividers: [(divider: CrateDivider, status: DividerStatus)] {
        CrateDivider.allCases.compactMap { divider in
            DividerStatus.of(divider, state: state).map { (divider, $0) }
        }
    }

    /// A hovered tab rises a little; a pressed one dips.
    private func dividerLift(_ divider: CrateDivider) -> Double {
        if model.pressedDivider == divider { return -0.02 }
        let idle = model.pull == .none && model.shuffleRun == nil
        return idle && model.hoveredDivider == divider ? Self.tabHoverLift : 0
    }

    private static let tabHoverLift = 0.035

    /// The tab's click and hover area (raised and resting, so it doesn't
    /// slip out from under the pointer as it rises).
    private func tabTarget(_ divider: CrateDivider, bin: CrateBin,
                           fit: CrateDivider.Fit) -> some View {
        let resting = divider.tabQuad(camera: bin.camera, lift: 0, fit: fit)
        let raised = divider.tabQuad(camera: bin.camera, lift: Self.tabHoverLift, fit: fit)
        let quad = [raised[0], raised[1], resting[2], resting[3]]
        let minX = quad.map(\.x).min() ?? 0, maxX = quad.map(\.x).max() ?? 0
        let minY = quad.map(\.y).min() ?? 0, maxY = quad.map(\.y).max() ?? 0
        let local = quad.map { CGPoint(x: $0.x - minX, y: $0.y - minY) }
        return Color.clear
            .frame(width: maxX - minX, height: maxY - minY)
            .contentShape(QuadShape(points: local))
            .onContinuousHover { phase in
                switch phase {
                case .active(let point): model.hoverDivider(divider, CrateCamera.contains(local, point))
                case .ended: model.hoverDivider(divider, false)
                }
            }
            .onTapGesture { model.pressDivider(divider) }
            .help(dividerHint(divider))
            .accessibilityElement()
            .accessibilityLabel(divider == .shuffle ? "Shuffle" : "Repeat")
            .accessibilityValue(DividerStatus.of(divider, state: state)?.text ?? "")
            .accessibilityAddTraits(.isButton)
            .position(x: (minX + maxX) / 2, y: (minY + maxY) / 2)
    }

    private func dividerHint(_ divider: CrateDivider) -> String {
        if divider == .shuffle {
            return state.shuffleMode == .on
                ? "shuffle is on · click the tab to put Up next back in order"
                : "click the tab to shuffle Up next (YouTube Music's own shuffle)"
        }
        switch state.repeatMode {
        case .all: return "repeating the whole crate · click the tab to repeat just the record spinning"
        case .one: return "repeating the record spinning · click the tab to turn repeat off"
        default: return "repeat is off · click the tab to repeat the whole crate"
        }
    }

    private func shownEntries(list: [QueueItem], focus: Int, bin: CrateBin) -> [Entry] {
        if let time = model.debugShuffleTime { return debugShuffleEntries(at: time, bin: bin) }
        if let run = model.shuffleRun { return airEntries(run, bin: bin) }
        var shown = entries(list: list, focus: focus, bin: bin)
        if model.landing {
            let ids = Set(shown.map(\.id))
            shown += model.landingFrom.filter { !ids.contains($0.key) }.map { sunk($0, bin: bin) }
        }
        return shown
    }

    /// A shuffled record that's no longer on view: down into the back of
    /// the crate, out of sight.
    private func sunk(_ item: QueueItem, bin: CrateBin) -> Entry {
        Entry(item: item, pose: bin.pose(depth: Self.depthBehind, pull: .none),
              z: 100 - Double(Self.depthBehind), opacity: 0, brightness: -0.001,
              animation: .spring(response: 0.46, dampingFraction: 0.8))
    }

    /// Shuffling: the records in the air, each on its own beat.
    private func airEntries(_ run: CrateModel.ShuffleRun, bin: CrateBin) -> [Entry] {
        let count = run.window.count
        return run.window.enumerated().map { index, item in
            let air = CrateBin.airPose(index: index, count: count, stage: run.stage, seed: run.seed)
            return Entry(item: item, pose: air.pose, z: 100 + air.pose.z * 40, brightness: -0.001,
                         animation: .spring(response: 0.34, dampingFraction: 0.8).delay(air.delay))
        }
    }

    /// Records in the crate: the peg for repeat one, their part in a jolt,
    /// and their beat when a shuffle drops them back in (the back first).
    private func decorated(_ entries: [Entry]) -> [Entry] {
        let repeatOne = state.repeatMode == .one
        return entries.map { entry in
            var e = entry
            e.pegged = repeatOne && e.item.current
            guard let depth = e.depth else { return e }
            if e.animation == nil {
                e.animation = .spring(response: 0.46, dampingFraction: 0.8)
                    .delay(Self.landingDelay(depth))
            }
            var swing = RecordPose.zero
            switch model.nudgeKind {
            case .wave:
                // Round the crate: the open record, back through the stack,
                // then on round from the front of the flipped ones.
                let rank = depth >= 0 ? depth : Self.depthBehind + Self.depthFront + depth
                if depth >= 0 { swing.tilt = -16; swing.y = 0.025 } else { swing.tilt = 24; swing.y = 0.02 }
                e.nudgeDelay = 0.045 * Double(rank)
            case .hop:
                if e.item.current { swing.y = 0.12; swing.tilt = -6 }
            }
            e.nudge = swing
            if let time = model.debugNudgeTime {
                let amount = KeyframeTimeline(initialValue: 0.0) {
                    Self.nudgeKeyframes(delay: e.nudgeDelay)
                }.value(time: time)
                e.pose = e.pose + swing.scaled(amount)
                e.nudge = .zero
            }
            return e
        }
    }

    /// A jolt: wait your turn, swing out, settle back with a bounce.
    @KeyframesBuilder<Double>
    private static func nudgeKeyframes(delay: Double) -> some Keyframes<Double> {
        KeyframeTrack {
            LinearKeyframe(0.0, duration: max(delay, 0.001))
            SpringKeyframe(1.0, duration: 0.16, spring: .snappy)
            SpringKeyframe(0.0, duration: 0.6, spring: .bouncy)
        }
    }

    /// Snapshot/debug: the shuffle `time` seconds after it started, worked
    /// out the way it plays: the same beats, each record's own delay, and
    /// SwiftUI's own springs (a new target picks up where the last left off).
    private func debugShuffleEntries(at time: Double, bin: CrateBin) -> [Entry] {
        let original = model.debugOriginalQueue
        let window = CrateModel.window(of: original,
                                       focus: original.firstIndex(where: \.current) ?? 0)
        let before = Dictionary(
            entries(list: original, focus: original.firstIndex(where: \.current) ?? 0, bin: bin)
                .map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let landed = decorated(entries(list: model.crateList, focus: model.focusIndex, bin: bin))
        let landedByKey = Dictionary(landed.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let stageSpring = Spring(response: 0.34, dampingRatio: 0.8)
        let landSpring = Spring(response: 0.46, dampingRatio: 0.8)
        var starts: [Double] = []
        var clock = 0.0
        for beat in CrateModel.shuffleBeats {
            starts.append(clock)
            clock += Double(beat.ms) / 1000
        }
        let landAt = clock
        var out: [Entry] = []
        for (index, item) in window.enumerated() {
            guard var entry = before[item.key] else { continue }
            var moves: [(at: Double, pose: RecordPose, opacity: Double, spring: Spring)] = []
            for (beat, start) in zip(CrateModel.shuffleBeats, starts) {
                let air = CrateBin.airPose(index: index, count: window.count, stage: beat.stage, seed: 33)
                moves.append((start + air.delay, air.pose, 1, stageSpring))
            }
            let target = landedByKey[item.key] ?? sunk(item, bin: bin)
            let landDelay = Self.landingDelay(target.depth)
            moves.append((landAt + landDelay, target.pose, target.opacity, landSpring))
            let now = Self.follow(from: (entry.pose, entry.opacity), moves: moves, at: time)
            entry.pose = now.pose
            entry.opacity = now.opacity
            entry.depth = nil
            entry.z = time < landAt + landDelay ? 100 + now.pose.z * 40 : target.z
            entry.brightness = time < landAt ? -0.001 : target.brightness
            out.append(entry)
        }
        // Records coming into view drop in from above as the rest land.
        for var entry in landed where !window.contains(where: { $0.key == entry.id }) {
            let at = landAt + Self.landingDelay(entry.depth)
            guard time > landAt else { continue }
            var start = entry.pose
            start.y += 0.25
            let now = Self.follow(from: (start, 0), moves: [(at, entry.pose, entry.opacity, landSpring)],
                                  at: time)
            entry.pose = now.pose
            entry.opacity = now.opacity
            out.append(entry)
        }
        return out
    }

    /// Landing after a shuffle: the back of the crate first.
    private static func landingDelay(_ depth: Int?) -> Double {
        guard let depth else { return 0 }
        return 0.035 * Double(max(depthBehind - 1 - depth, 0))
    }

    /// Where a record is `time` in, given the targets it's sent to (each
    /// from its moment on, by spring, from wherever it had got to).
    private static func follow(from start: (pose: RecordPose, opacity: Double),
                               moves: [(at: Double, pose: RecordPose, opacity: Double, spring: Spring)],
                               at time: Double) -> (pose: RecordPose, opacity: Double) {
        var pose = start.pose, velocity = RecordPose.zero
        var opacity = start.opacity, opacityVelocity = 0.0
        var current: (at: Double, pose: RecordPose, opacity: Double, spring: Spring)?
        var from = (pose: pose, opacity: opacity)
        func advance(to t: Double) {
            guard let move = current else { return }
            let dt = t - move.at
            let change = move.pose - from.pose, opacityChange = move.opacity - from.opacity
            pose = from.pose + move.spring.value(target: change, initialVelocity: velocity, time: dt)
            opacity = from.opacity + move.spring.value(target: opacityChange,
                                                       initialVelocity: opacityVelocity, time: dt)
            velocity = move.spring.velocity(target: change, initialVelocity: velocity, time: dt)
            opacityVelocity = move.spring.velocity(target: opacityChange,
                                                   initialVelocity: opacityVelocity, time: dt)
        }
        for move in moves where move.at <= time {
            advance(to: move.at)
            from = (pose, opacity)
            current = move
        }
        advance(to: time)
        return (pose, min(max(opacity, 0), 1))
    }

    // MARK: Chrome

    private var footer: some View {
        Group {
            if let notice = model.notice {
                Text(notice)
                    .foregroundStyle(Color(red: 1.0, green: 0.62, blue: 0.42))
            } else {
                Text(hint).foregroundStyle(.white.opacity(0.32))
            }
        }
        .font(.system(size: 10, weight: .medium))
        .kerning(0.4)
    }

    private var hint: String {
        if model.inTheAir { return "shuffling the crate…" }
        if model.pull == .none, let divider = model.hoveredDivider {
            return dividerHint(divider)
        }
        return switch model.pull {
        case .out: "esc or click outside to put it back"
        case .holding: "swipe or ↑ ↓ to pick a spot · click the open record or ⏎ to slot it in · esc to cancel"
        default: "swipe down or ↓ to flip forward · click the open record to pull it out · esc to close"
        }
    }

    private func header(count: Int, focus: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("UP NEXT")
                .font(.system(size: 12, weight: .heavy, design: .monospaced))
                .kerning(2.5)
                .foregroundStyle(.white.opacity(0.75))
            if !state.queue.isEmpty {
                let upcoming = max(state.queue.count - 1 - max(state.queueCurrentIndex, 0), 0)
                Text("\(upcoming) record\(upcoming == 1 ? "" : "s") to go · \(min(focus + 1, count)) of \(count)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.4))
            }
            Spacer()
            Button(action: onClose) {
                HStack(spacing: 5) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                    Text("Close crate")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(.white.opacity(0.85))
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(Capsule().fill(.white.opacity(0.10)))
            }
            .buttonStyle(.plain)
        }
    }

    private static let ink = Color(red: 0.16, green: 0.10, blue: 0.06)

    /// The paper label tacked on the bin's front: the open record — or,
    /// while holding one, where it would slot in.
    private func wallLabel(list: [QueueItem], focus: Int) -> some View {
        HStack(spacing: 8) {
            if model.pull == .holding {
                switch model.slotTarget {
                case .before(let item):
                    labelBadge("SLOT IN BEFORE", Color(red: 0.22, green: 0.48, blue: 0.30))
                    labelLine(item.title, bold: true)
                case .end:
                    labelBadge("SLOT IN AT THE END", Color(red: 0.22, green: 0.48, blue: 0.30))
                    labelLine("after everything you queued", bold: false)
                case .invalid(let reason):
                    labelBadge("CAN'T GO HERE", Color(white: 0.45))
                    labelLine(reason, bold: false)
                }
            } else if list.indices.contains(focus) {
                let item = list[focus]
                let byline = [item.artist, item.duration].filter { !$0.isEmpty }.joined(separator: " · ")
                // Drop the byline, then the badge, before cutting the title.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        badge(for: item)
                        labelLine(item.title, bold: true).fixedSize()
                        labelLine(byline, bold: false).fixedSize()
                    }
                    HStack(spacing: 8) {
                        badge(for: item)
                        labelLine(item.title, bold: true).fixedSize()
                    }
                    labelLine(item.title, bold: true)
                }
            } else {
                labelLine(state.queueLoaded
                          ? "Nothing queued — play something and autoplay stacks records here."
                          : "digging through the crate…", bold: false)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 2)
                .fill(Color(red: 0.93, green: 0.89, blue: 0.80))
                .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
        )
        .rotationEffect(.degrees(-1.5))
    }

    private func labelLine(_ text: String, bold: Bool) -> some View {
        Text(text)
            .font(.system(size: bold ? 13 : 10.5, weight: bold ? .bold : .regular, design: .serif))
            .foregroundStyle(Self.ink.opacity(bold ? 1 : 0.7))
            .lineLimit(1)
    }

    private func labelBadge(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.system(size: 8, weight: .heavy, design: .monospaced))
            .kerning(1.4)
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(color))
            .fixedSize()
    }

    private func badge(for item: QueueItem) -> some View {
        Group {
            if item.current { labelBadge("NOW SPINNING", Color(red: 0.80, green: 0.25, blue: 0.18)) }
            else if isPlayed(item) { labelBadge("PLAYED", Color(white: 0.45)) }
            else if item.autoplay { labelBadge("AUTOPLAY", Color(red: 0.25, green: 0.42, blue: 0.62)) }
            else { labelBadge("UP NEXT", Color(red: 0.22, green: 0.48, blue: 0.30)) }
        }
    }

    // MARK: Open record's title card

    /// The open record, readable at a glance beside the bin.
    private func focusCard(_ item: QueueItem, position: Int, count: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            badge(for: item)
            Text(item.title)
                .font(.system(size: 30, weight: .bold, design: .serif))
                .foregroundStyle(.white)
                .lineLimit(3)
                .minimumScaleFactor(0.6)
            if !item.artist.isEmpty {
                Text(item.artist)
                    .font(.system(size: 16, design: .serif))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(2)
            }
            Text([item.duration, "\(position + 1) of \(count)"]
                .filter { !$0.isEmpty }.joined(separator: "  ·  "))
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(.white.opacity(0.45))
            Text("click it or ⏎ to pull it out")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.3))
                .padding(.top, 6)
        }
        .id(item.key)
        .transition(.opacity)
        .animation(.easeOut(duration: 0.15), value: item.key)
    }

    // MARK: Pulled-out details

    private func details(_ item: QueueItem, bin: CrateBin) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            badge(for: item)
            Text(item.title)
                .font(.system(size: 26, weight: .bold, design: .serif))
                .foregroundStyle(.white)
                .lineLimit(3)
                .minimumScaleFactor(0.6)
            if !item.artist.isEmpty {
                Text(item.artist)
                    .font(.system(size: 15, design: .serif))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(2)
            }
            if !item.duration.isEmpty {
                Text(item.duration)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.45))
            }
            HStack(spacing: 10) {
                pillButton(item.current ? "Back to the deck" : "Play now",
                           symbol: item.current ? "opticaldisc.fill" : "play.fill",
                           primary: true) { model.play() }
                pillButton("Put back", symbol: nil, primary: false) { model.putBack() }
            }
            .padding(.top, 8)
            if model.canRearrange(item) {
                HStack(spacing: 14) {
                    textButton("Play next", symbol: "text.line.first.and.arrowtriangle.forward") {
                        model.playNext()
                    }
                    textButton("Move in crate…", symbol: "arrow.up.arrow.down") { model.startMove() }
                    textButton("Remove", symbol: "minus.circle") { model.remove() }
                }
                .padding(.top, 2)
            } else if item.autoplay {
                Text("An autoplay pick — YouTube Music chooses where it goes.")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.4))
            }
        }
        .frame(width: bin.detailsWidth, alignment: .leading)
        .position(x: bin.detailsOrigin.x + bin.detailsWidth / 2, y: bin.detailsOrigin.y)
    }

    /// Beside the bin while holding a record: slot it in / cancel.
    private var slotControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Group {
                switch model.slotTarget {
                case .before(let item): Text("Slot in before\n").foregroundStyle(.white.opacity(0.5))
                    + Text(item.title).foregroundStyle(.white).bold()
                case .end: Text("Slot in at the end\n").foregroundStyle(.white.opacity(0.5))
                    + Text("after everything you queued").foregroundStyle(.white)
                case .invalid(let reason): Text("Can't go here\n").foregroundStyle(.white.opacity(0.5))
                    + Text(reason).foregroundStyle(.white.opacity(0.75))
                }
            }
            .font(.system(size: 14, design: .serif))
            .lineLimit(3)
            .frame(width: 200, alignment: .leading)
            pillButton("Slot it in here", symbol: "arrow.down.to.line", primary: true) {
                model.slotIn()
            }
            .disabled(!model.slotTarget.isValid)
            .opacity(model.slotTarget.isValid ? 1 : 0.4)
            pillButton("Cancel", symbol: nil, primary: false) { model.cancelMove() }
        }
    }

    private func pillButton(_ title: String, symbol: String?, primary: Bool,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 11, weight: .bold))
                }
                Text(title).font(.system(size: 12, weight: primary ? .bold : .semibold))
            }
            .foregroundStyle(primary ? .black : .white.opacity(0.85))
            .padding(.horizontal, primary ? 16 : 14)
            .frame(height: 32)
            .background(Capsule().fill(primary ? .white.opacity(0.9) : .white.opacity(0.10)))
        }
        .buttonStyle(.plain)
    }

    private func textButton(_ title: String, symbol: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 10, weight: .semibold))
                Text(title).font(.system(size: 11.5, weight: .semibold))
            }
            .foregroundStyle(.white.opacity(0.7))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - The bin (geometry, poses, where things go on screen)

private struct CrateBin {
    let size: CGSize
    let camera: CrateCamera

    // Bin and record placement, in record sizes.
    static let gapBehind = 0.05     // records packed behind the open one
    static let handGap = 0.12       // the gap your hand holds open
    static let gapFlipped = 0.035   // flipped records resting on each other
    static let restLean = 12.0      // packed records lean back a little
    static let openLean = 26.0      // the open one leans back further
    static let halfWidth = 0.6
    /// Far enough forward that the flipped records, leaning toward it
    /// backs up, rest inside the bin.
    static let frontZ = 1.12
    static let wallHeight = 0.2
    static let backHeight = 0.48
    static var backZ: Double {
        -(Double(QueueCrateView.depthBehind) * gapBehind + 0.14)
    }

    /// Pulled out: upright, facing you, raised and to the left of the bin.
    static let outPose = RecordPose(x: -0.95, y: 0.34, z: 0.7, tilt: CrateCamera.elevation,
                                    turn: -CrateCamera.yaw, spin: -3)
    /// Held beside the bin while picking a new spot for it.
    static let holdingPose = RecordPose(x: -1.22, y: 0.02, z: 0.6, tilt: CrateCamera.elevation,
                                        turn: -CrateCamera.yaw, spin: -8, scale: 0.7)

    init(size: CGSize) {
        self.size = size
        // Projections scale linearly with the record size (the camera
        // distance is in record sizes), so fit at size 1 and scale up.
        let unit = CrateCamera(size: 1, center: .zero)
        var points: [CGPoint] = []
        for x in [-Self.halfWidth, Self.halfWidth] {
            points.append(unit.project(x: x, y: 0, z: Self.frontZ))
            points.append(unit.project(x: x, y: Self.backHeight, z: Self.backZ))
        }
        points += unit.quad(Self.pose(depth: QueueCrateView.depthBehind - 1, pull: .none))
        points += unit.quad(Self.pose(depth: 0, pull: .none))
        let minX = points.map(\.x).min()!, maxX = points.map(\.x).max()!
        let minY = points.map(\.y).min()!, maxY = points.map(\.y).max()!
        // Header above, hint below; as big as the stage allows, a little
        // left of centre to leave room for the open record's title card.
        let topMargin: CGFloat = 78, bottomMargin: CGFloat = 26
        let fit = min((size.height - topMargin - bottomMargin) / (maxY - minY),
                      size.width * 0.5 / (maxX - minX))
        let recordSize = max(min(fit, size.height * 0.62), 60)
        camera = CrateCamera(size: recordSize,
                             center: CGPoint(x: size.width * 0.44 - (minX + maxX) / 2 * recordSize,
                                             y: size.height - bottomMargin - maxY * recordSize))
    }

    /// Where a record sits by its depth in the bin (0 = open, <0 = flipped
    /// toward you, >0 = packed behind). Only the open one is ever held.
    static func pose(depth: Int, pull: CrateModel.Pull) -> RecordPose {
        if depth > 0 {
            return RecordPose(z: -Double(depth) * gapBehind, tilt: restLean)
        }
        if depth < 0 {
            let n = Double(-depth)
            // Tipped well past the camera's line of sight, so their backs
            // face up at you; each a little flatter than the one behind.
            return RecordPose(z: handGap + (n - 1) * gapFlipped, tilt: -(64 + (n - 1) * 2))
        }
        switch pull {
        case .none, .holding: return RecordPose(tilt: openLean)
        case .lifting: return RecordPose(y: 0.45, z: 0.06, tilt: openLean * 0.6)
        case .out: return outPose
        }
    }

    func pose(depth: Int, pull: CrateModel.Pull) -> RecordPose { Self.pose(depth: depth, pull: pull) }

    /// Shuffling: record `index` (of `count`, front to back as they stood
    /// in the crate) in the air at `stage`, held up over the bin facing you
    /// like a hand of cards, and when it moves there. 1 gathered up in the
    /// order they stood · 2 cut into two piles · 3 riffled together · 4 cut
    /// again · 5 riffled and squared up.
    static func airPose(index: Int, count: Int, stage: Int,
                        seed: UInt64) -> (pose: RecordPose, delay: Double) {
        var generator = SeededGenerator(seed: seed)
        let firstRiffle = Array(0..<count).shuffled(using: &generator)
        let secondRiffle = Array(0..<count).shuffled(using: &generator)
        // Place in the stack: 0 nearest you.
        func stack(_ rank: Int, lift: Double = 0, spin: Double = 0) -> RecordPose {
            RecordPose(y: 0.40 + lift, z: 0.40 + 0.024 * Double(count - 1 - rank), tilt: 36, spin: spin)
        }
        switch stage {
        case 1:
            return (stack(index, spin: index.isMultiple(of: 2) ? -0.8 : 0.8), 0.02 * Double(index))
        case 2, 4:
            let rank = stage == 2 ? index : firstRiffle[index]
            let leftCount = (count + 1) / 2
            if rank < leftCount {
                return (RecordPose(x: -0.38, y: 0.44, z: 0.44 + 0.024 * Double(leftCount - 1 - rank),
                                   tilt: 38, turn: 8, spin: -7), 0.008 * Double(rank))
            }
            let q = rank - leftCount, rightCount = count - leftCount
            return (RecordPose(x: 0.34, y: 0.36, z: 0.40 + 0.024 * Double(rightCount - 1 - q),
                               tilt: 34, turn: -7, spin: 6), 0.008 * Double(q))
        case 3:
            let rank = firstRiffle[index]
            let odd = !rank.isMultiple(of: 2)
            // Riffled from the bottom of the stack up.
            return (stack(rank, lift: odd ? 0 : 0.012, spin: odd ? -1.8 : 1.8),
                    0.03 * Double(count - 1 - rank))
        default:
            let rank = secondRiffle[index]
            return (stack(rank), 0.03 * Double(count - 1 - rank))
        }
    }

    var wallLabelPoint: CGPoint {
        camera.project(x: 0, y: Self.wallHeight / 2, z: Self.frontZ)
    }

    var wallFaceWidth: CGFloat {
        let left = camera.project(x: -Self.halfWidth, y: Self.wallHeight / 2, z: Self.frontZ)
        let right = camera.project(x: Self.halfWidth, y: Self.wallHeight / 2, z: Self.frontZ)
        return hypot(right.x - left.x, right.y - left.y)
    }

    var wallFaceHeight: CGFloat {
        camera.project(x: 0, y: 0, z: Self.frontZ).y
            - camera.project(x: 0, y: Self.wallHeight, z: Self.frontZ).y
    }

    /// Right of the vinyl sliding out of the pulled-out sleeve.
    var detailsOrigin: CGPoint {
        let s = camera.size
        let vinylRight = s / 2 + s * RecordFace.vinylSlide + s * 0.48
        let x = camera.project(Self.outPose, u: vinylRight, v: s / 2).x + 28
        return CGPoint(x: x, y: camera.project(Self.outPose, u: s / 2, v: s / 2).y)
    }

    /// The open record's title card: right of the bin, level with it.
    var cardOrigin: CGPoint {
        let s = camera.size
        let right = camera.project(x: Self.halfWidth, y: 0.25, z: 0.1).x
        let mid = camera.project(Self.pose(depth: 0, pull: .none), u: s / 2, v: s / 2).y
        return CGPoint(x: right + 40, y: mid)
    }

    var cardWidth: CGFloat { min(size.width - cardOrigin.x - 34, 340) }

    var detailsWidth: CGFloat { max(min(size.width - detailsOrigin.x - 30, 380), 200) }

    var slotControlsPoint: CGPoint {
        let edge = camera.project(x: Self.halfWidth, y: 0.3, z: 0.2)
        return CGPoint(x: min(edge.x + 110, size.width - 90), y: edge.y)
    }

    /// The pulled-out record on screen, for the flight to the turntable.
    var dropOrigin: RecordDropOrigin {
        let s = camera.size
        let pose = Self.outPose
        let vinylX = s / 2 + s * RecordFace.vinylSlide
        let vinylLeft = camera.project(pose, u: vinylX - s * 0.48, v: s / 2)
        let vinylRight = camera.project(pose, u: vinylX + s * 0.48, v: s / 2)
        let left = camera.project(pose, u: 0, v: s / 2)
        let right = camera.project(pose, u: s, v: s / 2)
        return RecordDropOrigin(
            vinylCenter: camera.project(pose, u: vinylX, v: s / 2),
            vinylDiameter: hypot(vinylRight.x - vinylLeft.x, vinylRight.y - vinylLeft.y),
            sleeveCenter: camera.project(pose, u: s / 2, v: s / 2),
            sleeveSize: hypot(right.x - left.x, right.y - left.y),
            sleeveSpin: pose.spin)
    }
}

// MARK: - Bin drawing

private enum Wood {
    static let dark = Color(red: 0.10, green: 0.065, blue: 0.045)
    static let inside = Color(red: 0.20, green: 0.13, blue: 0.08)
    static let side = Color(red: 0.27, green: 0.17, blue: 0.10)
    static let front = Color(red: 0.42, green: 0.27, blue: 0.16)
    static let rim = Color(red: 0.60, green: 0.42, blue: 0.27)
}

/// Floor, back and side panels: everything behind the records.
private struct BinBackView: View {
    let bin: CrateBin

    var body: some View {
        Canvas { context, _ in
            let c = bin.camera
            let hw = CrateBin.halfWidth, fz = CrateBin.frontZ, bz = CrateBin.backZ
            let wh = CrateBin.wallHeight, bh = CrateBin.backHeight
            func face(_ pts: [(Double, Double, Double)], _ color: Color) {
                var path = Path()
                path.addLines(pts.map { c.project(x: $0.0, y: $0.1, z: $0.2) })
                path.closeSubpath()
                context.fill(path, with: .color(color))
                context.stroke(path, with: .color(.black.opacity(0.35)), lineWidth: 0.8)
            }
            face([(-hw, 0, bz), (hw, 0, bz), (hw, 0, fz), (-hw, 0, fz)], Wood.dark)
            face([(-hw, 0, bz), (hw, 0, bz), (hw, bh, bz), (-hw, bh, bz)], Wood.inside)
            face([(-hw, 0, bz), (-hw, bh, bz), (-hw, wh, fz), (-hw, 0, fz)], Wood.side)
            face([(hw, 0, bz), (hw, bh, bz), (hw, wh, fz), (hw, 0, fz)], Wood.side.opacity(0.85))
            // Lit top edges of the side panels.
            for x in [-hw, hw] {
                var rim = Path()
                rim.move(to: c.project(x: x, y: bh, z: bz))
                rim.addLine(to: c.project(x: x, y: wh, z: fz))
                context.stroke(rim, with: .color(Wood.rim), lineWidth: 2)
            }
        }
        .allowsHitTesting(false)
    }
}

/// The low front wall, in front of everything in the bin.
private struct BinFrontView: View {
    let bin: CrateBin

    var body: some View {
        Canvas { context, _ in
            let c = bin.camera
            let hw = CrateBin.halfWidth, fz = CrateBin.frontZ, wh = CrateBin.wallHeight
            let t = 0.05 // wall thickness
            func quad(_ pts: [(Double, Double, Double)]) -> Path {
                var path = Path()
                path.addLines(pts.map { c.project(x: $0.0, y: $0.1, z: $0.2) })
                path.closeSubpath()
                return path
            }
            let face = quad([(-hw, 0, fz + t), (hw, 0, fz + t), (hw, wh, fz + t), (-hw, wh, fz + t)])
            context.fill(face, with: .linearGradient(
                Gradient(colors: [Wood.front, Wood.front.opacity(0.75)]),
                startPoint: c.project(x: 0, y: wh, z: fz + t),
                endPoint: c.project(x: 0, y: 0, z: fz + t)))
            context.stroke(face, with: .color(.black.opacity(0.4)), lineWidth: 1)
            let top = quad([(-hw, wh, fz), (hw, wh, fz), (hw, wh, fz + t), (-hw, wh, fz + t)])
            context.fill(top, with: .color(Wood.rim))
        }
        .shadow(color: .black.opacity(0.5), radius: 10, y: 6)
        .allowsHitTesting(false)
    }
}

// MARK: - One record, projected

/// A record placed by the camera. Animatable, so every in-between frame is
/// projected for real — and shows the sleeve's back once it tips past the
/// point where the camera would see it.
private struct ProjectedRecord: View, @preconcurrency Animatable {
    var pose: RecordPose
    let camera: CrateCamera
    let item: QueueItem
    let vinylOut: Bool
    let played: Bool
    var pegged = false

    var animatableData: RecordPose {
        get { pose }
        set { pose = newValue }
    }

    var body: some View {
        RecordFace(item: item, size: camera.size, showBack: !camera.facesFront(pose),
                   vinylOut: vinylOut, played: played)
            .overlay(alignment: .topLeading) {
                ZStack {
                    if pegged {
                        RepeatPeg(size: camera.size)
                            .transition(.offset(y: -camera.size * 0.18).combined(with: .opacity))
                    }
                }
                .position(x: camera.size * 0.74, y: camera.size * 0.02)
                .animation(.spring(response: 0.36, dampingFraction: 0.55), value: pegged)
            }
            .frame(width: camera.size, height: camera.size)
            .projectionEffect(camera.transform(pose))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Interaction model

@MainActor
@Observable
final class CrateModel {
    enum Pull {
        case none
        /// Rising straight up out of the crate (or sinking back into it).
        case lifting
        /// Out in front of the crate, details beside it.
        case out
        /// Held beside the crate while you flip to a spot to slot it in.
        case holding
    }

    enum SlotTarget {
        case before(QueueItem)
        /// The end of the listener's own queue (before any autoplay picks).
        case end
        case invalid(String)

        var isValid: Bool { if case .invalid = self { false } else { true } }
    }

    private(set) var pull: Pull
    /// The front record of the crate, by queue key (nil = the song playing).
    private(set) var focusKey: String?
    /// The record in your hands (pulled out, or held while moving it).
    private(set) var heldKey: String?
    /// Holding: flipped past the last record (the empty slot at the back).
    private(set) var focusAtEnd = false
    /// A short message in the footer (a refused edit), cleared after a while.
    private(set) var notice: String?
    /// "Play now": the deck has taken the record (it flies to the turntable).
    private(set) var handedOff = false
    /// Where the pulled-out record is on screen, for that flight.
    @ObservationIgnored var playOrigin: RecordDropOrigin?

    @ObservationIgnored private let state: PlayerState
    @ObservationIgnored private let commands: PlayerController
    @ObservationIgnored private let onClose: () -> Void
    @ObservationIgnored private let onPlay: (QueueItem, RecordDropOrigin?) -> Void
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var scrollAccumulator: CGFloat = 0
    @ObservationIgnored private var pullTask: Task<Void, Never>?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?

    /// Shuffling: the records in the air (front to back, as they stood)
    /// and how far the shuffle has got: 1 gathered up out of the crate,
    /// 2 cut, 3 riffled, 4 cut again, 5 squared up (waiting for YouTube
    /// Music's new order). nil when they're all in the crate.
    struct ShuffleRun: Equatable {
        var window: [QueueItem]
        var stage: Int
        var seed: UInt64
    }

    private(set) var shuffleRun: ShuffleRun?
    /// The records that were in the air, while they drop back in: any not
    /// on view any more sink to the back of the crate.
    private(set) var landingFrom: [QueueItem] = []

    /// Records are up out of the crate (the open record's card steps aside).
    var inTheAir: Bool {
        shuffleRun != nil || (debugShuffleTime.map { $0 > 0 && $0 < Self.debugLandingTime } ?? false)
    }
    /// Bumped for each staggered move (a shuffle stage, the landing): each
    /// record then moves with its own delay.
    private(set) var motionTick = 0
    /// The shuffled records are dropping back into the crate.
    private(set) var landing = false
    /// Bumped for each jolt through the records.
    private(set) var nudgeTick = 0
    enum NudgeKind { case wave, hop }
    private(set) var nudgeKind = NudgeKind.wave
    private(set) var hoveredDivider: CrateDivider?
    private(set) var pressedDivider: CrateDivider?
    @ObservationIgnored private var trickTask: Task<Void, Never>?
    @ObservationIgnored private var pressTask: Task<Void, Never>?
    /// Snapshot/debug: the shuffle held this long after it started (with
    /// the queue as it stood before it), and a jolt held this long in. The
    /// statics let one run render a film, frame by frame.
    @ObservationIgnored private(set) var debugShuffleTime: Double?
    @ObservationIgnored private(set) var debugOriginalQueue: [QueueItem] = []
    @ObservationIgnored private(set) var debugNudgeTime: Double?
    static var debugClock: (shuffle: Double?, nudge: Double?) = (nil, nil)
    private static var debugQueueBeforeShuffle: [QueueItem]?
    nonisolated static var debugLandingTime: Double {
        Double(shuffleBeats.map(\.ms).reduce(0, +)) / 1000
    }

    init(state: PlayerState, commands: PlayerController, initialPull: Pull,
         onClose: @escaping () -> Void,
         onPlay: @escaping (QueueItem, RecordDropOrigin?) -> Void) {
        self.state = state
        self.commands = commands
        self.onClose = onClose
        self.onPlay = onPlay
        self.pull = initialPull
        // Snapshot/debug: start with a record already in hand.
        let queue = state.queue
        switch initialPull {
        case .out where !queue.isEmpty:
            heldKey = queue[min(max(state.queueCurrentIndex + 1, 0), queue.count - 1)].key
            focusKey = heldKey
        case .holding where queue.count > 3:
            let held = min(max(state.queueCurrentIndex + 1, 0), queue.count - 1)
            heldKey = queue[held].key
            focusKey = queue.indices.contains(held + 3) ? queue[held + 3].key : nil
        default:
            self.pull = .none
            // Snapshot/debug: open the crate at another record.
            if let raw = ProcessInfo.processInfo.environment["VINYL33_SNAPSHOT_FOCUS"],
               let index = Int(raw), queue.indices.contains(index) {
                focusKey = queue[index].key
            }
            prepareDebugTricks()
        }
    }

    // MARK: What's where

    /// The records standing in the crate: all of the queue, minus the one
    /// in your hand while you hold it beside the crate.
    var crateList: [QueueItem] {
        pull == .holding ? state.queue.filter { $0.key != heldKey } : state.queue
    }

    var heldItem: QueueItem? {
        guard let heldKey else { return nil }
        return state.queue.first { $0.key == heldKey }
    }

    /// Index of the front record in `crateList` (== its count at the end
    /// slot while holding).
    var focusIndex: Int {
        let list = crateList
        if pull == .holding, focusAtEnd { return list.count }
        guard !list.isEmpty else { return 0 }
        if let focusKey, let index = list.firstIndex(where: { $0.key == focusKey }) {
            return index
        }
        let current = list.firstIndex(where: \.current) ?? 0
        return min(current, list.count - 1)
    }

    /// Queued by the listener and not the one spinning: YTM lets those move.
    func canRearrange(_ item: QueueItem) -> Bool {
        !item.current && !item.autoplay && PlayerController.isValidVideoId(item.videoId)
    }

    /// Where the held record would go: before the crate's front record.
    var slotTarget: SlotTarget {
        let list = crateList
        let focus = focusIndex
        let current = list.firstIndex(where: \.current) ?? -1
        guard list.indices.contains(focus) else {
            return list.contains(where: \.autoplay)
                ? .invalid("autoplay picks are YouTube Music's — slot it before them")
                : .end
        }
        let front = list[focus]
        if focus <= current {
            return .invalid("already played — slot it after the one spinning")
        }
        if front.autoplay {
            let firstAutoplay = focus == 0 || !list[focus - 1].autoplay
            return firstAutoplay
                ? .end
                : .invalid("autoplay picks are YouTube Music's — slot it before them")
        }
        return .before(front)
    }

    // MARK: Flipping

    private static let flipAnimation = Animation.spring(response: 0.42, dampingFraction: 0.8)

    func flip(by delta: Int) {
        guard pull == .none || pull == .holding, shuffleRun == nil else { return }
        let list = crateList
        guard !list.isEmpty else { return }
        // Holding: one extra slot past the last record (the back of the crate).
        let last = pull == .holding ? list.count : list.count - 1
        let target = min(max(focusIndex + delta, 0), last)
        guard target != focusIndex else { return }
        withAnimation(Self.flipAnimation) { focus(on: target, in: list) }
    }

    private func focus(on index: Int, in list: [QueueItem]) {
        if list.indices.contains(index) {
            focusKey = list[index].key
            focusAtEnd = false
        } else {
            focusAtEnd = true
        }
    }

    func recordTapped(key: String) {
        let list = crateList
        switch pull {
        case .none:
            guard let index = list.firstIndex(where: { $0.key == key }) else { return }
            if index == focusIndex {
                pullOut()
            } else {
                withAnimation(Self.flipAnimation) { focus(on: index, in: list) }
            }
        case .holding:
            if key == heldKey { cancelMove(); return }
            guard let index = list.firstIndex(where: { $0.key == key }) else { return }
            if index == focusIndex {
                slotIn()
            } else {
                withAnimation(Self.flipAnimation) { focus(on: index, in: list) }
            }
        case .out, .lifting:
            break
        }
    }

    /// A click in the bin: on a record (topmost under the pointer), or on
    /// nothing.
    func tapped(key: String?) {
        guard shuffleRun == nil else { return }
        if let key {
            if pull == .out {
                if key != heldKey { putBack() }
            } else {
                recordTapped(key: key)
            }
        } else {
            backgroundTapped()
        }
    }

    func backgroundTapped() {
        switch pull {
        case .out: putBack()
        case .holding: cancelMove()
        default: break
        }
    }

    // MARK: Pulling out / putting back

    /// Up out of the crate first (behind the wall), then out to the front.
    func pullOut() {
        let list = crateList
        guard pull == .none, shuffleRun == nil, list.indices.contains(focusIndex) else { return }
        heldKey = list[focusIndex].key
        focusKey = heldKey
        pullTask?.cancel()
        pullTask = Task { @MainActor [weak self] in
            withAnimation(.easeOut(duration: 0.26)) { self?.pull = .lifting }
            try? await Task.sleep(for: .milliseconds(240))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.55, dampingFraction: 0.78)) { self?.pull = .out }
        }
    }

    /// Back into the crate — at its (possibly new) place, which must
    /// already be the front of the crate (focusKey == heldKey).
    func putBack() {
        guard pull == .out || pull == .holding else { return }
        pullTask?.cancel()
        pullTask = Task { @MainActor [weak self] in
            withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { self?.pull = .lifting }
            try? await Task.sleep(for: .milliseconds(380))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.22)) { self?.pull = .none }
            self?.heldKey = nil
        }
    }

    // MARK: Rearranging

    /// Hold the pulled-out record beside the crate and flip to a new spot.
    func startMove() {
        guard pull == .out, let held = heldItem, canRearrange(held) else { return }
        let queue = state.queue
        let index = queue.firstIndex { $0.key == held.key } ?? 0
        withAnimation(.spring(response: 0.55, dampingFraction: 0.8)) {
            // Start at its own spot: the record that was behind it.
            if queue.indices.contains(index + 1) {
                focusKey = queue[index + 1].key
                focusAtEnd = false
            } else {
                focusAtEnd = true
            }
            pull = .holding
        }
    }

    func cancelMove() {
        guard pull == .holding, heldKey != nil else { return }
        withAnimation(.spring(response: 0.55, dampingFraction: 0.8)) {
            focusKey = heldKey
            focusAtEnd = false
            pull = .out
        }
    }

    /// Drop the held record into the crate in front of the front record.
    func slotIn() {
        guard pull == .holding, let held = heldItem else { return }
        let beforeKey: String?
        switch slotTarget {
        case .before(let item): beforeKey = item.key
        case .end: beforeKey = nil
        case .invalid: return
        }
        moveHeld(held, before: beforeKey)
    }

    /// Right after the song spinning now.
    func playNext() {
        guard pull == .out, let held = heldItem, canRearrange(held) else { return }
        let queue = state.queue.filter { $0.key != held.key }
        let current = queue.firstIndex(where: \.current) ?? -1
        let next = queue.indices.contains(current + 1) ? queue[current + 1] : nil
        moveHeld(held, before: next.flatMap { $0.autoplay ? nil : $0.key })
    }

    /// Reorder locally at once (so the record drops into its new spot),
    /// then have YouTube Music do the same; its next read confirms it.
    private func moveHeld(_ held: QueueItem, before beforeKey: String?) {
        var queue = state.queue
        guard let from = queue.firstIndex(where: { $0.key == held.key }) else { return }
        queue.remove(at: from)
        let to = beforeKey.flatMap { key in queue.firstIndex { $0.key == key } }
            ?? queue.firstIndex(where: \.autoplay) ?? queue.count
        queue.insert(held, at: to)
        withAnimation(Self.flipAnimation) {
            state.queue = queue
            state.queueCurrentIndex = queue.firstIndex(where: \.current) ?? -1
            focusKey = held.key
            focusAtEnd = false
        }
        putBack()
        Task { [commands, weak self] in
            let result = await commands.moveInQueue(key: held.key, before: beforeKey)
            self?.report(result, doing: "move it")
        }
    }

    func remove() {
        guard pull == .out, let held = heldItem, canRearrange(held) else { return }
        var queue = state.queue
        guard let index = queue.firstIndex(where: { $0.key == held.key }) else { return }
        queue.remove(at: index)
        pullTask?.cancel()
        withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
            state.queue = queue
            state.queueCurrentIndex = queue.firstIndex(where: \.current) ?? -1
            focusKey = queue.indices.contains(index) ? queue[index].key : queue.last?.key
            focusAtEnd = false
            heldKey = nil
            pull = .none
        }
        Task { [commands, weak self] in
            let result = await commands.removeFromQueue(key: held.key)
            self?.report(result, doing: "remove it")
        }
    }

    private func report(_ result: WebBridge.QueueEdit, doing action: String) {
        switch result {
        case .done: return
        case .failed: show("YouTube Music didn't take that — couldn't \(action).")
        case .unsupported: show("This YouTube Music version doesn't let the crate \(action).")
        }
    }

    private func show(_ message: String) {
        notice = message
        noticeTask?.cancel()
        noticeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }

    /// Play the pulled-out record: YouTube Music starts loading it at once
    /// while the deck takes the vinyl out of the sleeve and onto the
    /// turntable (covering the wait). For the one spinning now, just go
    /// back to the deck.
    func play() {
        guard pull == .out, !handedOff, let item = heldItem else { return }
        if item.current {
            if !state.isPlaying { commands.playPause() }
            onClose()
            return
        }
        commands.playFromQueue(item)
        handedOff = true
        onPlay(item, playOrigin)
    }

    // MARK: Shuffle / repeat (the dividers at the back of the crate)

    func hoverDivider(_ divider: CrateDivider, _ inside: Bool) {
        if inside {
            if hoveredDivider != divider { hoveredDivider = divider }
        } else if hoveredDivider == divider {
            hoveredDivider = nil
        }
    }

    /// A tab clicked: it dips under your finger, and YouTube Music's own
    /// button is pressed (the crate acts out the change when it comes).
    func pressDivider(_ divider: CrateDivider) {
        guard pull == .none, shuffleRun == nil else { return }
        pressedDivider = divider
        pressTask?.cancel()
        pressTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            self?.pressedDivider = nil
        }
        switch divider {
        case .shuffle: commands.toggleShuffle()
        case .repeatMode: commands.cycleRepeat()
        }
    }

    /// Shuffle switched (here or in the web player): the records come up
    /// out of the crate, get cut and riffled twice in the air, and drop back
    /// in YouTube Music's new order (the same records stay open).
    func shuffleCrate() {
        guard pull == .none, shuffleRun == nil else { return }
        let window = Self.window(of: crateList, focus: focusIndex)
        guard window.count > 1 else { return }
        let before = state.queue.map(\.key)
        let seed = UInt64.random(in: 1...UInt64.max)
        trickTask?.cancel()
        trickTask = Task { @MainActor [weak self] in
            for (stage, ms) in Self.shuffleBeats {
                guard let self, !Task.isCancelled else { return }
                withAnimation(.spring(response: 0.34, dampingFraction: 0.8)) {
                    self.motionTick += 1
                    self.shuffleRun = ShuffleRun(window: window, stage: stage, seed: seed)
                }
                try? await Task.sleep(for: .milliseconds(ms))
            }
            // Squared up: give YouTube Music's new order a moment to arrive.
            for _ in 0..<12 {
                guard let self, !Task.isCancelled else { return }
                if self.state.queue.map(\.key) != before { break }
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard let self, !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.46, dampingFraction: 0.8)) {
                self.landing = true
                self.landingFrom = window
                self.motionTick += 1
                self.shuffleRun = nil
            }
            try? await Task.sleep(for: .milliseconds(900))
            self.landing = false
            self.landingFrom = []
        }
    }

    /// Repeat switched: all sends a riffle round the whole crate; one flips
    /// to the record spinning, which hops as the peg clips on.
    func repeatChanged(to mode: PlayerState.RepeatMode) {
        guard pull == .none, shuffleRun == nil else { return }
        switch mode {
        case .all:
            nudgeKind = .wave
            nudgeTick += 1
        case .one:
            let onCurrent = crateList.indices.contains(focusIndex) && crateList[focusIndex].current
            if !onCurrent {
                withAnimation(Self.flipAnimation) {
                    focusKey = nil
                    focusAtEnd = false
                }
            }
            nudgeKind = .hop
            trickTask?.cancel()
            trickTask = Task { @MainActor [weak self] in
                if !onCurrent { try? await Task.sleep(for: .milliseconds(320)) }
                guard let self, !Task.isCancelled else { return }
                self.nudgeTick += 1
            }
        case .off, .unavailable:
            break
        }
    }

    /// The shuffle's beats: each stage, and how long it holds before the next.
    nonisolated static let shuffleBeats: [(stage: Int, ms: Int)] =
        [(1, 460), (2, 300), (3, 440), (4, 280), (5, 420)]

    /// The records a shuffle lifts: the ones on view around the open one.
    nonisolated static func window(of list: [QueueItem], focus: Int) -> [QueueItem] {
        guard !list.isEmpty else { return [] }
        let lower = max(focus - QueueCrateView.depthFront, 0)
        let upper = min(focus + QueueCrateView.depthBehind - 1, list.count - 1)
        return lower <= upper ? Array(list[lower...upper]) : []
    }

    /// VINYL33_SNAPSHOT_SHUFFLE_TIME = seconds into a shuffle (past the
    /// landing the crate holds a made-up new order);
    /// VINYL33_SNAPSHOT_NUDGE = wave:<s> | hop:<s> holds a jolt that long in.
    private func prepareDebugTricks() {
        let env = ProcessInfo.processInfo.environment
        let shuffleTime = Self.debugClock.shuffle
            ?? env["VINYL33_SNAPSHOT_SHUFFLE_TIME"].flatMap(Double.init)
        if let shuffleTime {
            let original = Self.debugQueueBeforeShuffle ?? state.queue
            Self.debugQueueBeforeShuffle = original
            debugShuffleTime = shuffleTime
            debugOriginalQueue = original
            var queue = original
            if shuffleTime >= Self.debugLandingTime {
                // Upcoming songs in a fixed shuffled order; played ones and
                // the one spinning stay put.
                let current = max(original.firstIndex(where: \.current) ?? 0, 0)
                var rest = Array(queue[(current + 1)...])
                var generator = SeededGenerator(seed: 33)
                rest.shuffle(using: &generator)
                queue.replaceSubrange((current + 1)..., with: rest)
            }
            if state.queue != queue { state.queue = queue }
        }
        if let raw = env["VINYL33_SNAPSHOT_NUDGE"] {
            let parts = raw.split(separator: ":")
            nudgeKind = parts.first == "hop" ? .hop : .wave
            debugNudgeTime = Self.debugClock.nudge ?? (parts.count > 1 ? Double(parts[1]) : 0.3)
        }
    }

    // MARK: Scroll wheel / trackpad and keys

    func installMonitor() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .keyDown]) { [weak self] event in
            // Local monitors run on the main thread. Only the verdict
            // crosses the isolation boundary (NSEvent isn't Sendable).
            nonisolated(unsafe) let unsafeEvent = event
            let used = MainActor.assumeIsolated {
                self?.handle(unsafeEvent) ?? false
            }
            return used ? nil : event
        }
    }

    func removeMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        pullTask?.cancel()
        noticeTask?.cancel()
        trickTask?.cancel()
        pressTask?.cancel()
    }

    /// True when the crate used the event.
    private func handle(_ event: NSEvent) -> Bool {
        // Only the deck's own window: the mini player / pill / notch are
        // panels, and the deck stays alive (hidden) while they're up.
        guard let window = event.window, window.isVisible, !(window is NSPanel) else {
            return false
        }
        switch event.type {
        case .scrollWheel:
            return scroll(event)
        case .keyDown:
            switch event.keyCode {
            case 125, 124: flip(by: 1); return true   // ↓ →
            case 126, 123: flip(by: -1); return true  // ↑ ←
            case 36, 76:                               // return / enter
                switch pull {
                case .none: pullOut()
                case .out: play()
                case .holding: slotIn()
                case .lifting: break
                }
                return true
            case 53:                                   // esc
                switch pull {
                case .none: onClose()
                case .out: putBack()
                case .holding: cancelMove()
                case .lifting: break
                }
                return true
            default: return false
            }
        default:
            return false
        }
    }

    /// Swiping down (or wheeling down) tips the front record toward you —
    /// the way your fingers move — revealing the next one.
    private func scroll(_ event: NSEvent) -> Bool {
        guard abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX) else { return false }
        // The physical motion (positive = fingers / wheel moving down,
        // toward you), whatever the natural-scrolling setting.
        let dy = event.isDirectionInvertedFromDevice ? event.scrollingDeltaY : -event.scrollingDeltaY
        // Momentum after a trackpad flick would flip on and on: one flick,
        // the records under your fingers only.
        if !event.momentumPhase.isEmpty { return true }
        if event.hasPreciseScrollingDeltas {
            if event.phase == .began { scrollAccumulator = 0 }
            scrollAccumulator += dy
            let threshold: CGFloat = 26
            while abs(scrollAccumulator) >= threshold {
                let down = scrollAccumulator > 0
                flip(by: down ? 1 : -1)
                scrollAccumulator -= down ? threshold : -threshold
            }
        } else if dy != 0 {
            flip(by: dy > 0 ? 1 : -1) // mouse wheel: one notch, one record
        }
        return true
    }
}
