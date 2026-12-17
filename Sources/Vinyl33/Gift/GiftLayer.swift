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
            GiftButton(title: "Play It", width: 190 * s, height: 58 * s) { gifts.playArrival() }
                .overlay(alignment: .topLeading) {
                    Text(arrival.isSaved ? "Saved on your shelf, under From friends"
                         : "It couldn't be saved on your shelf. Keep the link.")
                        .font(.gift(max(16 * s, 12), 600))
                        .foregroundStyle(GiftInk.pale)
                        .fixedSize()
                        .offset(y: 58 * s + max(14 * s, 10))
                }
            .frame(width: 350 * s, alignment: .leading)
            .position(x: geo.size.width / 2 + (1001 - 640) * s, y: geo.size.height / 2 + (329 - 360) * s)
            .opacity(open ? 1 : 0)
            .allowsHitTesting(open)
            .accessibilityHidden(!open)

            Text("Pull the red tab to the left")
                .font(.gift(max(17 * s, 12), 600))
                .foregroundStyle(.white.opacity(0.85))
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

/// A link that can't be read: what became of it, written on a sleeve with
/// nothing in it.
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
            VStack(spacing: 0) {
                GiftSleeve(saying: failure.title, size: 330)
                    .shadow(color: .black.opacity(0.55), radius: 22, y: 14)
                    .rotationEffect(.degrees(-2))
                    .accessibilityAddTraits(.isHeader)
                Text(failure.told)
                    .font(.gift(16.5, 600))
                    .foregroundStyle(.white.opacity(0.88))
                    .lineSpacing(3)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: 400)
                    .padding(.top, 28)
                GiftButton(title: "OK", width: 112, height: 46, action: close)
                    .padding(.top, 20)
            }
        }
        .opacity(isUp && arrival.stage != .leaving ? 1 : 0)
        .animation(.easeInOut(duration: GiftArrival.Pace.fade), value: arrival.stage == .leaving)
        .onAppear { withAnimation(.easeInOut(duration: GiftArrival.Pace.fade)) { isUp = true } }
        .accessibilityAddTraits(.isModal)
    }
}
