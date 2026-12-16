import SwiftUI

/// Everything of `GiftPost` over the deck: the pressing screen, or what came
/// in. Nothing at all when there's neither.
struct GiftLayer: View {
    let gifts: GiftPost

    var body: some View {
        ZStack {
            if let press = gifts.pressing {
                GiftPressView(press: press) { gifts.close() }
                    .transition(.opacity)
            }
            if let arrival = gifts.arrival {
                Group {
                    if arrival.gift != nil {
                        GiftArrivalView(arrival: arrival, gifts: gifts)
                    } else {
                        LostGiftView(arrival: arrival) { gifts.close() }
                    }
                }
                .id(ObjectIdentifier(arrival))
            }
        }
    }
}

/// The mailer, and over it what can be done: the buttons, once the record's
/// out, and a way to close it.
private struct GiftArrivalView: View {
    let arrival: GiftArrival
    let gifts: GiftPost

    var body: some View {
        ZStack {
            MailerLayer(arrival: arrival)
            GiftControls(arrival: arrival, gifts: gifts)
        }
    }
}

struct GiftControls: View {
    let arrival: GiftArrival
    let gifts: GiftPost

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width / 1280, geo.size.height / 720)
            let open = arrival.stage == .open, sealed = arrival.stage == .sealed
            GiftPill(title: "Play It", primary: true, scale: s) { gifts.playArrival() }
                .fixedSize()
                .overlay(alignment: .topLeading) {
                    Text(arrival.isSaved ? "Saved on your shelf, under From friends"
                         : "It couldn't be saved on your shelf. Keep the link.")
                        .font(.system(size: max(15 * s, 12), weight: .medium))
                        .foregroundStyle(Color(red: 0.91, green: 0.85, blue: 0.79).opacity(0.62))
                        .fixedSize()
                        .offset(y: 52 * s + max(16 * s, 12))
                }
            .frame(width: 350 * s, alignment: .leading)
            .position(x: geo.size.width / 2 + (1001 - 640) * s, y: geo.size.height / 2 + (452 - 360) * s)
            .opacity(open ? 1 : 0)
            .allowsHitTesting(open)
            .accessibilityHidden(!open)

            Text("Pull the red tab to the left")
                .font(.system(size: max(17 * s, 12), weight: .medium))
                .foregroundStyle(Color(red: 0.91, green: 0.85, blue: 0.79).opacity(0.85))
                .position(x: geo.size.width / 2, y: geo.size.height / 2 + (614 - 360) * s)
                .opacity(sealed ? 1 : 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            ClosePill(title: "Close") { gifts.close() }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(.top, 54)
                .padding(.trailing, 34)
                .opacity(open || sealed ? 1 : 0)
        }
        .animation(.easeInOut(duration: arrival.reduceMotion ? GiftArrival.Pace.fade : GiftArrival.Pace.buttons), value: arrival.stage)
    }
}

/// The pills beside the note and under the pressing screen's words, in the
/// design's size.
struct GiftPill: View {
    let title: String
    let primary: Bool
    let scale: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 19 * scale, weight: primary ? .bold : .semibold))
                .foregroundStyle(primary ? Color(red: 0.09, green: 0.063, blue: 0.05) : .white.opacity(0.92))
                .padding(.horizontal, (primary ? 26 : 22) * scale)
                .frame(height: 52 * scale)
                .background(Capsule().fill(primary ? Color(red: 0.969, green: 0.949, blue: 0.918) : .white.opacity(0.14)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// A link that can't be read: a short note about it.
struct LostGiftView: View {
    let arrival: GiftArrival
    let close: () -> Void
    @State private var isUp = false

    var body: some View {
        let failure = arrival.parcel.failure ?? .broken
        ZStack {
            Color(red: 0.043, green: 0.02, blue: 0.016).opacity(0.79)
                .contentShape(Rectangle())
                .onTapGesture {}
            VStack(alignment: .leading, spacing: 12) {
                Text(failure.title)
                    .font(.system(size: 25, weight: .heavy, design: .serif))
                Text(failure.told)
                    .font(.system(size: 16, design: .serif))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                CratePill(title: "OK", primary: true, scale: 1.15, onPaper: true, action: close)
                    .padding(.top, 8)
            }
            .foregroundStyle(CrateInk.ink)
            .frame(width: 340, alignment: .leading)
            .padding(30)
            .background(RoundedRectangle(cornerRadius: 3).fill(CrateInk.litPaper)
                .shadow(color: .black.opacity(0.5), radius: 22, y: 14))
            .rotationEffect(.degrees(-1))
        }
        .opacity(isUp && arrival.stage != .leaving ? 1 : 0)
        .animation(.easeInOut(duration: GiftArrival.Pace.fade), value: arrival.stage == .leaving)
        .onAppear { withAnimation(.easeInOut(duration: GiftArrival.Pace.fade)) { isUp = true } }
        .accessibilityAddTraits(.isModal)
    }
}
