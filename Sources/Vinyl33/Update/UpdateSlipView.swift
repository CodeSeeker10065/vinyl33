import SwiftUI

/// What an update brings, printed on a slip of paper hung from the Update
/// pill, with the button that installs it.
struct UpdateSlipView: View {
    let updates: UpdateChecker
    let release: UpdateChecker.Release
    /// How tall it may get (above the bottom bar): a longer list scrolls.
    let room: CGFloat

    private var slip: UpdateSlip { updates.slip }
    nonisolated static let width: CGFloat = 360

    var body: some View {
        SlipLayout(room: room - Self.top - Self.bottom) {
            heading
            list
            footer
        }
        .padding(.horizontal, 24)
        .padding(.top, Self.top)
        .padding(.bottom, Self.bottom)
        .frame(width: Self.width, alignment: .leading)
        .foregroundStyle(CrateInk.ink)
        .background {
            RoundedRectangle(cornerRadius: 2)
                .fill(Self.paper)
                .shadow(color: .black.opacity(0.5), radius: 2.5, y: 2)
                .shadow(color: .black.opacity(0.6), radius: 23, y: 18)
        }
        .contentShape(Rectangle())
        .onTapGesture {} // not through to the sleeve behind it
        .modifier(SlipSwing(swing: slip.swing, fold: slip.fold, plain: slip.reduceMotion))
        .allowsHitTesting(!slip.isFolding)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { slip.frame = $0 }
        .onAppear { slip.swingDown() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("What's new in \(release.version)")
    }

    private static let top: CGFloat = 22
    private static let bottom: CGFloat = 18
    /// `CrateInk.paper`, catching a little light.
    private static let paper = LinearGradient(
        stops: [.init(color: Color(red: 0.90, green: 0.85, blue: 0.75), location: 0),
                .init(color: Color(red: 0.95, green: 0.92, blue: 0.84), location: 0.35),
                .init(color: Color(red: 0.92, green: 0.87, blue: 0.78), location: 1)],
        startPoint: UnitPoint(x: 0, y: 0.42), endPoint: UnitPoint(x: 1, y: 0.58))

    /// "4 new things to try".
    static func title(_ count: Int) -> String {
        switch count {
        case 0: "A new version is ready"
        case 1: "One new thing to try"
        default: "\(count) new things to try"
        }
    }

    // MARK: Its parts

    private var heading: some View {
        VStack(alignment: .leading, spacing: 0) {
            LabelBadge(text: "COMING IN \(release.version)", color: CrateInk.red, size: 10, room: 1.45)
            Text(verbatim: Self.title(release.notes.count))
                .font(.system(size: 26, weight: .heavy, design: .serif))
                .kerning(-0.3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
            if !release.notes.isEmpty {
                Rectangle().frame(height: 1.5).padding(.top, 12)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var list: some View {
        if release.notes.isEmpty {
            Text("What's in it is on the release page.")
                .font(.system(size: 13, design: .serif))
                .foregroundStyle(CrateInk.ink.opacity(0.82))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
                .padding(.bottom, Self.fade)
        } else if slip.isStill {
            // An offscreen render doesn't draw what's in a scroll view.
            features
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
                .mask { foot }
        } else {
            ScrollView { features }
                .scrollBounceBehavior(.basedOnSize)
                .mask { foot }
        }
    }

    /// The space under the last feature, where a longer list fades out.
    private static let fade: CGFloat = 16

    private var foot: some View {
        VStack(spacing: 0) {
            Rectangle()
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: Self.fade)
        }
    }

    private var features: some View {
        VStack(alignment: .leading, spacing: 9) {
            // (Verbatim: text from the internet is never read as markdown.)
            ForEach(Array(release.notes.enumerated()), id: \.offset) { _, note in
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: note.title)
                        .font(.system(size: 15, weight: .bold, design: .serif))
                    Text(verbatim: note.line)
                        .font(.system(size: 13, design: .serif))
                        .lineSpacing(1.5)
                        .foregroundStyle(CrateInk.ink.opacity(0.82))
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 12)
        .padding(.bottom, Self.fade)
    }

    private var footer: some View {
        let installs = updates.installable != nil
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                if installs {
                    pill("Install and Relaunch", primary: true) { updates.install() }
                } else {
                    pill("Open Release Page", primary: true) { updates.openRelease() }
                }
                pill("Later", primary: false) {}
            }
            if installs, release.notes.isEmpty {
                pill("Open Release Page", primary: false) { updates.openRelease() }
                    .padding(.top, 8)
            }
            Text(verbatim: "You have \(UpdateChecker.currentVersion). "
                 + (installs ? "The music stops while it installs." : "The new version is there to download."))
                .font(.system(size: 12, design: .serif))
                .foregroundStyle(CrateInk.ink.opacity(0.7))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
            if installs, !release.notes.isEmpty {
                Button {
                    updates.openRelease()
                    slip.foldAway()
                } label: {
                    Text("Open the release page")
                        .font(.system(size: 12, design: .serif))
                        .underline()
                        .foregroundStyle(CrateInk.ink.opacity(0.7))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 6)
    }

    /// Every one of them folds the slip.
    private func pill(_ title: String, primary: Bool, action: @escaping () -> Void) -> some View {
        CratePill(title: title, primary: primary, scale: 34 / 32, onPaper: true) {
            action()
            slip.foldAway()
        }
    }
}

/// The heading, the list and the buttons, one under the other; the list
/// gives way when they don't all fit.
private struct SlipLayout: Layout {
    let room: CGFloat

    private func heights(_ width: CGFloat?, _ parts: Subviews) -> [CGFloat] {
        var all = parts.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        guard all.count == 3 else { return all }
        all[1] = min(all[1], max(room - all[0] - all[2], 0))
        return all
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? UpdateSlipView.width, height: heights(proposal.width, subviews).reduce(0, +))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for (part, height) in zip(subviews, heights(bounds.width, subviews)) {
            part.place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: bounds.width, height: height))
            y += height
        }
    }
}

// MARK: - The swing

/// Hung by its top edge: it swings down from behind, a little past upright
/// and back; folding, it swings back up, gathering speed.
struct SlipSwing: ViewModifier, @preconcurrency Animatable {
    var swing: Double
    var fold: Double
    /// Reduce Motion: it only fades.
    let plain: Bool

    static let tilt = -0.7

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(swing, fold) }
        set { (swing, fold) = (newValue.first, newValue.second) }
    }

    func body(content: Content) -> some View {
        let pose = plain ? (angle: 0, opacity: swing * (1 - fold)) : Self.pose(swing: swing, fold: fold)
        content
            .modifier(HungByTheTop(angle: pose.angle))
            .rotationEffect(.degrees(Self.tilt), anchor: .top)
            .opacity(pose.opacity)
    }

    /// Degrees from hanging straight (negative: its foot behind), and how
    /// much of it shows.
    static func pose(swing: Double, fold: Double) -> (angle: Double, opacity: Double) {
        let way = CrateSlide.slideIn.value(at: swing)
        let down: (angle: Double, opacity: Double) = switch way {
        case ..<0.2: (-88 + 28 * way / 0.2, way / 0.2)
        case ..<0.72: (-60 + 67 * (way - 0.2) / 0.52, 1)
        default: (7 * (1 - way) / 0.28, 1)
        }
        let up = UnitCurve.easeIn.value(at: fold)
        return (down.angle + (-80 - down.angle) * up, down.opacity * (1 - up))
    }
}

/// Turned about its top edge, seen in perspective.
private struct HungByTheTop: GeometryEffect {
    let angle: Double

    func effectValue(size: CGSize) -> ProjectionTransform {
        guard angle != 0 else { return ProjectionTransform() }
        var eye = CATransform3DIdentity
        eye.m34 = -1 / 1200
        let turned = CATransform3DConcat(CATransform3DMakeTranslation(-size.width / 2, 0, 0),
                                         CATransform3DMakeRotation(angle * .pi / 180, 1, 0, 0))
        let seen = CATransform3DConcat(CATransform3DConcat(turned, CATransform3DMakeTranslation(0, -size.height / 2, 0)), eye)
        return ProjectionTransform(CATransform3DConcat(
            seen, CATransform3DMakeTranslation(size.width / 2, size.height / 2, 0)))
    }
}
