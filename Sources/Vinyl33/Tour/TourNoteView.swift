import SwiftUI

/// The tour's note: a small piece of cream paper saying what the lit
/// control does, with the buttons that go on or stop.
struct TourNoteView: View {
    let stop: TourStop
    let count: (index: Int, of: Int)
    let isLast: Bool
    let next: () -> Void
    let skip: () -> Void

    nonisolated static let width: CGFloat = 292
    /// Round the paper, for its shadow and its lean.
    nonisolated static let room: CGFloat = 70

    @AccessibilityFocusState private var focused: Bool

    /// The last note says where to find the tour again, whichever stop it's on.
    var again: String? { isLast ? TourAgain.text : nil }

    /// The note as VoiceOver says it.
    var spoken: String {
        "\(stop.title). \(stop.spoken)" + (isLast ? " " + TourAgain.spoken : "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(stop.title)
                    .font(.system(size: 23, weight: .heavy, design: .serif))
                    .kerning(-0.2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                KeyCapText.text(stop.text, size: 15)
                    .foregroundStyle(CrateInk.ink.opacity(0.88))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .textRenderer(KeyCapRenderer(cap: CrateInk.ink.opacity(0.11)))
                if let again {
                    KeyCapText.text(again, size: 13)
                        .foregroundStyle(CrateInk.ink.opacity(0.7))
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 6)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
            HStack(spacing: 14) {
                CratePill(title: isLast ? "Start listening" : "Next", primary: true, onPaper: true, action: next)
                    .accessibilityLabel(isLast ? "Start listening" : "Next stop")
                    .accessibilityFocused($focused)
                if !isLast {
                    Button(action: skip) {
                        Text("Skip tour")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(CrateInk.ink.opacity(0.75))
                            .frame(height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(TourAgain.plain)
                }
                Spacer(minLength: 0)
                Text("\(count.index) of \(count.of)")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(CrateInk.ink.opacity(0.69))
                    .accessibilityLabel("Stop \(count.index) of \(count.of)")
            }
            .padding(.top, 14)
        }
        .padding(EdgeInsets(top: 18, leading: 20, bottom: 16, trailing: 20))
        .frame(width: Self.width, alignment: .leading)
        .foregroundStyle(CrateInk.ink)
        .background {
            RoundedRectangle(cornerRadius: 2)
                .fill(CrateInk.litPaper)
                .shadow(color: .black.opacity(0.47), radius: 2.5, y: 2)
                .shadow(color: .black.opacity(0.73), radius: 20, y: 18)
        }
        .rotationEffect(.degrees(stop.lean))
        .padding(Self.room)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Welcome tour")
        .onAppear(perform: say)
        .onChange(of: stop) { say() }
    }

    /// VoiceOver reads the note out, and is on it.
    private func say() {
        var words = AttributedString(spoken)
        words.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(words).post()
        focused = true
    }
}
