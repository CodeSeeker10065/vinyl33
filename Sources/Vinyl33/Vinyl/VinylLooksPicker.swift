import AppKit
import SwiftUI

/// The little coloured record beside the tonearm: opens the vinyl looks.
/// Each song is pressed in one of the looks ticked there (the same every
/// time it plays); tick only Classic Black for an all-black collection.
struct VinylLooksButton: View {
    @Binding var open: Bool
    @State private var hovering = false

    var body: some View {
        Button { open.toggle() } label: {
            VinylLooksIcon()
                .frame(width: 26, height: 26)
                .padding(5)
                .background(Circle().fill(.black.opacity(hovering || open ? 0.45 : 0.28)))
                .overlay(Circle().strokeBorder(.white.opacity(hovering || open ? 0.35 : 0.15),
                                               lineWidth: 1))
                .scaleEffect(hovering ? 1.08 : 1)
                .animation(.easeOut(duration: 0.15), value: hovering)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .tourStop(.looks, .capsule)
        .onHover { hovering = $0 }
        .help("Vinyl looks")
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VinylLooksPicker()
        }
    }
}

/// A tiny record pressed in several colours at once.
struct VinylLooksIcon: View {
    var body: some View {
        ZStack {
            Circle().fill(AngularGradient(colors: [
                Color(hue: 0.97, saturation: 0.65, brightness: 0.85),
                Color(hue: 0.12, saturation: 0.70, brightness: 0.95),
                Color(hue: 0.36, saturation: 0.50, brightness: 0.80),
                Color(hue: 0.58, saturation: 0.65, brightness: 0.90),
                Color(hue: 0.76, saturation: 0.55, brightness: 0.85),
                Color(hue: 0.97, saturation: 0.65, brightness: 0.85),
            ], center: .center))
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .stroke(.black.opacity(0.22), lineWidth: 0.6)
                    .padding(CGFloat(2 + i * 3))
            }
            Circle().fill(Color(red: 0.14, green: 0.08, blue: 0.07)).padding(8.5)
            Circle().fill(.white.opacity(0.85)).frame(width: 2.5, height: 2.5)
        }
    }
}

/// One record per look, on a sample cover that suits it (the reference
/// sheet's), so the picker shows what each pressing really looks like.
@MainActor
enum LookSamples {
    static let pressings: [VinylLook: VinylPressing] = {
        var result: [VinylLook: VinylPressing] = [:]
        for look in VinylLook.allCases where look != .black {
            let entry = ColoredVinylDebug.sheet.first { $0.look == look }
            let image = ColoredVinylDebug.cover(named: entry?.cover ?? "teal")
            let colors = VinylPalette.shared.analyze(image)
            result[look] = VinylPressing.make(colors: colors, title: entry?.title ?? "a",
                                              mix: [look], picture: image)
        }
        return result
    }()

    /// One look's big record: a made-up song, its sleeve a made-up cover.
    static let sleeve = ColoredVinylDebug.cover(named: "teal")
    static let songTitle = "Slow Rotation"
    static let songArtist = "Nova Lane"
    private static var big: [VinylLook: VinylPressing] = [:]

    static func bigPressing(_ look: VinylLook) -> VinylPressing? {
        guard look != .black else { return nil }
        if let known = big[look] { return known }
        let pressing = VinylPressing.make(colors: VinylPalette.shared.analyze(sleeve), title: songTitle,
                                          mix: [look], picture: sleeve)
        big[look] = pressing
        return pressing
    }
}

/// The vinyl looks: Mix (every look as a record, tap to put it in the mix
/// or take it out, right-click for "only this one") or One look (the big
/// record and a wheel of looks to turn).
struct VinylLooksPicker: View {
    @AppStorage(Settings.coloredVinylKey) private var colored = true
    @AppStorage(Settings.vinylLooksKey) private var looksChoice = ""
    @AppStorage(Settings.vinylRareStayRareKey) private var rareStayRare = true
    @AppStorage(Settings.vinylLookModeKey) private var lookMode = VinylLookMode.mix.rawValue
    @AppStorage(Settings.vinylOneLookKey) private var oneLook = VinylLookChoice.defaultOne.rawValue

    private static let disc: CGFloat = 66
    private static let cellWidth: CGFloat = 82
    private static let perRow = 6
    /// The grid's width: One look takes the same room.
    static let width = cellWidth * CGFloat(perRow) + 6 * CGFloat(perRow - 1)

    private var choice: VinylLookChoice {
        VinylLookChoice(colored: colored, mode: lookMode, ticked: looksChoice, one: oneLook)
    }

    /// Writes back only what changed (records re-press on any change).
    private func update(_ change: (inout VinylLookChoice) -> Void) {
        let old = choice
        var next = old
        change(&next)
        if next.colored != old.colored { colored = next.colored }
        if next.mode != old.mode { lookMode = next.mode.rawValue }
        if next.ticked != old.ticked { looksChoice = VinylLook.mixString(next.ticked) }
        if next.one != old.one { oneLook = next.one.rawValue }
    }

    /// What records are pressed in now (Colored Vinyl off: black only).
    private var mix: Set<VinylLook> { choice.shownMix }
    private var all: Bool { mix.count == VinylLook.allCases.count }
    private var oneMode: Bool { choice.mode == .one }

    private var rows: [[VinylLook]] {
        let looks = VinylLook.allCases
        return stride(from: 0, to: looks.count, by: Self.perRow).map {
            Array(looks[$0..<min($0 + Self.perRow, looks.count)])
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            modeSwitch
            // Both take the grid's room, so the popover keeps its size.
            mixBody
                .opacity(oneMode ? 0 : 1)
                .allowsHitTesting(!oneMode)
                .accessibilityHidden(oneMode)
                .overlay {
                    if oneMode {
                        OneLookWheel(chosen: choice.shownOne) { look in update { $0.pick(look) } }
                            .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.3), value: oneMode)
        }
        .padding(14)
        .task {
            for pressing in LookSamples.pressings.values {
                await VinylPalette.shared.prepareTexture(for: pressing)
            }
        }
    }

    private var modeSwitch: some View {
        HStack(spacing: 10) {
            Picker("", selection: Binding(get: { choice.mode },
                                          set: { mode in update { $0.mode = mode } })) {
                Text("Mix").tag(VinylLookMode.mix)
                Text("One look").tag(VinylLookMode.one)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Text(oneMode ? "Every song pressed in the same look" : "Each song gets one of the ticked looks")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .controlSize(.small)
    }

    private var mixBody: some View {
        VStack(spacing: 12) {
            Grid(alignment: .top, horizontalSpacing: 6, verticalSpacing: 10) {
                ForEach(rows.indices, id: \.self) { r in
                    GridRow { ForEach(rows[r], id: \.self) { look in cell(look) } }
                }
            }
            controls
        }
    }

    private func cell(_ look: VinylLook) -> some View {
        let on = mix.contains(look)
        return Button { toggle(look) } label: {
            VStack(spacing: 5) {
                RecordDiscFace(title: "", artist: "", diameter: Self.disc, angle: 24,
                               pressing: LookSamples.pressings[look])
                    .shadow(color: .black.opacity(0.45), radius: 4, x: 1, y: 3)
                    .opacity(on ? 1 : 0.3)
                    .saturation(on ? 1 : 0.15)
                    .overlay(alignment: .topTrailing) {
                        if on {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 14))
                                .foregroundStyle(.white, Color.accentColor)
                                .offset(x: 3, y: -2)
                        }
                    }
                    .frame(height: Self.disc + 4)
                Text(look.title)
                    .font(.system(size: 9.5, weight: on ? .semibold : .regular))
                    .foregroundStyle(on ? .primary : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(width: Self.cellWidth)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Only \(look.title)") { update { $0.pick(look) } }
        }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            Button { update { $0.setMix(Set(VinylLook.allCases)) } } label: {
                Label("All", systemImage: "shuffle")
            }
            .disabled(all)
            .help("Every look, at random")
            Button { update { $0.setMix([.black]) } } label: {
                Label("Black", systemImage: "circle.fill")
            }
            .disabled(mix == [.black])
            .help("Every record classic black")
            Spacer()
            Toggle("Rare stay rare", isOn: $rareStayRare)
                .toggleStyle(.checkbox)
                .disabled(mix.count < 2)
                .help("On: glow in the dark, glitter and the other specials turn up now and then. Off: every look in the mix as often.")
        }
        .controlSize(.small)
        .font(.system(size: 11))
    }

    private func toggle(_ look: VinylLook) {
        var refused = false
        update { refused = !$0.toggle(look) }
        if refused { NSSound.beep() }
    }

    /// VINYL33_SNAPSHOT_VIEW=looks: renders the picker and quits.
    static func renderIfAsked(to path: String) -> Bool {
        guard ProcessInfo.processInfo.environment["VINYL33_SNAPSHOT_VIEW"] == "looks" else { return false }
        let hosting = NSHostingView(rootView: VinylLooksPicker().background(Color(white: 0.16)))
        hosting.frame = NSRect(origin: .zero, size: hosting.fittingSize)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = hosting // never ordered front
        hosting.layoutSubtreeIfNeeded()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            if let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) {
                hosting.cacheDisplay(in: hosting.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: path))
            }
            NSApp.terminate(nil)
        }
        return true
    }
}
