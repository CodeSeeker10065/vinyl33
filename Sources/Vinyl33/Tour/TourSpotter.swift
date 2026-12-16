import SwiftUI

// How the tour knows where the deck's controls are: each says where its
// corners lie in the window, from the live layout, while the tour is on.
// With it off there's nothing here but an empty background.

extension EnvironmentValues {
    @Entry var welcomeTour: WelcomeTour?
}

extension View {
    /// This control is a stop of the welcome tour (while it's `there`).
    func tourStop(_ stop: TourStop, _ shape: TourShape, there: Bool = true) -> some View {
        background { TourSpotter(stop: stop, shape: shape, there: there) }
    }
}

private struct TourSpotter: View {
    let stop: TourStop
    let shape: TourShape
    let there: Bool
    @Environment(\.welcomeTour) private var tour

    var body: some View {
        if there, let tour, tour.isOn {
            // Corners, not a frame: a turned sleeve's frame is only the
            // upright box round it.
            Color.clear
                .overlay(alignment: .topLeading) { corner(0, tour) }
                .overlay(alignment: .topTrailing) { corner(1, tour) }
                .overlay(alignment: .bottomLeading) { corner(2, tour) }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .onDisappear { tour.gone(stop) }
        }
    }

    private func corner(_ index: Int, _ tour: WelcomeTour) -> some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onGeometryChange(for: CGPoint.self) { $0.frame(in: .global).origin } action: {
                tour.corner(index, of: stop, shape: shape, at: $0)
            }
    }
}
