import SwiftUI

/// A small spinning record. With `artworkLabel` the album art is pressed into
/// the label (the pill has no sleeve); otherwise it gets the deck's dark label.
struct MiniRecord: View {
    let artwork: NSImage?
    let angle: Double
    let diameter: CGFloat
    var artworkLabel = true
    /// Picks the coloured pressing's style, as on the deck.
    var title = ""

    private static let labelColor = Color(red: 0.14, green: 0.08, blue: 0.07)
    private static let accent = Color(red: 0.98, green: 0.72, blue: 0.55)

    var body: some View {
        PressingReader(source: .image(artwork), title: title) { disc($0) }
    }

    private func disc(_ pressing: VinylPressing?) -> some View {
        ZStack {
            ZStack {
                if let pressing {
                    PressedVinylBody(pressing: pressing, diameter: diameter)
                } else {
                    Circle()
                        .fill(RadialGradient(colors: [Color(white: 0.17), Color(white: 0.04)],
                                             center: .center,
                                             startRadius: 0, endRadius: diameter / 2))
                }
                ForEach(0..<4, id: \.self) { i in
                    Circle()
                        .stroke(.white.opacity(0.05), lineWidth: 0.6)
                        .frame(width: diameter * (0.55 + 0.1 * CGFloat(i)),
                               height: diameter * (0.55 + 0.1 * CGFloat(i)))
                }
                label
            }
            .rotationEffect(.degrees(angle))

            AngularGradient(
                gradient: Gradient(stops: [
                    .init(color: .clear, location: 0.00),
                    .init(color: .white.opacity(0.10), location: 0.06),
                    .init(color: .clear, location: 0.14),
                    .init(color: .clear, location: 0.50),
                    .init(color: .white.opacity(0.07), location: 0.56),
                    .init(color: .clear, location: 0.64),
                ]),
                center: .center, angle: .degrees(-35))
                .clipShape(Circle())
            if let pressing {
                PressedVinylLight(pressing: pressing, diameter: diameter, angle: angle)
            }

            Circle()
                .fill(.black.opacity(0.85))
                .frame(width: max(diameter * 0.06, 3), height: max(diameter * 0.06, 3))
        }
        .frame(width: diameter, height: diameter)
    }

    @ViewBuilder private var label: some View {
        let size = diameter * 0.44
        if artworkLabel, let artwork {
            Image(nsImage: artwork)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
        } else {
            ZStack {
                Circle().fill(Self.labelColor)
                Circle().stroke(Self.accent.opacity(0.5), lineWidth: 0.8).padding(size * 0.06)
            }
            .frame(width: size, height: size)
        }
    }
}

/// Album sleeve with the record sliding out of it — the deck, in miniature.
struct SleeveWithRecord: View {
    let artwork: NSImage?
    let angle: Double
    let size: CGFloat
    var title = ""
    /// The song's like mark on the sleeve's corner (as on the deck).
    var like: PlayerState.LikeStatus = .unavailable

    var body: some View {
        ZStack(alignment: .leading) {
            MiniRecord(artwork: artwork, angle: angle, diameter: size * 0.94, artworkLabel: false,
                       title: title)
                .shadow(color: .black.opacity(0.45), radius: 6, x: 2, y: 3)
                .offset(x: size * 0.40)
            Group {
                if let artwork {
                    Image(nsImage: artwork).resizable().scaledToFill()
                } else {
                    ZStack {
                        LinearGradient(colors: [Color(white: 0.18), Color(white: 0.08)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                        Image(systemName: "music.note")
                            .font(.system(size: size * 0.28))
                            .foregroundStyle(.white.opacity(0.2))
                    }
                }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(.white.opacity(0.12), lineWidth: 1))
            .overlay { SleeveLikeMark(status: like, sleeveSize: size) }
            .shadow(color: .black.opacity(0.5), radius: 8, x: -1, y: 4)
        }
        .frame(width: size * 1.34, height: size, alignment: .leading)
    }
}

/// Frosted backdrop tinted by the album art; doubles as the drag handle.
struct PanelBackdrop: View {
    let artwork: NSImage?
    let cornerRadius: CGFloat
    let modes: DisplayModeController

    var body: some View {
        ZStack {
            PanelChrome(cornerRadius: cornerRadius,
                        onDoubleClick: { modes.switchTo(.full) },
                        menu: { modes.contextMenu() },
                        onResizeEnd: { modes.panelDidResize() })
            Group {
                if let artwork {
                    GeometryReader { geo in
                        Image(nsImage: artwork)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()
                            .blur(radius: 28)
                            .saturation(1.15)
                            .opacity(0.5)
                    }
                }
                Color.black.opacity(0.4)
            }
            .allowsHitTesting(false) // let drags/clicks reach the chrome
            .animation(.easeInOut(duration: 0.8), value: artwork)
        }
        .overlay(RoundedRectangle(cornerRadius: cornerRadius)
            .strokeBorder(.white.opacity(0.12), lineWidth: 1)
            .allowsHitTesting(false))
    }
}

struct IconButton: View {
    let symbol: String
    var size: CGFloat = 11
    var diameter: CGFloat = 26
    var prominent = false
    var active = false
    var help = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(prominent || active ? .black : .white.opacity(0.8))
                .frame(width: diameter, height: diameter)
                .background(Circle().fill(prominent ? .white.opacity(0.9)
                    : active ? .white.opacity(0.85) : .white.opacity(0.08)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

/// The four ways to show the player, as one segmented control with the
/// current one highlighted — the same control in every mode, so any mode can
/// jump straight to any other. Labeled on the deck; icon-only (with
/// tooltips) in the small modes.
struct ModeSwitcher: View {
    let current: DisplayMode
    var labeled = false
    var diameter: CGFloat = 22
    let onSelect: (DisplayMode) -> Void

    struct Option {
        let mode: DisplayMode
        let label: String
        let symbol: String
        let help: String
    }

    static let options = [
        Option(mode: .full, label: "Deck", symbol: "opticaldisc",
               help: "Deck — the full turntable window (⌘1)"),
        Option(mode: .mini, label: "Mini", symbol: "pip",
               help: "Mini — small floating player that stays on top (⌘2)"),
        Option(mode: .pill, label: "Pill", symbol: "capsule",
               help: "Pill — slim bar that floats over everything (⌘3)"),
        Option(mode: .notch, label: "Notch", symbol: "laptopcomputer",
               help: "Notch — tucks into the MacBook notch, hover to expand (⌘4)"),
    ]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Self.options, id: \.label) { option in
                segment(option, selected: option.mode == current)
            }
        }
        .padding(2)
        .fixedSize()
        .background(Capsule().fill(.white.opacity(labeled ? 0 : 0.06)))
        .background(Capsule().fill(.black.opacity(labeled ? 0.35 : 0)))
    }

    private func segment(_ option: Option, selected: Bool) -> some View {
        Button {
            if !selected { onSelect(option.mode) }
        } label: {
            Group {
                if labeled {
                    HStack(spacing: 5) {
                        Image(systemName: option.symbol)
                            .font(.system(size: 10, weight: .bold))
                        Text(option.label)
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .padding(.horizontal, 11)
                    .frame(height: 24)
                } else {
                    Image(systemName: option.symbol)
                        .font(.system(size: diameter * 0.42, weight: .bold))
                        .frame(width: diameter, height: diameter)
                }
            }
            .foregroundStyle(selected ? .black : .white.opacity(0.75))
            .background(Capsule().fill(selected ? .white.opacity(0.85) : .clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(selected ? option.help + " — showing now" : option.help)
    }
}

/// Thin progress bar; click or drag to seek.
struct SeekBar: View {
    let fraction: Double
    let onSeek: (Double) -> Void
    @State private var dragFraction: Double?

    var body: some View {
        GeometryReader { geo in
            let shown = dragFraction ?? fraction
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.16))
                Capsule().fill(.white.opacity(0.8))
                    .frame(width: max(geo.size.width * shown, 3))
            }
            .frame(height: 3)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    dragFraction = min(max(value.location.x / max(geo.size.width, 1), 0), 1)
                }
                .onEnded { _ in
                    if let dragFraction { onSeek(dragFraction) }
                    dragFraction = nil
                })
        }
        .frame(height: 12)
    }
}

func clockString(_ interval: TimeInterval) -> String {
    let total = max(Int(interval.rounded()), 0)
    return String(format: "%d:%02d", total / 60, total % 60)
}
