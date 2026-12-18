import SwiftUI

/// The still part of a turntable: plinth, arm base, controls. Drawn in the
/// stage's own coordinates, behind the sleeve. Equatable and free of the
/// clock, so SwiftUI draws it once and leaves it while the record spins.
struct TurntableBase: View, Equatable {
    let turntable: Turntable
    let layout: TurntableLayout

    var body: some View {
        ZStack(alignment: .topLeading) {
            switch turntable {
            case .original: EmptyView()
            case .silverDJ: SilverBase(l: layout)
            case .whiteSixties: WhiteBase(l: layout)
            case .walnutSeventies: WalnutBase(l: layout)
            case .suitcase: SuitcaseBase(l: layout)
            }
        }
        .frame(width: layout.stage.width, height: layout.stage.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}

private extension View {
    /// Placed by its centre in the stage's coordinates.
    func at(_ p: CGPoint) -> some View { position(p) }
    func at(_ x: CGFloat, _ y: CGFloat) -> some View { position(x: x, y: y) }
}

private extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
}

// MARK: - Silver DJ

private struct SilverBase: View {
    let l: TurntableLayout

    var body: some View {
        let r = l.plinth(.silverDJ)
        let d = l.discDiameter
        let c = l.discCenter
        let pivot = l.pivot(.silverDJ)
        let platter = l.platterDiameter(.silverDJ)
        let k = l.scale
        let ka = min(max(k, 0.75), 1.2)
        let col = l.column(.silverDJ)
        let compact = l.isCompact(.silverDJ)
        let lampA = 35 * Double.pi / 180
        let lamp = CGPoint(x: c.x + cos(lampA) * (platter / 2 + 24 * k), y: c.y + sin(lampA) * (platter / 2 + 24 * k))
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        ZStack(alignment: .topLeading) {
            // Plinth: brushed silver, lit from the top left.
            shape
                .fill(LinearGradient(stops: [.init(color: Color(white: 0.88), location: 0),
                                             .init(color: Color(white: 0.76), location: 0.45),
                                             .init(color: Color(white: 0.66), location: 1)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(BrushedTexture(seed: 11, strength: 1.2).clipShape(shape))
                .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.85), .black.opacity(0.35)],
                                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                                            lineWidth: 1.5))
                .overlay(shape.inset(by: 7).stroke(.black.opacity(0.10), lineWidth: 1))
                .shadow(color: .black.opacity(0.6), radius: 30, x: 6, y: 18)
                .frame(width: r.width, height: r.height).at(r.center)

            // The recess the platter turns in.
            Circle()
                .fill(RadialGradient(colors: [Color(white: 0.30), Color(white: 0.50)], center: .center,
                                     startRadius: platter * 0.45, endRadius: platter * 0.52))
                .frame(width: platter + 12, height: platter + 12).at(c)

            // Strobe lamp: a little silver turret, its lens glowing red-orange.
            Circle()
                .fill(RadialGradient(colors: [Color(1, 0.35, 0.1, 0.45), .clear], center: .center,
                                     startRadius: 0, endRadius: 60))
                .blendMode(.plusLighter)
                .frame(width: 120, height: 120).scaleEffect(k).at(lamp)
            ZStack {
                Circle().fill(LinearGradient(colors: [Color(white: 0.96), Color(white: 0.50)], startPoint: .topLeading,
                                             endPoint: .bottomTrailing))
                Circle().strokeBorder(Color(white: 0.3), lineWidth: 1)
                Circle().fill(Color(white: 0.12)).padding(6)
                Circle().fill(RadialGradient(colors: [Color(1, 0.85, 0.55), Color(1, 0.35, 0.08), Color(0.5, 0.05, 0)],
                                             center: UnitPoint(x: 0.35, y: 0.35), startRadius: 0, endRadius: 8))
                    .padding(8)
            }
            .frame(width: 32, height: 32)
            .shadow(color: .black.opacity(0.4), radius: 3, x: 2, y: 3)
            .scaleEffect(k)
            .at(lamp)

            // Arm base: plate, black height ring with its scale, anti-skate dial.
            ZStack {
                Circle().fill(RadialGradient(colors: [Color(white: 0.95), Color(white: 0.62)],
                                             center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 50))
                Circle().strokeBorder(Color(white: 0.4), lineWidth: 1)
                MetalKnob(diameter: 62, cap: [Color(white: 0.22), Color(white: 0.06)], edge: Color(white: 0.08),
                          ridges: 72, pointer: .clear)
                ForEach(0..<24, id: \.self) { i in
                    Rectangle().fill(Color(white: 0.2))
                        .frame(width: 1, height: i % 4 == 0 ? 6 : 3)
                        .offset(y: -38)
                        .rotationEffect(.degrees(Double(i) * 15))
                }
            }
            .frame(width: 88, height: 88).scaleEffect(ka).at(pivot)
            if !compact {
                VStack(spacing: 6) {
                    MetalKnob(diameter: 30, pointerAngle: 30)
                    DeckLabel("ANTI-SKATE", size: 6, color: Color(white: 0.28))
                }
                .scaleEffect(k)
                .at(pivot.x + 60 * k, pivot.y + 50 * k)
            }
            // Arm rest and clip.
            armRest(at: l.alongRestingArm(.silverDJ, 0.70), k)
            // Cue lever.
            ZStack {
                RoundedRectangle(cornerRadius: 4).fill(Color(white: 0.55)).frame(width: 22, height: 48)
                Capsule().fill(LinearGradient(colors: [Color(white: 0.97), Color(white: 0.6)], startPoint: .leading,
                                              endPoint: .trailing))
                    .frame(width: 7, height: 42).rotationEffect(.degrees(28)).offset(x: 6, y: -4)
                Circle().fill(Color(white: 0.08)).frame(width: 11, height: 11).offset(x: 16, y: -22)
            }
            .shadow(color: .black.opacity(0.35), radius: 2, x: 2, y: 2)
            .scaleEffect(k)
            .at(min(pivot.x + 68 * k, col.maxX - 14 * k), pivot.y + 118 * k)

            // Pitch slider.
            pitch(height: d * 0.46 / k)
                .scaleEffect(k)
                .at(col.maxX - 22 * k, c.y + d * 0.13)

            // Start · stop, and the two speeds.
            let start = CGPoint(x: c.x + d * 0.475, y: r.maxY - 42 * k)
            bigButton(width: 92, height: 56, text: "START • STOP").scaleEffect(k).at(start)
            if !compact {
                VStack(spacing: 6) {
                    DeckLabel("RPM", size: 6.5, color: Color(white: 0.3))
                    HStack(spacing: 10) {
                        speedButton("33", lit: true)
                        speedButton("45", lit: false)
                    }
                }
                .scaleEffect(k)
                .at(start.x + 120 * k, r.maxY - 38 * k)
            }
        }
    }

    private func armRest(at p: CGPoint, _ k: CGFloat) -> some View {
        ZStack {
            Circle().fill(Color(white: 0.55)).frame(width: 20, height: 20)
            RoundedRectangle(cornerRadius: 3).fill(Color(white: 0.08)).frame(width: 14, height: 20)
            Circle().fill(Color(white: 0.9)).frame(width: 5, height: 5)
        }
        .shadow(color: .black.opacity(0.4), radius: 2, x: 2, y: 2)
        .scaleEffect(k)
        .at(p.x + 20 * k, p.y)
    }

    /// Drawn at the usual size; scaled where it's placed.
    private func pitch(height: CGFloat) -> some View {
        let s = CGSize(width: 32, height: height)
        return pitchBody(s)
    }

    private func pitchBody(_ s: CGSize) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                .fill(LinearGradient(colors: [Color(white: 0.58), Color(white: 0.72)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.black.opacity(0.25), lineWidth: 1))
                .frame(width: s.width, height: s.height + 24)
            // Slot.
            Capsule().fill(Color(white: 0.04)).frame(width: 6, height: s.height - 8)
            // Scale.
            VStack(spacing: 0) {
                ForEach(0..<17, id: \.self) { i in
                    Rectangle().fill(Color(white: 0.15))
                        .frame(width: i % 4 == 0 ? 9 : 5, height: 1)
                        .frame(maxHeight: .infinity)
                }
            }
            .frame(height: s.height - 14)
            .offset(x: -s.width / 2 - 8)
            // Green "0" lamp.
            Circle().fill(Color(0.3, 1, 0.45)).frame(width: 5, height: 5)
                .shadow(color: Color(0.3, 1, 0.45), radius: 4)
                .offset(x: -s.width / 2 - 18)
            // Fader cap.
            ZStack {
                RoundedRectangle(cornerRadius: 3)
                    .fill(LinearGradient(colors: [Color(white: 0.24), Color(white: 0.04)], startPoint: .top, endPoint: .bottom))
                Rectangle().fill(.white.opacity(0.85)).frame(height: 1.5)
            }
            .frame(width: 40, height: 22)
            .shadow(color: .black.opacity(0.5), radius: 3, x: 2, y: 3)
            .offset(y: 6)
            DeckLabel("−", size: 10, color: Color(white: 0.25)).offset(x: -s.width / 2 - 20, y: -s.height / 2 + 6)
            DeckLabel("+", size: 10, color: Color(white: 0.25)).offset(x: -s.width / 2 - 20, y: s.height / 2 - 6)
            DeckLabel("PITCH", size: 6.5, color: Color(white: 0.28)).offset(y: -s.height / 2 - 22)
        }
    }

    private func bigButton(width: CGFloat, height: CGFloat, text: String) -> some View {
        ZStack {
            // A black well, the square button standing in it.
            RoundedRectangle(cornerRadius: 8)
                .fill(LinearGradient(colors: [Color(white: 0.10), Color(white: 0.24)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.6), lineWidth: 0.8).offset(y: 1))
                .frame(width: width + 10, height: height + 10)
            RoundedRectangle(cornerRadius: 5)
                .fill(LinearGradient(colors: [Color(white: 0.97), Color(white: 0.78), Color(white: 0.66)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(BrushedTexture(seed: 5).clipShape(RoundedRectangle(cornerRadius: 5)))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(
                    LinearGradient(colors: [.white, .black.opacity(0.35)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 1))
                .frame(width: width, height: height)
                .shadow(color: .black.opacity(0.5), radius: 2, x: 0, y: 2)
            DeckLabel(text, size: 7, color: Color(white: 0.18), weight: .bold, kerning: 1.2).offset(y: height / 2 - 11)
        }
    }

    private func speedButton(_ text: String, lit: Bool) -> some View {
        VStack(spacing: 4) {
            Circle().fill(lit ? Color(1, 0.55, 0.15) : Color(white: 0.35))
                .frame(width: 4, height: 4)
                .shadow(color: lit ? Color(1, 0.5, 0.1) : .clear, radius: 3)
            ZStack {
                RoundedRectangle(cornerRadius: 3)
                    .fill(LinearGradient(colors: [Color(white: 0.94), Color(white: 0.70)], startPoint: .top, endPoint: .bottom))
                RoundedRectangle(cornerRadius: 3).strokeBorder(.black.opacity(0.3), lineWidth: 0.8)
                DeckLabel(text, size: 8, color: Color(white: 0.25), weight: .bold, kerning: 0.5)
            }
            .frame(width: 40, height: 20)
            .shadow(color: .black.opacity(0.3), radius: 1.5, x: 1, y: 1.5)
        }
    }
}

// MARK: - White '60s

private struct WhiteBase: View {
    let l: TurntableLayout

    var body: some View {
        let r = l.plinth(.whiteSixties)
        let d = l.discDiameter
        let c = l.discCenter
        let pivot = l.pivot(.whiteSixties)
        let platter = l.platterDiameter(.whiteSixties)
        let k = l.scale
        let ka = min(max(k, 0.75), 1.2)
        let compact = l.isCompact(.whiteSixties)
        let cheek = TurntableLayout.whiteCheek(d)
        let top = CGRect(x: r.minX + cheek, y: r.minY, width: r.width - cheek * 2, height: r.height)
        let wood = WoodGrain(seed: 21, base: Color(0.86, 0.71, 0.50), dark: Color(0.66, 0.48, 0.28),
                             light: Color(0.96, 0.85, 0.66), vertical: true, figure: 0.5)
        ZStack(alignment: .topLeading) {
            // Light wood ends, the white top between them.
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(0.80, 0.64, 0.42))
                .overlay(wood.clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous)))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color(0.45, 0.30, 0.15).opacity(0.5), lineWidth: 1))
                .shadow(color: .black.opacity(0.5), radius: 26, x: 4, y: 16)
                .frame(width: r.width, height: r.height).at(r.center)
            Rectangle()
                .fill(LinearGradient(colors: [Color(0.985, 0.98, 0.965), Color(0.92, 0.915, 0.90)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(alignment: .leading) {
                    LinearGradient(colors: [.black.opacity(0.14), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 8)
                }
                .overlay(alignment: .trailing) {
                    LinearGradient(colors: [.clear, .black.opacity(0.10)], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 8)
                }
                .frame(width: top.width, height: top.height).at(top.center)

            // A shallow round well for the platter.
            Circle()
                .fill(RadialGradient(colors: [Color(white: 0.80), Color(white: 0.90)], center: .center,
                                     startRadius: platter * 0.47, endRadius: platter * 0.53))
                .overlay(Circle().strokeBorder(Color(white: 0.75), lineWidth: 1))
                .frame(width: platter + 18, height: platter + 18).at(c)

            // Arm base: a pale grey drum.
            ZStack {
                Circle().fill(RadialGradient(colors: [Color(white: 0.93), Color(white: 0.76)],
                                             center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 34))
                Circle().strokeBorder(Color(white: 0.62), lineWidth: 1)
                Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1).padding(5)
            }
            .frame(width: 58, height: 58)
            .shadow(color: .black.opacity(0.22), radius: 3, x: 2, y: 3)
            .scaleEffect(ka)
            .at(pivot)
            // Arm rest: a slim grey post.
            let rest = l.alongRestingArm(.whiteSixties, 0.72)
            ZStack {
                Circle().fill(Color(white: 0.80)).frame(width: 14, height: 14)
                Capsule().fill(Color(white: 0.55)).frame(width: 4, height: 14)
            }
            .shadow(color: .black.opacity(0.25), radius: 1.5, x: 1, y: 1.5)
            .scaleEffect(k)
            .at(rest.x + 16 * k, rest.y)

            // Controls in a quiet column: one knob, one speed lever, a lamp,
            // on a pale grey strip set into the white.
            let column = max(top.maxX - 40 * k, c.x + platter / 2 + 37 * k)
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.86), Color(white: 0.91)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.black.opacity(0.18), .white], startPoint: .top,
                                                 endPoint: .bottom), lineWidth: 1))
                .frame(width: 56 * k, height: d * 0.50)
                .at(column, c.y + d * 0.02)
            VStack(spacing: 8) {
                MetalKnob(diameter: 36, cap: [Color(white: 0.97), Color(white: 0.80)], edge: Color(white: 0.70),
                          ridges: 0, pointer: Color(0.25, 0.55, 0.35), pointerAngle: -20)
                DeckLabel("0   1", size: 7, color: Color(white: 0.45), weight: .medium)
            }
            .scaleEffect(k)
            .at(column, c.y - d * 0.06)
            VStack(spacing: 6) {
                DeckLabel("33", size: 7, color: Color(white: 0.45), weight: .medium)
                ZStack {
                    Capsule().fill(Color(white: 0.80)).frame(width: 6, height: 50)
                    Capsule().fill(Color(white: 0.45)).frame(width: 2, height: 44)
                    RoundedRectangle(cornerRadius: 3)
                        .fill(LinearGradient(colors: [Color(white: 0.99), Color(white: 0.82)], startPoint: .top,
                                             endPoint: .bottom))
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color(white: 0.6), lineWidth: 0.8))
                        .frame(width: 18, height: 12)
                        .shadow(color: .black.opacity(0.2), radius: 1.5, x: 1, y: 1.5)
                        .offset(y: -14)
                }
                DeckLabel("45", size: 7, color: Color(white: 0.45), weight: .medium)
            }
            .scaleEffect(k)
            .at(column, c.y + d * 0.13)
            Circle().fill(Color(0.35, 0.85, 0.45)).frame(width: 5, height: 5)
                .shadow(color: Color(0.35, 0.9, 0.45).opacity(0.8), radius: 3)
                .at(column, c.y - d * 0.17)

            // Ventilation slots, bottom right.
            VStack(spacing: 7 * k) {
                ForEach(0..<(compact ? 7 : 11), id: \.self) { _ in
                    Capsule().fill(LinearGradient(colors: [Color(white: 0.42), Color(white: 0.62)], startPoint: .top,
                                                  endPoint: .bottom))
                        .overlay(Capsule().stroke(.white, lineWidth: 0.7).offset(y: 1))
                        .frame(width: top.maxX - (c.x + d * 0.47) - 18 * k, height: 3 * k)
                }
            }
            .at((top.maxX + c.x + d * 0.47) / 2 - 2, r.maxY - (compact ? 50 : 70) * k)
        }
    }
}

// MARK: - Walnut '70s

private struct WalnutBase: View {
    let l: TurntableLayout

    var body: some View {
        let r = l.plinth(.walnutSeventies)
        let d = l.discDiameter
        let c = l.discCenter
        let pivot = l.pivot(.walnutSeventies)
        let platter = l.platterDiameter(.walnutSeventies)
        let k = l.scale
        let ka = min(max(k, 0.75), 1.2)
        let panelLeft = c.x + platter / 2 + 16 * k
        let panel = CGRect(x: panelLeft, y: r.minY - 20, width: r.maxX - 22 * k - panelLeft,
                           height: r.maxY - 22 * k - (r.minY - 20))
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let pulleyA = 54 * Double.pi / 180
        let pulley = CGPoint(x: c.x + cos(pulleyA) * (platter / 2 + 30 * k),
                             y: c.y + sin(pulleyA) * (platter / 2 + 30 * k))
        ZStack(alignment: .topLeading) {
            // Walnut, oiled.
            shape
                .fill(Color(0.33, 0.19, 0.10))
                .overlay(WoodGrain(seed: 9, base: Color(0.36, 0.20, 0.10), dark: Color(0.16, 0.08, 0.04),
                                   light: Color(0.55, 0.33, 0.17), figure: 1.2)
                    .clipShape(shape))
                .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.16), .clear, .black.opacity(0.20)],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing)))
                .overlay(shape.strokeBorder(Color(0.10, 0.05, 0.02), lineWidth: 1.5))
                .overlay(shape.inset(by: 12).stroke(LinearGradient(colors: [Color(white: 0.92), Color(white: 0.55)],
                                                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                                                    lineWidth: 1.6))
                .shadow(color: .black.opacity(0.6), radius: 30, x: 6, y: 18)
                .frame(width: r.width, height: r.height).at(r.center)

            // Dark ring round the platter.
            Circle().fill(Color(0.10, 0.05, 0.02).opacity(0.75)).frame(width: platter + 10, height: platter + 10).at(c)

            // Motor pulley in its well, the belt out to it.
            Circle().fill(Color(0.12, 0.06, 0.03)).frame(width: 40 * k, height: 40 * k).at(pulley)
            belt(pulley: pulley, pulleyR: 8 * k, platterCenter: c, platterR: platter / 2 - 1.2)
            ZStack {
                Circle().fill(AngularGradient(colors: [Color(white: 0.95), Color(white: 0.5), Color(white: 0.9),
                                                       Color(white: 0.45), Color(white: 0.95)], center: .center))
                Circle().fill(Color(white: 0.15)).padding(5)
            }
            .frame(width: 16 * k, height: 16 * k).at(pulley)

            // Brushed aluminium panel for the arm and the controls.
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.88), Color(white: 0.70)], startPoint: .topLeading,
                                     endPoint: .bottomTrailing))
                .overlay(BrushedTexture(seed: 4, vertical: true, strength: 1.3)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white, .black.opacity(0.4)], startPoint: .topLeading,
                                                 endPoint: .bottomTrailing), lineWidth: 1.2))
                .shadow(color: .black.opacity(0.35), radius: 3, x: 1, y: 2)
                .frame(width: panel.width, height: panel.height).at(panel.center)

            // Arm base.
            ZStack {
                Circle().fill(Color(white: 0.12))
                Circle().fill(RadialGradient(colors: [Color(white: 0.96), Color(white: 0.58)],
                                             center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 30))
                    .padding(6)
            }
            .frame(width: 62, height: 62)
            .shadow(color: .black.opacity(0.35), radius: 3, x: 2, y: 3)
            .scaleEffect(ka)
            .at(pivot)
            let rest = l.alongRestingArm(.walnutSeventies, 0.70)
            ZStack {
                Circle().fill(Color(white: 0.62)).frame(width: 18, height: 18)
                RoundedRectangle(cornerRadius: 2).fill(Color(white: 0.12)).frame(width: 10, height: 18)
            }
            .shadow(color: .black.opacity(0.35), radius: 2, x: 2, y: 2)
            .scaleEffect(k)
            .at(rest.x + 18 * k, rest.y)
            // Cue lever.
            VStack(spacing: 3) {
                ZStack {
                    RoundedRectangle(cornerRadius: 3).fill(Color(white: 0.50)).frame(width: 12, height: 40)
                    Capsule().fill(Color(white: 0.08)).frame(width: 18, height: 9).offset(y: -12)
                }
                DeckLabel("CUE", size: 6, color: Color(white: 0.25))
            }
            .scaleEffect(k)
            .at(panel.midX + 2, pivot.y + 128 * k)

            // Speed knob and the power lever, an amber pilot lamp.
            let knobY = c.y + d * 0.16
            ZStack {
                MetalKnob(diameter: 56, cap: [Color(white: 0.97), Color(white: 0.60)], edge: Color(white: 0.45),
                          ridges: 60, pointer: Color(white: 0.1), pointerAngle: -35)
                DeckLabel("33", size: 7, color: Color(white: 0.22), weight: .bold).offset(x: -22, y: -38)
                DeckLabel("45", size: 7, color: Color(white: 0.22), weight: .bold).offset(x: 22, y: -38)
                DeckLabel("SPEED", size: 6, color: Color(white: 0.3)).offset(y: 40)
            }
            .scaleEffect(k)
            .at(panel.midX, knobY)
            ZStack {
                Capsule().fill(Color(white: 0.2)).frame(width: 34, height: 8)
                Capsule().fill(LinearGradient(colors: [Color(white: 0.98), Color(white: 0.6)], startPoint: .top,
                                              endPoint: .bottom))
                    .frame(width: 14, height: 26).offset(x: 9)
                    .shadow(color: .black.opacity(0.4), radius: 2, x: 1, y: 2)
                DeckLabel("OFF   ON", size: 6, color: Color(white: 0.25)).offset(y: 22)
            }
            .scaleEffect(k)
            .at(panel.midX, panel.maxY - 66 * k)
            Circle().fill(Color(1, 0.62, 0.18)).frame(width: 7, height: 7)
                .shadow(color: Color(1, 0.55, 0.1), radius: 5)
                .at(panel.midX, panel.maxY - 30 * k)
        }
    }

    /// The belt's two straight runs out to the pulley and its turn round it.
    private func belt(pulley: CGPoint, pulleyR: CGFloat, platterCenter: CGPoint, platterR: CGFloat) -> some View {
        let dx = pulley.x - platterCenter.x, dy = pulley.y - platterCenter.y
        let dist = hypot(dx, dy)
        let phi = atan2(dy, dx)
        let beta = acos((platterR - pulleyR) / dist)
        func onPlatter(_ a: CGFloat) -> CGPoint {
            CGPoint(x: platterCenter.x + cos(a) * platterR, y: platterCenter.y + sin(a) * platterR)
        }
        func onPulley(_ a: CGFloat) -> CGPoint { CGPoint(x: pulley.x + cos(a) * pulleyR, y: pulley.y + sin(a) * pulleyR) }
        let path = Path { p in
            p.move(to: onPlatter(phi + beta))
            p.addLine(to: onPulley(phi + beta))
            p.addArc(center: pulley, radius: pulleyR, startAngle: .radians(phi + beta), endAngle: .radians(phi - beta),
                     clockwise: true)
            p.addLine(to: onPlatter(phi - beta))
        }
        return path.stroke(Color(white: 0.04), style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
    }
}

// MARK: - Suitcase

private struct SuitcaseBase: View {
    let l: TurntableLayout
    static let tolex = Color(0.07, 0.50, 0.52)

    var body: some View {
        let r = l.plinth(.suitcase)
        let d = l.discDiameter
        let c = l.discCenter
        let pivot = l.pivot(.suitcase)
        let k = l.scale
        let ka = min(max(k, 0.75), 1.2)
        let inner = r.insetBy(dx: 26 * k, dy: 24 * k)
        let lid = CGRect(x: r.minX + 6, y: r.minY - 96 * k, width: r.width - 12, height: 96 * k)
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        ZStack(alignment: .topLeading) {
            // The lid, hinged open behind: tolex outside, check lining inside.
            lidView(lid).at(lid.center)
            // Case.
            shape
                .fill(Self.tolex)
                .overlay(TolexGrain().clipShape(shape))
                .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.12), .clear, .black.opacity(0.25)],
                                                   startPoint: .top, endPoint: .bottom)))
                .overlay(shape.inset(by: 4).stroke(Color(0.96, 0.93, 0.84), lineWidth: 2.5))
                .overlay(shape.inset(by: 4).stroke(.black.opacity(0.25), lineWidth: 0.6).offset(y: 1.5))
                .shadow(color: .black.opacity(0.6), radius: 28, x: 6, y: 18)
                .frame(width: r.width, height: r.height).at(r.center)
            // Chrome corners.
            ForEach(0..<4, id: \.self) { i in
                corner()
                    .rotationEffect(.degrees(Double([0, 90, 270, 180][i])))
                    .scaleEffect(k)
                    .at(i % 2 == 0 ? r.minX + 15 * k : r.maxX - 15 * k, i < 2 ? r.minY + 15 * k : r.maxY - 15 * k)
            }
            // Hinge strip where the lid meets the case.
            hinges(r)

            // The deck panel: cream, a gold line round it, set into the case.
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(LinearGradient(colors: [Color(0.96, 0.93, 0.85), Color(0.88, 0.83, 0.73)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(Speckle().clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color(0.80, 0.63, 0.30), lineWidth: 1.6))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(.black.opacity(0.35), lineWidth: 3).blur(radius: 3)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)))
                .frame(width: inner.width, height: inner.height).at(inner.center)

            // The small platter's rubber mat peeks out under the big record? No:
            // the record hides it. A spindle well ring shows where it turns.
            Circle().strokeBorder(Color(0.70, 0.64, 0.54), lineWidth: 1).frame(width: d * 1.02, height: d * 1.02).at(c)

            // Arm base plate.
            Circle().fill(Color(0.80, 0.74, 0.62)).frame(width: 54, height: 54)
                .overlay(Circle().strokeBorder(Color(0.80, 0.63, 0.30), lineWidth: 1.2))
                .scaleEffect(ka)
                .at(pivot)
            let rest = l.alongRestingArm(.suitcase, 0.72)
            ZStack {
                Circle().fill(Color(0.85, 0.80, 0.68)).frame(width: 16, height: 16)
                Capsule().fill(Color(0.98, 0.95, 0.87)).frame(width: 6, height: 16)
            }
            .shadow(color: .black.opacity(0.3), radius: 1.5, x: 1, y: 2)
            .scaleEffect(k)
            .at(rest.x + 20 * k, rest.y)

            // Speed switch, volume, speaker.
            let column = inner.maxX - 52 * k
            VStack(spacing: 5) {
                HStack(spacing: 9) {
                    ForEach(["78", "45", "33", "16"], id: \.self) {
                        DeckLabel($0, size: 7, color: Color(0.45, 0.30, 0.18), weight: .bold, kerning: 0)
                    }
                }
                ZStack {
                    Capsule().fill(Color(0.35, 0.25, 0.18)).frame(width: 72, height: 7)
                    RoundedRectangle(cornerRadius: 3)
                        .fill(LinearGradient(colors: [.white, Color(white: 0.6)], startPoint: .top, endPoint: .bottom))
                        .frame(width: 14, height: 18)
                        .shadow(color: .black.opacity(0.35), radius: 2, x: 1, y: 2)
                        .offset(x: 9)
                }
                DeckLabel("SPEED", size: 6, color: Color(0.45, 0.30, 0.18))
            }
            .scaleEffect(k)
            .at(column, c.y - d * 0.10)
            VStack(spacing: 6) {
                MetalKnob(diameter: 46, cap: [Color(white: 0.98), Color(white: 0.62)], edge: Color(0.30, 0.18, 0.10),
                          ridges: 40, pointer: Color(0.65, 0.12, 0.08), pointerAngle: 50)
                DeckLabel("VOLUME", size: 6, color: Color(0.45, 0.30, 0.18))
            }
            .scaleEffect(k)
            .at(column, c.y + d * 0.10)
            speaker(diameter: 108).scaleEffect(k).at(column, inner.maxY - 72 * k)
        }
    }

    private func lidView(_ lid: CGRect) -> some View {
        let outer = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return ZStack {
            outer.fill(Self.tolex).overlay(TolexGrain().clipShape(outer))
            outer.fill(LinearGradient(colors: [.black.opacity(0.35), .black.opacity(0.05)], startPoint: .top,
                                      endPoint: .bottom))
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(0.93, 0.88, 0.78))
                .overlay(Gingham().clipShape(RoundedRectangle(cornerRadius: 8)))
                .overlay(LinearGradient(colors: [.black.opacity(0.30), .clear], startPoint: .top, endPoint: .bottom)
                    .clipShape(RoundedRectangle(cornerRadius: 8)))
                .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 6)
        }
        .frame(width: lid.width, height: lid.height)
    }

    private func hinges(_ r: CGRect) -> some View {
        ZStack {
            ForEach([r.minX + r.width * 0.22, r.maxX - r.width * 0.22], id: \.self) { x in
                RoundedRectangle(cornerRadius: 2)
                    .fill(LinearGradient(colors: [Color(white: 0.98), Color(white: 0.55), Color(white: 0.9)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: 46 * l.scale, height: 9 * l.scale)
                    .shadow(color: .black.opacity(0.35), radius: 2, x: 1, y: 2)
                    .at(x, r.minY + 1)
            }
        }
        .frame(width: l.stage.width, height: l.stage.height, alignment: .topLeading)
    }

    private func corner() -> some View {
        // A chrome cap folded over the corner (drawn for the top left).
        Path { p in
            p.move(to: CGPoint(x: 0, y: 30))
            p.addLine(to: CGPoint(x: 0, y: 14))
            p.addQuadCurve(to: CGPoint(x: 14, y: 0), control: CGPoint(x: 0, y: 0))
            p.addLine(to: CGPoint(x: 30, y: 0))
            p.addLine(to: CGPoint(x: 30, y: 7))
            p.addLine(to: CGPoint(x: 15, y: 7))
            p.addQuadCurve(to: CGPoint(x: 7, y: 15), control: CGPoint(x: 7, y: 7))
            p.addLine(to: CGPoint(x: 7, y: 30))
            p.closeSubpath()
        }
        .fill(LinearGradient(colors: [Color(white: 0.98), Color(white: 0.55), Color(white: 0.85)],
                             startPoint: .topLeading, endPoint: .bottomTrailing))
        .shadow(color: .black.opacity(0.4), radius: 1.5, x: 1, y: 1.5)
        .frame(width: 30, height: 30)
    }

    private func speaker(diameter: CGFloat) -> some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [Color(white: 0.98), Color(white: 0.5), Color(white: 0.85)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().fill(Color(0.20, 0.13, 0.09)).padding(6)
            Canvas { context, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                let r = size.width / 2 - 8
                var y = -r
                var row = 0
                while y <= r {
                    var x = -r + (row % 2 == 0 ? 0 : 3)
                    while x <= r {
                        if x * x + y * y < (r - 2) * (r - 2) {
                            context.fill(Path(ellipseIn: CGRect(x: c.x + x - 1.3, y: c.y + y - 1.3, width: 2.6,
                                                                height: 2.6)),
                                         with: .color(Color(0.85, 0.76, 0.58).opacity(0.85)))
                        }
                        x += 6
                    }
                    y += 5.2
                    row += 1
                }
            }
            Circle().fill(RadialGradient(colors: [.white.opacity(0.18), .clear], center: UnitPoint(x: 0.35, y: 0.3),
                                         startRadius: 0, endRadius: diameter * 0.5))
                .padding(6)
            ZStack {
                Circle().fill(LinearGradient(colors: [Color(white: 0.98), Color(white: 0.6)], startPoint: .top,
                                             endPoint: .bottom))
                Circle().fill(Color(0.65, 0.12, 0.08)).padding(4)
            }
            .frame(width: 18, height: 18)
        }
        .frame(width: diameter, height: diameter)
        .shadow(color: .black.opacity(0.35), radius: 3, x: 2, y: 3)
    }
}

/// Tolex: a fine pebbled grain.
private struct TolexGrain: View {
    var body: some View {
        Canvas { context, size in
            var rng = DeckRandom(17)
            for _ in 0..<Int(size.width * size.height / 26) {
                let p = CGPoint(x: rng.range(0, size.width), y: rng.range(0, size.height))
                let s = rng.range(0.8, 2.4)
                let light = rng.unit() > 0.5
                context.fill(Path(ellipseIn: CGRect(x: p.x, y: p.y, width: s, height: s * rng.range(0.6, 1.2))),
                             with: .color(light ? .white.opacity(rng.range(0.04, 0.10))
                                                : .black.opacity(rng.range(0.06, 0.16))))
            }
        }
        .allowsHitTesting(false)
    }
}

/// Flecks in the cream deck panel.
private struct Speckle: View {
    var body: some View {
        Canvas { context, size in
            var rng = DeckRandom(29)
            for _ in 0..<Int(size.width * size.height / 140) {
                let p = CGPoint(x: rng.range(0, size.width), y: rng.range(0, size.height))
                let s = rng.range(0.6, 1.6)
                context.fill(Path(ellipseIn: CGRect(x: p.x, y: p.y, width: s, height: s)),
                             with: .color(Color(0.45, 0.35, 0.22).opacity(rng.range(0.08, 0.25))))
            }
        }
        .allowsHitTesting(false)
    }
}

/// The lid's lining: a small red check.
private struct Gingham: View {
    var body: some View {
        Canvas { context, size in
            let step: CGFloat = 12
            var x: CGFloat = 0
            while x < size.width {
                context.fill(Path(CGRect(x: x, y: 0, width: step / 2, height: size.height)),
                             with: .color(Color(0.72, 0.16, 0.14).opacity(0.30)))
                x += step
            }
            var y: CGFloat = 0
            while y < size.height {
                context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: step / 2)),
                             with: .color(Color(0.72, 0.16, 0.14).opacity(0.30)))
                y += step
            }
        }
        .allowsHitTesting(false)
    }
}
