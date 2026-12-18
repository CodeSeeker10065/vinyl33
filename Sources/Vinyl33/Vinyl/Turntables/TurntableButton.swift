import SwiftUI

/// Beside the vinyl looks record: a tiny turntable, the one the record is
/// on. A click puts the next one in (round to today's deck again); View ▸
/// Turntable goes straight to any of them.
struct TurntableButton: View {
    @Binding var turntable: Turntable
    @State private var hovering = false

    var body: some View {
        Button { turntable = turntable.next } label: {
            TurntableIcon(turntable: turntable).equatable()
                .frame(width: 26, height: 26)
                .padding(5)
                .background(Circle().fill(.black.opacity(hovering ? 0.45 : 0.28)))
                .overlay(Circle().strokeBorder(.white.opacity(hovering ? 0.35 : 0.15), lineWidth: 1))
                .scaleEffect(hovering ? 1.08 : 1)
                .animation(.easeOut(duration: 0.15), value: hovering)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Turntable: \(turntable.name). Click for the next one")
        .accessibilityLabel("Turntable")
        .accessibilityValue(turntable.name)
        .accessibilityHint("Puts the record on the next turntable")
    }
}

/// A turntable seen from above, in the colours of the one it stands for.
struct TurntableIcon: View, Equatable {
    let turntable: Turntable

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .topLeading) {
                plinth
                    .frame(width: w * 0.92, height: w * 0.74)
                    .position(x: w / 2, y: w / 2)
                // Platter and record.
                Circle()
                    .fill(platterRing)
                    .frame(width: w * 0.58, height: w * 0.58)
                    .position(x: w * 0.40, y: w / 2)
                Circle()
                    .fill(Color(white: 0.07))
                    .frame(width: w * 0.50, height: w * 0.50)
                    .position(x: w * 0.40, y: w / 2)
                Circle()
                    .fill(Color(0.98, 0.72, 0.55))
                    .frame(width: w * 0.16, height: w * 0.16)
                    .position(x: w * 0.40, y: w / 2)
                // Arm, from its pivot top right onto the record.
                Path { p in
                    p.move(to: CGPoint(x: w * 0.80, y: w * 0.25))
                    p.addLine(to: CGPoint(x: w * 0.74, y: w * 0.62))
                    p.addLine(to: CGPoint(x: w * 0.60, y: w * 0.70))
                }
                .stroke(armColor, style: StrokeStyle(lineWidth: max(w * 0.06, 1.2), lineCap: .round, lineJoin: .round))
                Circle()
                    .fill(armColor)
                    .frame(width: w * 0.13, height: w * 0.13)
                    .position(x: w * 0.80, y: w * 0.25)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    @ViewBuilder private var plinth: some View {
        let shape = RoundedRectangle(cornerRadius: 3, style: .continuous)
        switch turntable {
        case .original:
            // Today's deck has none: just its outline.
            shape.strokeBorder(.white.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [2, 1.5]))
        case .silverDJ:
            shape.fill(LinearGradient(colors: [Color(white: 0.92), Color(white: 0.62)], startPoint: .topLeading,
                                      endPoint: .bottomTrailing))
        case .whiteSixties:
            HStack(spacing: 0) {
                Color(0.86, 0.70, 0.48).frame(width: 2)
                Color(0.97, 0.96, 0.94)
                Color(0.86, 0.70, 0.48).frame(width: 2)
            }
            .clipShape(shape)
        case .walnutSeventies:
            shape.fill(LinearGradient(colors: [Color(0.50, 0.30, 0.16), Color(0.30, 0.16, 0.08)],
                                      startPoint: .top, endPoint: .bottom))
        case .suitcase:
            shape.fill(Color(0.07, 0.50, 0.52))
                .overlay(shape.inset(by: 2.2).fill(Color(0.95, 0.91, 0.82)))
        }
    }

    private var platterRing: Color {
        switch turntable {
        case .original: .clear
        case .silverDJ, .walnutSeventies: Color(white: 0.80)
        case .whiteSixties: Color(white: 0.70)
        case .suitcase: Color(white: 0.07)
        }
    }

    private var armColor: Color {
        switch turntable {
        case .whiteSixties, .suitcase: Color(white: 0.45)
        default: Color(white: 0.92)
        }
    }
}
