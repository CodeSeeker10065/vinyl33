import SwiftUI

// Pieces every crate is made of, shared by Up next, the shelf and What's
// New: the paper and ink of their labels, the little stamps, the pills
// beside them, and a record or divider stood in the bin by the camera.

enum CrateInk {
    static let paper = Color(red: 0.93, green: 0.89, blue: 0.80)
    static let ink = Color(red: 0.16, green: 0.10, blue: 0.06)
    /// A slip or note of that paper, catching a little light.
    static let litPaper = LinearGradient(
        stops: [.init(color: Color(red: 0.90, green: 0.85, blue: 0.75), location: 0),
                .init(color: Color(red: 0.95, green: 0.92, blue: 0.84), location: 0.35),
                .init(color: Color(red: 0.92, green: 0.87, blue: 0.78), location: 1)],
        startPoint: UnitPoint(x: 0, y: 0.42), endPoint: UnitPoint(x: 1, y: 0.58))
    /// NOW SPINNING, JUST IN.
    static let red = Color(red: 0.80, green: 0.25, blue: 0.18)
}

/// A little coloured stamp: NOW SPINNING, UP NEXT, JUST IN…
struct LabelBadge: View {
    let text: String
    let color: Color
    var size: CGFloat = 8
    /// Roomier than the stamps on a label (1 = as they are).
    var room: CGFloat = 1

    var body: some View {
        let s = size / 8
        Text(text)
            .font(.system(size: size, weight: .heavy, design: .monospaced))
            .kerning(1.4 * s)
            .foregroundStyle(.white)
            .padding(.horizontal, 6 * s * room)
            .padding(.vertical, 2 * s * room)
            .background(Capsule().fill(color))
            .fixedSize()
    }
}

extension View {
    /// Printed on the paper label tacked on a crate's front.
    func wallPaper() -> some View {
        padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 2)
                    .fill(CrateInk.paper)
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
            )
    }

    /// A record-sized view stood in the bin: placed by the camera, in the
    /// container's own coordinates.
    func stood(at pose: RecordPose, by camera: CrateCamera) -> some View {
        frame(width: camera.size, height: camera.size)
            .projectionEffect(camera.transform(pose))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// "× Close crate", top right.
struct ClosePill: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                Text(title)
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

/// The pills beside a crate: a white one for the main thing to do, faint
/// ones for the rest. On paper they're ink.
struct CratePill: View {
    let title: String
    var symbol: String?
    let primary: Bool
    var scale: CGFloat = 1
    var onPaper = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 11 * scale, weight: .bold))
                }
                Text(title).font(.system(size: 12 * scale, weight: primary ? .bold : .semibold))
            }
            .foregroundStyle(onPaper ? (primary ? CrateInk.paper : CrateInk.ink)
                                     : primary ? .black : .white.opacity(0.85))
            .padding(.horizontal, (primary ? 16 : 14) * scale)
            .frame(height: 32 * scale)
            .background(Capsule().fill(onPaper ? CrateInk.ink.opacity(primary ? 1 : 0.12)
                                               : .white.opacity(primary ? 0.9 : 0.10)))
        }
        .buttonStyle(.plain)
    }
}
