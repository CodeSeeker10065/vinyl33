import SwiftUI

/// Pressing a record for a friend: its sleeve as tall as the window, its name
/// growing as it's typed; beside it what's written on it, the songs that go
/// with it, and one button.
struct GiftPressView: View {
    @Bindable var press: GiftPress
    let onClose: () -> Void

    @Environment(\.deckLight) private var light
    /// The field being written in: who it's for, to begin with.
    @State private var focus: Field? = .to

    /// In the order Tab goes through them.
    private enum Field: Int, CaseIterable { case to, from, label, note }

    /// Where everything goes in a window: as drawn at 1280 × 720, the sleeve
    /// always filling the height.
    struct Plan: Equatable {
        let s, sleeve, disc, discX, column, x, top, bottom: CGFloat

        init(_ size: CGSize) {
            s = min(size.width / 1280, size.height / 720)
            column = 368 * s
            sleeve = min(size.height, size.width - column - 56)
            let free = size.width - sleeve - column, drawn = 192 * s
            // Room over on a wide window goes on both sides; a small one's
            // record looks out less.
            let right = free > drawn ? 34 * s + (free - drawn) / 2 : max(free * 34 / 192, 22)
            x = size.width - right - column
            disc = sleeve * 676 / 720
            discX = sleeve + min(x - sleeve - 12, 128 * s) - disc
            top = max(60 * s, 54)
            bottom = max(26 * s, 18)
        }
    }

    private var face: GiftFace {
        let going = press.gift.songs.count
        return GiftFace(card: press.gift.card, songs: going > 0 ? going : press.tracks.count)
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
                    .offset(x: plan.discX, y: (geo.size.height - plan.disc) / 2)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                GiftSleeve(face: face, size: plan.sleeve, clear: 84)
                    .equatable()
                    .shadow(color: .black.opacity(0.66), radius: 17 * s, x: 14 * s)
                    .offset(y: (geo.size.height - plan.sleeve) / 2)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                words(s)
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

    private func words(_ s: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // (A long name of one's own takes some of the friend's room.)
            let own = (press.from as NSString).size(withAttributes: [.font: GiftFaces.shared.font(18, 800)]).width + 12
            let from = min(max(own, 112), 160)
            HStack(alignment: .bottom, spacing: 18 * s) {
                line("To", $press.to, .to, s, width: 350 - from, height: 140, upTo: 104, 900)
                line("From", $press.from, .from, s, width: from, height: 140, upTo: 34, 800)
            }
            .padding(.bottom, 20 * s)
            line("On the label", $press.label, .label, s, width: 368, height: 68, upTo: 28, 800)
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

    /// One line: written smaller when there's more of it, never cut off, its
    /// letters always standing at the same height.
    private func line(_ title: String, _ text: Binding<String>, _ field: Field, _ s: CGFloat,
                      width: CGFloat, height: CGFloat, upTo most: CGFloat, _ weight: CGFloat) -> some View {
        let size = GiftFaces.shared.size(text.wrappedValue, weight, fitting: width * s - 10, upTo: most * s)
        let font = GiftFaces.shared.font(size, weight)
        let foot = (field == .label ? 18 : 22) * s + font.descender
        return frame(title, field, s, width: width, height: height) {
            written(title, text, field, font)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, foot)
        }
    }

    private func note(_ s: CGFloat) -> some View {
        // A long one is written smaller; only at its smallest does it scroll.
        let top = max(14 * s, 10.5) + 8 * s, bottom = 5 * s
        let room = CGSize(width: 368 * s - 8, height: 144 * s - top - bottom - 2)
        let size = GiftFaces.shared.size(press.note, 500, fitting: room, upTo: max(20 * s, 13), least: 11, spacing: 0.2)
        return frame("Your note", .note, s, width: 368, height: 144) {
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
            .frame(width: width * s, height: height * s)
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
