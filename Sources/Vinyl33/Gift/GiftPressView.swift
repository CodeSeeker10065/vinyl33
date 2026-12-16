import SwiftUI

/// Pressing a mixtape for a friend: its white-label record, taking the words
/// as they're typed, the songs that go with it, and one button.
struct GiftPressView: View {
    @Bindable var press: GiftPress
    let onClose: () -> Void

    @Environment(\.deckLight) private var light
    @FocusState private var focus: Field?

    private enum Field { case label, to, from, note }

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width / 1280, geo.size.height / 720)
            ZStack {
                // The deck's own light, as behind the shelf, darker.
                BackgroundView(artwork: light)
                    .overlay(Color(red: 0.043, green: 0.02, blue: 0.016).opacity(0.62))
                    .contentShape(Rectangle())
                    .onTapGesture { focus = nil }

                ZStack(alignment: .topLeading) {
                    RecordDiscFace(title: "", artist: "", diameter: 500 * s, written: press.card)
                        .shadow(color: .black.opacity(0.6), radius: 20 * s, y: 12 * s)
                        .offset(x: 52 * s, y: 96 * s)
                        .accessibilityHidden(true)
                    words(s)
                        .frame(width: 602 * s, alignment: .leading)
                        .offset(x: 620 * s, y: 72 * s)
                }
                .frame(width: 1280 * s, height: 720 * s, alignment: .topLeading)

                ClosePill(title: "Close", action: onClose)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(.top, 20)
                    .padding(.trailing, 34)
            }
        }
        .onAppear { focus = .to }
    }

    private func words(_ s: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Press a record for a friend")
                .font(.system(size: 34 * s, weight: .heavy, design: .serif))
                .foregroundStyle(Color(red: 0.965, green: 0.918, blue: 0.859))
                .frame(height: 40 * s)
                .padding(.bottom, 24 * s)

            HStack(spacing: 16 * s) {
                field("On the label", $press.label, .label, s, width: 250)
                field("To", $press.to, .to, s, width: 160)
                field("From", $press.from, .from, s, width: 160)
            }
            .padding(.bottom, 20 * s)
            field("Your note", $press.note, .note, s, width: 602, lines: 4)
                .padding(.bottom, 20 * s)

            songs(s)
                .frame(height: 148 * s)
                .padding(.bottom, 14 * s)

            HStack(spacing: 20 * s) {
                GiftPill(title: press.isCopied ? "Link Copied ✓" : "Press It and Copy the Link", primary: true, scale: s) {
                    press.press()
                }
                .disabled(!press.canPress)
                .opacity(press.canPress ? 1 : 0.45)
                .fixedSize()
                Text(press.isCopied ? "Paste it to \(press.to.isEmpty ? "your friend" : press.to) in any chat." : press.told)
                    .font(.system(size: max(16 * s, 11)))
                    .foregroundStyle(Color(red: 0.85, green: 0.776, blue: 0.714))
                    .lineLimit(3)
                    .minimumScaleFactor(0.8)
                    .contentTransition(.opacity)
            }
            .animation(.easeInOut(duration: 0.3), value: press.isCopied)
        }
    }

    private func field(_ title: String, _ text: Binding<String>, _ field: Field, _ s: CGFloat,
                       width: CGFloat, lines: Int = 1) -> some View {
        // One line is written smaller when there's more of it, never cut off.
        // (It needs a little room to spare, or AppKit draws it too high.)
        let size = lines > 1 ? 22 * s : Handwriting.size(text.wrappedValue, fitting: (width - 32) * s - 10, upTo: 25 * s)
        return VStack(alignment: .leading, spacing: 2 * s) {
            Text(title)
                .font(.system(size: max(14 * s, 10.5)))
                .foregroundStyle(Color(red: 0.85, green: 0.776, blue: 0.714))
            Group {
                // (No line can be the last there's room for: AppKit then draws
                // this font too high, or leaves lines out.)
                if lines > 1 {
                    ScrollView(.vertical, showsIndicators: false) {
                        TextField("", text: text, axis: .vertical).lineLimit(lines...)
                    }
                    .frame(height: 114 * s)
                } else {
                    TextField("", text: text)
                        .frame(height: 32 * s)
                }
            }
                .textFieldStyle(.plain)
                .font(Handwriting.font(size))
                .foregroundStyle(.white)
                .tint(.white)
                .focused($focus, equals: field)
                .accessibilityLabel(title)
        }
        .padding(EdgeInsets(top: 9 * s, leading: 16 * s, bottom: 0, trailing: 16 * s))
        .frame(width: width * s, height: (lines > 1 ? 144 : 74) * s, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 14 * s).fill(.white.opacity(focus == field ? 0.12 : 0.08)))
        .contentShape(Rectangle())
        .onTapGesture { focus = field }
    }

    /// Down one column and then the next; a long mixtape scrolls.
    private func songs(_ s: CGFloat) -> some View {
        let songs = press.gift.songs
        let half = max((songs.count + 1) / 2, 4)
        return ScrollView(.vertical, showsIndicators: false) {
            HStack(alignment: .top, spacing: 16 * s) {
                ForEach([0, 1], id: \.self) { column in
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(songs.enumerated().dropFirst(column * half).prefix(half)), id: \.offset) { index, song in
                            (Text("\(index + 1). \(song.title)").foregroundColor(Color(red: 0.914, green: 0.851, blue: 0.792))
                             + Text("  " + song.artist).foregroundColor(Color(red: 0.914, green: 0.851, blue: 0.792).opacity(0.55)))
                                .font(.system(size: max(16 * s, 11)))
                                .lineLimit(1)
                                .frame(height: 28 * s)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .mask {
            // Songs under the edge fade out: there's more.
            LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: half > 5 ? 0.82 : 1),
                                   .init(color: half > 5 ? .clear : .black, location: 1)], startPoint: .top, endPoint: .bottom)
        }
    }
}

extension EnvironmentValues {
    /// The playing song's cover, whose light fills the room.
    @Entry var deckLight: NSImage?
}
