import SwiftUI

/// Pressing a record for a friend: its sleeve, the record looking out of it,
/// written on as it's typed; beside it what's written, the songs that go with
/// it, and one button.
struct GiftPressView: View {
    @Bindable var press: GiftPress
    let onClose: () -> Void

    @Environment(\.deckLight) private var light
    @Environment(\.displayScale) private var pixels
    /// The field being written in: who it's for, to begin with.
    @State private var focus: Field? = .to

    /// In the order Tab goes through them.
    private enum Field: Int, CaseIterable { case to, from, label, note }

    /// Where everything goes in a window, as drawn at 1280 × 720: the whole
    /// sleeve in sight, its record out of it to the right.
    struct Plan: Equatable {
        let s, sleeve, disc, column, x, top, bottom: CGFloat
        /// Their middles.
        let sleeveAt, discAt: CGPoint

        init(_ size: CGSize) {
            s = min(size.width / 1280, size.height / 720)
            column = 368 * s
            // As wide as the sleeve with its record, in sleeves.
            let both: CGFloat = 1.268, sides = 46 * s + max(34 * s, 22), between = max(50 * s, 32)
            sleeve = min(size.height * 0.861, (size.width - column - sides - between) / both)
            // Room over on a wide window goes on both sides.
            let over = max(size.width - sides - both * sleeve - between - column, 0) / 2
            x = size.width - max(34 * s, 22) - over - column
            disc = sleeve * 0.948
            let left = 46 * s + over, middle = size.height * 0.515
            sleeveAt = CGPoint(x: left + sleeve / 2, y: middle)
            discAt = CGPoint(x: left + both * sleeve - disc / 2, y: middle)
            top = max(60 * s, 54)
            bottom = max(26 * s, 18)
        }

        /// Half the row, for who it's for or from, on a screen of so many pixels
        /// to a point. Every edge goes on a whole pixel, so of two halves of
        /// 236¼ one can come out a pixel wider than the other. Then both are as
        /// wide as the one that leaves what's between them nearer what it should be.
        func half(pixels: CGFloat) -> CGFloat {
            func edge(_ at: CGFloat) -> CGFloat { (at * pixels).rounded() / pixels }
            let between = 18 * s, half = (column - between) / 2, end = x + column
            let to = edge(x + half) - edge(x), from = edge(end) - edge(end - half)
            return edge(end - half) - edge(x + half) > between ? max(to, from) : min(to, from)
        }
    }

    private var face: GiftFace {
        let going = press.gift.songs.count
        let shade = Handwriting.shade(press.gift.songs.first?.videoId ?? "")
        return GiftFace(card: press.gift.card, songs: going > 0 ? going : press.tracks.count, shade: shade)
    }

    var body: some View {
        GeometryReader { geo in
            let plan = Plan(geo.size), s = plan.s
            ZStack(alignment: .topLeading) {
                // The deck's own light, as behind the shelf, darker.
                BackgroundView(artwork: light)
                    .overlay(Color(red: 0.043, green: 0.02, blue: 0.016).opacity(0.62))
                    .contentShape(Rectangle())
                    .onTapGesture { focus = nil }

                RecordDiscFace(title: "", artist: "", diameter: plan.disc)
                    .shadow(color: .black.opacity(0.5), radius: 12 * s, x: 4 * s, y: 6 * s)
                    .position(plan.discAt)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                GiftSleeve(face: face, size: plan.sleeve)
                    .equatable()
                    .shadow(color: .black.opacity(0.6), radius: 20 * s, x: 8 * s, y: 12 * s)
                    .rotationEffect(.degrees(-1.2))
                    .position(plan.sleeveAt)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true) // (the fields say it)
                words(s, half: plan.half(pixels: pixels))
                    .padding(.top, plan.top)
                    .padding(.bottom, plan.bottom)
                    .frame(width: plan.column, height: geo.size.height, alignment: .topLeading)
                    .offset(x: plan.x)

                ClosePill(title: "Close", action: onClose)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(.top, 20)
                    .padding(.trailing, 34)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Press a record for a friend")
    }

    private func words(_ s: CGFloat, half: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 368 * s - 2 * half) {
                name("To", $press.to, .to, s, half, 900)
                name("From", $press.from, .from, s, half, 800)
            }
            .padding(.bottom, 20 * s)
            label(s)
                .padding(.bottom, 18 * s)
            note(s)
                .padding(.bottom, 14 * s)
            songs(s)
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.bottom, 14 * s)
            GiftButton(title: press.isCopied ? "Link Copied ✓" : "Press It and Copy the Link", width: 368 * s, height: max(62 * s, 42),
                       look: press.isCopied ? .white : .orange) { press.press() }
                .disabled(!press.canPress)
                .opacity(press.canPress ? 1 : 0.45)
                .padding(.bottom, 11 * s)
            Text(press.isCopied ? "Paste it to \(press.to.isEmpty ? "your friend" : press.to) in any chat." : press.told)
                .font(.gift(max(14 * s, 11), 600))
                .foregroundStyle(GiftInk.pale)
                .lineLimit(3)
                .minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
        }
        .animation(.easeInOut(duration: 0.3), value: press.isCopied)
    }

    /// Who it's for, or from: half the row each, and always written the same
    /// size. A long one scrolls.
    private func name(_ title: String, _ text: Binding<String>, _ field: Field, _ s: CGFloat, _ half: CGFloat, _ weight: CGFloat) -> some View {
        line(title, text, field, s, width: half, height: 58, GiftFaces.shared.font(max(17 * s, 11.5), weight))
    }

    /// Written smaller when there's more of it, never cut off.
    private func label(_ s: CGFloat) -> some View {
        let size = GiftFaces.shared.size(press.label, 800, fitting: 368 * s - 10, upTo: 28 * s)
        return line("On the label", $press.label, .label, s, width: 368 * s, height: 68, GiftFaces.shared.font(size, 800))
    }

    /// One line, its letters always standing at the same height.
    private func line(_ title: String, _ text: Binding<String>, _ field: Field, _ s: CGFloat,
                      width: CGFloat, height: CGFloat, _ font: NSFont) -> some View {
        frame(title, field, s, width: width, height: height) {
            written(title, text, field, font)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 18 * s + font.descender)
        }
    }

    private func note(_ s: CGFloat) -> some View {
        // A long one is written smaller; only at its smallest does it scroll.
        let top = max(14 * s, 10.5) + 8 * s, bottom = 5 * s
        let room = CGSize(width: 368 * s - 8, height: 144 * s - top - bottom - 2)
        let size = GiftFaces.shared.size(press.note, 500, fitting: room, upTo: max(20 * s, 13), least: 11, spacing: 0.2)
        return frame("Your note", .note, s, width: 368 * s, height: 144) {
            ScrollView(.vertical, showsIndicators: false) {
                written("Your note", $press.note, .note, GiftFaces.shared.font(size, 500), lines: 3)
            }
            .padding(.top, top)
            .padding(.bottom, bottom)
        }
    }

    private func written(_ title: String, _ text: Binding<String>, _ field: Field, _ font: NSFont, lines: Int = 1) -> some View {
        GiftField(title: title, text: text, font: font, lines: lines, hasKeys: focus == field) { has in
            if has, focus != field { focus = field } else if !has, focus == field { focus = nil }
        } onTab: { step in
            let all = Field.allCases
            focus = all[(field.rawValue + step + all.count) % all.count]
        }
    }

    /// No box: what it is over it, and a line under it, orange while it's
    /// being written in.
    private func frame(_ title: String, _ field: Field, _ s: CGFloat, width: CGFloat, height: CGFloat,
                       @ViewBuilder _ content: () -> some View) -> some View {
        content()
            .frame(width: width, height: height * s)
            .overlay(alignment: .topLeading) {
                Text(title)
                    .font(.gift(max(14 * s, 10.5), 600))
                    .foregroundStyle(GiftInk.pale)
                    .fixedSize()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true) // (the field says it)
            }
            .overlay(alignment: .bottom) {
                Rectangle().fill(focus == field ? GiftInk.orange : .white.opacity(0.25)).frame(height: max(3 * s, 2))
            }
            .contentShape(Rectangle())
            .onTapGesture { focus = field }
    }

    /// One after another, as on the back of a sleeve; a long mixtape scrolls.
    private func songs(_ s: CGFloat) -> some View {
        let size = max(15 * s, 11.5)
        return ViewThatFits(in: .vertical) {
            liner(size)
            liner(size * 0.9)
            ScrollView(.vertical, showsIndicators: false) { liner(size * 0.9).padding(.bottom, size) }
                .mask {
                    // Songs under the edge fade out: there's more.
                    LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
        }
    }

    private func liner(_ size: CGFloat) -> some View {
        Text(Self.liner(press.gift.songs, GiftFaces.shared, size))
            .lineSpacing(size * 0.3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private static func liner(_ songs: [GiftSong], _ faces: GiftFaces, _ size: CGFloat) -> AttributedString {
        var all = AttributedString()
        for song in songs {
            // A song stays on one line where it can.
            let short = song.title.count + song.artist.count < 34
            func words(_ text: String, _ weight: CGFloat, _ color: Color) {
                var one = AttributedString(short ? text.replacingOccurrences(of: " ", with: "\u{A0}") : text)
                one.font = Font(faces.font(size, weight))
                one.foregroundColor = color
                all.append(one)
            }
            words(song.title, 800, .white)
            if !song.artist.isEmpty { words("\u{A0}\u{A0}" + song.artist, 500, .white.opacity(0.66)) }
            var space = AttributedString("    ")
            space.font = Font(faces.font(size, 500))
            all.append(space)
        }
        return all
    }
}

extension EnvironmentValues {
    /// The playing song's cover, whose light fills the room.
    @Entry var deckLight: NSImage?
}
