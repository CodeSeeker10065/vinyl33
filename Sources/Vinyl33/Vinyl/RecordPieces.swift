import AppKit
import SwiftUI

// Record parts shared by the queue bin and the deck's drop-onto-the-
// turntable flight: a sleeve, its back, and the vinyl inside it.

/// A queue song's cover art (loaded once, cached by ArtworkLoader).
private struct CoverLoader: ViewModifier {
    let artwork: String
    @Binding var image: NSImage?

    func body(content: Content) -> some View {
        content.task(id: artwork) {
            guard !artwork.isEmpty,
                  let url = URL(string: PlayerController.upgradedArtworkURL(artwork)) else { return }
            image = await ArtworkLoader.shared.image(for: url)
        }
    }
}

/// The front of a record sleeve: its cover, or a printed placeholder in a
/// colour of its own while the cover loads (or when there is none).
struct SleeveFront: View {
    let item: QueueItem
    let size: CGFloat
    var played = false
    /// Drawn like the deck's own sleeve (on the deck, after "Play now").
    var deckStyle = false

    @State private var image: NSImage?

    init(item: QueueItem, size: CGFloat, played: Bool = false, deckStyle: Bool = false) {
        self.item = item
        self.size = size
        self.played = played
        self.deckStyle = deckStyle
        // A cover already loaded shows at once (no placeholder flash).
        _image = State(initialValue: ArtworkLoader.shared.cachedImage(forArtwork: item.artwork))
    }

    var body: some View {
        let corner: CGFloat = deckStyle ? 6 : 3
        return ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                placeholder
            }
            // Cardboard edge highlight + a touch of wear.
            LinearGradient(colors: [.white.opacity(0.10), .clear, .black.opacity(0.18)],
                           startPoint: .top, endPoint: .bottom)
                .opacity(deckStyle ? 0 : 1)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner))
        .overlay(RoundedRectangle(cornerRadius: corner)
            .stroke(deckStyle ? .white.opacity(0.10) : .black.opacity(0.4), lineWidth: 1))
        .saturation(played ? 0.35 : 1)
        .modifier(CoverLoader(artwork: item.artwork, image: $image))
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(colors: [Color(hue: item.hue, saturation: 0.55, brightness: 0.62),
                                    Color(hue: item.hue, saturation: 0.65, brightness: 0.30)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(spacing: size * 0.03) {
                Text(item.title)
                    .font(.system(size: size * 0.085, weight: .heavy, design: .serif))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                Text(item.artist)
                    .font(.system(size: size * 0.05, design: .serif))
                    .opacity(0.75)
                    .lineLimit(1)
            }
            .foregroundStyle(.white.opacity(0.9))
            .padding(size * 0.1)
        }
    }
}

/// The back of a sleeve (what you see of records flipped toward you):
/// plain card, black or kraft, with a faint track list and the title.
struct SleeveBack: View {
    let item: QueueItem
    let size: CGFloat

    var body: some View {
        SleeveCard(kraft: Int(item.hue * 1000) % 3 == 0, title: item.title, seed: Int(item.hue * 97), size: size)
    }
}

/// A sleeve's back with nothing on it to tell whose it is (a shuffle's
/// records lying face down): the same card and faint lines, no title.
struct PlainSleeveBack: View {
    let kraft: Bool
    let size: CGFloat

    var body: some View {
        SleeveCard(kraft: kraft, title: nil, seed: 2, size: size)
    }
}

/// The card of a sleeve's back.
struct SleeveCard: View {
    let kraft: Bool
    let title: String?
    /// Sets the faint lines' lengths.
    let seed: Int
    let size: CGFloat

    var body: some View {
        let card = kraft ? Color(red: 0.55, green: 0.50, blue: 0.42) : Color(white: 0.11)
        let ink = kraft ? Color.black.opacity(0.45) : Color.white.opacity(0.28)
        return ZStack(alignment: .topLeading) {
            card
            LinearGradient(colors: [.white.opacity(0.06), .clear, .black.opacity(0.25)],
                           startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: size * 0.035) {
                if let title {
                    Text(title.uppercased())
                        .font(.system(size: size * 0.06, weight: .heavy))
                        .kerning(1)
                        .lineLimit(1)
                        .foregroundStyle(ink.opacity(1.6))
                }
                ForEach(0..<6, id: \.self) { i in
                    Capsule()
                        .fill(ink.opacity(0.6))
                        .frame(width: size * (0.35 + 0.08 * CGFloat((i * 37 + seed) % 5)),
                               height: size * 0.012)
                }
            }
            .padding(size * 0.09)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(.black.opacity(0.45), lineWidth: 1))
    }
}

/// The vinyl itself, its centre label printed with the song, exactly as
/// the deck's turntable draws it (so a record from the crate looks the
/// same in the crate, in flight and on the platter).
struct VinylDisc: View {
    let item: QueueItem
    let diameter: CGFloat
    /// The record's turn on the platter, degrees.
    var angle: Double = 0

    var body: some View {
        PressingReader(source: .artwork(item.artwork), title: item.title) { pressing in
            RecordDiscFace(title: item.title, artist: item.artist, diameter: diameter,
                           angle: angle, pressing: pressing)
        }
    }
}

/// A vinyl record seen from above: grooves and a printed centre label that
/// turn with the record, a sheen that doesn't, and the spindle.
struct RecordDiscFace: View {
    let title: String
    let artist: String
    let diameter: CGFloat
    var angle: Double = 0
    /// Coloured vinyl (nil: classic black).
    var pressing: VinylPressing? = nil
    /// Pressed for a friend: a white label, written on by hand.
    var written: GiftCard? = nil

    private var labelColor: Color { Color(red: 0.14, green: 0.08, blue: 0.07) }
    private var accent: Color { Color(red: 0.98, green: 0.72, blue: 0.55) }

    var body: some View {
        ZStack {
            // Spinning disc + label (the label text rotates with the record,
            // like the real thing — readable when paused).
            ZStack {
                if let pressing {
                    PressedVinylBody(pressing: pressing, diameter: diameter)
                } else {
                    Circle()
                        .fill(RadialGradient(colors: [Color(white: 0.15), Color(white: 0.045)],
                                             center: .center,
                                             startRadius: 0, endRadius: diameter / 2))
                }
                ForEach(0..<10, id: \.self) { i in
                    Circle()
                        .stroke(Color.white.opacity(i % 3 == 0 ? 0.065 : 0.035),
                                lineWidth: 0.8)
                        .frame(width: diameter * (0.40 + 0.058 * CGFloat(i)),
                               height: diameter * (0.40 + 0.058 * CGFloat(i)))
                }
                if let written {
                    WhiteLabel(card: written, diameter: diameter * 0.38).equatable()
                } else {
                    label
                }
            }
            .rotationEffect(.degrees(angle))

            // Static sheen over the spinning surface
            AngularGradient(
                gradient: Gradient(stops: [
                    .init(color: .clear, location: 0.00),
                    .init(color: .white.opacity(0.09), location: 0.05),
                    .init(color: .clear, location: 0.12),
                    .init(color: .clear, location: 0.49),
                    .init(color: .white.opacity(0.06), location: 0.55),
                    .init(color: .clear, location: 0.62),
                ]),
                center: .center, angle: .degrees(-35))
                .clipShape(Circle())
                .allowsHitTesting(false)
            if let pressing {
                PressedVinylLight(pressing: pressing, diameter: diameter, angle: angle)
            }

            // Spindle
            Circle()
                .fill(Color.black.opacity(0.9))
                .frame(width: diameter * 0.035, height: diameter * 0.035)
            Circle()
                .fill(LinearGradient(colors: [Color(white: 0.85), Color(white: 0.5)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: diameter * 0.016, height: diameter * 0.016)
        }
        .frame(width: diameter, height: diameter)
    }

    private var label: some View {
        ZStack {
            Circle().fill(labelColor)
            Circle()
                .stroke(accent.opacity(0.5), lineWidth: 1)
                .padding(diameter * 0.006)

            VStack(spacing: diameter * 0.014) {
                Text(title)
                    .font(.system(size: diameter * 0.045, weight: .bold, design: .serif))
                    .foregroundStyle(accent)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: diameter * 0.30)
                Text(artist)
                    .font(.system(size: diameter * 0.028, design: .serif))
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)
                    .frame(maxWidth: diameter * 0.28)
                Text("· YOUTUBE MUSIC ·")
                    .font(.system(size: diameter * 0.016, weight: .semibold))
                    .kerning(1.5)
                    .foregroundStyle(.white.opacity(0.30))
                    .padding(.top, diameter * 0.012)
            }
        }
        .frame(width: diameter * 0.40, height: diameter * 0.40)
    }
}

/// A whole record in its sleeve; pulled out, the vinyl slides half out.
struct RecordFace: View {
    let item: QueueItem
    let size: CGFloat
    /// The camera sees the back of the sleeve.
    let showBack: Bool
    let vinylOut: Bool
    let played: Bool

    /// How far the vinyl slides out, as a fraction of the sleeve.
    nonisolated static let vinylSlide: CGFloat = 0.42

    var body: some View {
        ZStack {
            if showBack {
                // Seen from behind, the projection turns it upside down:
                // pre-flip so the back reads the right way up.
                SleeveBack(item: item, size: size)
                    .scaleEffect(x: 1, y: -1)
            } else {
                VinylDisc(item: item, diameter: size * 0.96)
                    .shadow(color: .black.opacity(0.5), radius: 8, x: 4, y: 4)
                    .offset(x: vinylOut ? size * Self.vinylSlide : 0)
                    .animation(.spring(response: 0.6, dampingFraction: 0.8).delay(vinylOut ? 0.18 : 0),
                               value: vinylOut)
                SleeveFront(item: item, size: size, played: played)
                    .shadow(color: .black.opacity(0.45), radius: 8, y: -2)
            }
        }
        .frame(width: size, height: size)
    }
}

extension QueueItem {
    /// A colour of its own (stable per title; hashValue changes per launch).
    var hue: Double {
        let seed = title.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 7919 }
        return Double(seed % 360) / 360
    }
}

/// Where the pulled-out record is on screen when "Play now" sends its vinyl
/// to the turntable (the deck's coordinates).
struct RecordDropOrigin: Equatable {
    var vinylCenter: CGPoint
    var vinylDiameter: CGFloat
    var sleeveCenter: CGPoint
    var sleeveSize: CGFloat
    var sleeveSpin: Double
}
