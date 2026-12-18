import SwiftUI

/// Widths in points. A small window can limit a saved width without overwriting it.
struct CrateSplit {
    static let grip: CGFloat = 32
    static let minimum: CGFloat = 192
    let padding: CGFloat
    let maximum: CGFloat
    let width: CGFloat

    init(window: CGFloat, preferred: CGFloat) {
        padding = window < 1080 ? 18 : 34
        maximum = max(Self.minimum, window - 2 * padding - Self.grip - 580)
        // On a wide screen the crate gets the space left after a full title
        // and progress bar. On a small one leave room for two sleeves.
        let automatic = max(268, window - 890)
        width = min(max(preferred > 0 ? preferred : automatic, Self.minimum), maximum)
    }

    func dragged(by translation: CGFloat) -> CGFloat {
        min(max(width - translation, Self.minimum), maximum)
    }

    static func searchWidth(in width: CGFloat) -> CGFloat {
        min(180, max(100, width * 0.45))
    }
}

struct CrateResizeHandle: View {
    let split: CrateSplit
    @Binding var preferred: Double
    let translation: GestureState<CGFloat>
    @State private var hovered = false

    var body: some View {
        let active = hovered || translation.wrappedValue != 0
        HStack(spacing: 3) {
            ForEach(0..<2) { _ in
                Capsule().frame(width: 1.5, height: active ? 30 : 22)
            }
        }
        .foregroundStyle(.white.opacity(active ? 0.8 : 0.32))
        .animation(.easeOut(duration: 0.12), value: active)
        .frame(width: CrateSplit.grip, height: 56)
        .contentShape(Rectangle())
        .onHover { inside in
            hovered = inside
            if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
        }
        .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .updating(translation) { value, offset, _ in offset = value.translation.width }
            .onEnded { preferred = split.dragged(by: $0.translation.width) })
        .onTapGesture(count: 2) { preferred = 0 }
        .help("Drag to resize search and recent records. Double-click to reset.")
        .accessibilityElement()
        .accessibilityLabel("Recent records width")
        .accessibilityValue("\(Int(split.width)) points")
        .accessibilityAdjustableAction { direction in
            preferred = split.dragged(by: direction == .increment ? -62 : 62)
        }
    }
}
