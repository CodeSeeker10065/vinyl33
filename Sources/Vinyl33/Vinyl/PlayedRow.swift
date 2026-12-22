import AppKit
import SwiftUI

// MARK: - How the bottom bar shares its width

/// The bottom bar's width, in three steps. The played records get the room
/// that's left first; the song name and the progress line have set widths and
/// give way only in smaller windows.
enum BarRoom: Equatable, Sendable {
    /// 1200 pt wide or more.
    case roomy
    /// 1000 to 1200.
    case snug
    /// Under 1000 (the window's smallest is 900).
    case tight

    init(width: CGFloat) {
        self = width >= 1200 ? .roomy : width >= 1000 ? .snug : .tight
    }

    /// The song name: no wider than `upperBound`, and it gives way down to `lowerBound`.
    var name: ClosedRange<CGFloat> {
        switch self {
        case .roomy: 150...150
        case .snug: 70...150
        case .tight: 60...150
        }
    }

    /// The progress line, likewise.
    var progress: ClosedRange<CGFloat> {
        switch self {
        case .roomy: 120...120
        case .snug: 60...120
        case .tight: 50...120
        }
    }

    /// Lyrics and Up next keep their words (as Shelf, they drop them when tight).
    var pillWords: Bool { self != .tight }
}

/// The two ways the played row can go, kept apart so either can change alone.
@MainActor
enum BarLayout {
    /// Played sleeves overlap a little, newest on top, like sleeves leaned in
    /// a crate. Off: side by side, 10 pt apart, as before.
    static var stacksSleeves = true
    /// Search as a round magnifier that opens over the row (click or ⌘F).
    /// Off: the search field, as before.
    static var foldsSearch = false

    static let sleeve: CGFloat = 52
    static var step: CGFloat { stacksSleeves ? 38 : 62 }
    static let searchWidth: CGFloat = 150
}

/// How many played records fit whole in a width, and the width they take
/// (whole points: the sleeves' sizes and steps are).
enum PlayedRowFit {
    static func count(in width: CGFloat, sleeve: CGFloat, step: CGFloat, of total: Int) -> Int {
        guard total > 0, width >= sleeve else { return 0 }
        return min(Int(((width - sleeve) / step).rounded(.down)) + 1, total)
    }

    static func width(of count: Int, sleeve: CGFloat, step: CGFloat) -> CGFloat {
        count > 0 ? sleeve + CGFloat(count - 1) * step : 0
    }
}

// MARK: - The played row

/// The records played lately, newest first, cut to the ones that fit whole
/// (the rest scroll). Worked out again only when the records or the song
/// change, never with the bar's clock.
struct PlayedRow: View, Equatable {
    let history: HistoryStore
    /// The song on the deck (`PlayerState.trackID`), ringed in white.
    let currentID: String
    let commands: PlayerController

    /// The one the pointer is on: lifted above its neighbours.
    @State private var raised: String?

    nonisolated static func == (a: PlayedRow, b: PlayedRow) -> Bool {
        a.history === b.history && a.currentID == b.currentID && a.commands === b.commands
    }

    var body: some View {
        let _ = CratePerf.shared.countPlayedRow()
        let entries = history.entries
        let sleeve = BarLayout.sleeve, step = BarLayout.step
        GeometryReader { geo in
            let shown = PlayedRowFit.count(in: geo.size.width, sleeve: sleeve, step: step, of: entries.count)
            let _ = CratePerf.shared.notePlayedRow(shown: shown)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: step - sleeve) {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                        CrateSleeve(entry: entry, isCurrent: entry.id == currentID,
                                    onHover: { on in
                                        if on { raised = entry.id } else if raised == entry.id { raised = nil }
                                    }) {
                            commands.playFromCrate(entry)
                        }
                        // Newest on top; the one under the pointer above them all.
                        .zIndex(entry.id == raised ? Double(entries.count) : Double(entries.count - 1 - index))
                    }
                }
                .padding(.vertical, 4)
            }
            .frame(width: PlayedRowFit.width(of: shown, sleeve: sleeve, step: step), height: geo.size.height)
        }
        .frame(height: 62)
        .frame(maxWidth: PlayedRowFit.width(of: entries.count, sleeve: sleeve, step: step))
    }
}

struct CrateSleeve: View {
    let entry: HistoryEntry
    let isCurrent: Bool
    var onHover: (Bool) -> Void = { _ in }
    let action: () -> Void

    @State private var image: NSImage?
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 4).fill(Color(white: 0.14))
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "opticaldisc")
                        .font(.system(size: 16))
                        .foregroundStyle(.white.opacity(0.22))
                }
            }
            .frame(width: 52, height: 52)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(isCurrent ? .white.opacity(0.85) : .white.opacity(0.10),
                            lineWidth: isCurrent ? 1.5 : 1)
            )
            .shadow(color: .black.opacity(0.4), radius: 4, y: 3)
            .scaleEffect(hovering ? 1.08 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: hovering)
        }
        .buttonStyle(.plain)
        .onHover {
            hovering = $0
            onHover($0)
        }
        .help("\(entry.title) — \(entry.artist)")
        .shelfAnchor("crate|" + entry.id)
        .contextMenu { ShelfCrateMenuItem(entry: entry, artwork: image) }
        .task(id: entry.artworkURL) {
            if let url = URL(string: entry.artworkURL), !entry.artworkURL.isEmpty {
                image = await ArtworkLoader.shared.image(for: url)
            }
        }
    }
}

// MARK: - The song name

/// The song's name in a set width. A long one fades out at its end instead of
/// being cut with "…"; while the pointer rests on it, it drifts slowly to show
/// the rest and back (25 pt a second, 1.5 s still at each end), and goes back
/// in 0.45 s when the pointer leaves.
struct SongNameStrip: View {
    let text: String
    let width: ClosedRange<CGFloat>

    @State private var textWidth: CGFloat = 0
    @State private var boxWidth: CGFloat = 0
    @State private var hovering = false
    @State private var drift: CGFloat = 0

    static let speed: CGFloat = 25
    static let rest: Double = 1.5
    static let fade: CGFloat = 18

    private var overflow: CGFloat { max(textWidth - boxWidth, 0) }

    var body: some View {
        NameBox(lower: width.lowerBound, upper: width.upperBound) {
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
                .fixedSize()
                .onGeometryChange(for: CGFloat.self, of: { $0.size.width.rounded(.up) }) { textWidth = $0 }
                .offset(x: drift)
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { boxWidth = $0 }
        .clipped()
        .mask {
            HStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                    .frame(width: drift < 0 ? 12 : 0)
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: overflow > 0 && drift > -overflow ? Self.fade : 0)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .help(text)
        .task(id: DriftKey(hovering: hovering, overflow: overflow, text: text)) {
            guard hovering, overflow > 0 else {
                withAnimation(.easeOut(duration: 0.45)) { drift = 0 }
                return
            }
            // Past the faded end, so the last letters show clearly.
            let distance = overflow + Self.fade
            let time = Double(distance / Self.speed)
            withAnimation(.easeOut(duration: 0.45)) { drift = 0 }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Self.rest))
                guard !Task.isCancelled else { return }
                withAnimation(.linear(duration: time)) { drift = -distance }
                try? await Task.sleep(for: .seconds(time + Self.rest))
                guard !Task.isCancelled else { return }
                withAnimation(.linear(duration: time)) { drift = 0 }
                try? await Task.sleep(for: .seconds(time))
            }
        }
    }

    private struct DriftKey: Equatable {
        let hovering: Bool
        let overflow: CGFloat
        let text: String
    }
}

/// As wide as its text, but never wider than `upper`; squeezed, it gives way
/// down to `lower` (or the text's own width, if that's less). The text keeps
/// its own width inside, from the leading edge.
private struct NameBox: Layout {
    let lower: CGFloat
    let upper: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = subviews.first?.sizeThatFits(.unspecified) ?? .zero
        let most = min(ideal.width.rounded(.up), upper)
        let least = min(ideal.width.rounded(.up), lower)
        let width = min(max((proposal.width ?? most).rounded(.down), least), most)
        return CGSize(width: width, height: ideal.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: .unspecified)
    }
}

// MARK: - Search

/// The bar's search field: Return leaves the deck and shows YouTube Music's results.
struct BarSearchField: View {
    @Binding var text: String
    let onSubmit: () -> Void
    var focused: FocusState<Bool>.Binding? = nil

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white.opacity(0.35))
            field
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    @ViewBuilder private var field: some View {
        let field = TextField("search…", text: $text)
            .textFieldStyle(.plain)
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.9))
            .onSubmit(onSubmit)
        if let focused { field.focused(focused) } else { field }
    }
}

/// Search folded into a round magnifier, the size of the skip buttons. A click
/// (or ⌘F) opens the field over the start of the played row, 0.35 s; Esc,
/// clicking elsewhere or searching folds it again. Nothing else moves.
struct SearchMagnifier: View {
    @Binding var text: String
    let onSubmit: () -> Void

    @State private var open = false
    @FocusState private var focused: Bool

    var body: some View {
        Button {
            withAnimation(.easeOut(duration: 0.35)) { open = true }
            focused = true
        } label: {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white.opacity(0.75))
                .frame(width: 28, height: 28)
                .background(Circle().fill(.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .keyboardShortcut("f", modifiers: .command)
        .help("Search YouTube Music (⌘F)")
        .overlay(alignment: .leading) {
            if open {
                BarSearchField(text: $text, onSubmit: {
                    onSubmit()
                    close()
                }, focused: $focused)
                .frame(width: 180)
                .background(Capsule().fill(Color(white: 0.16)))
                .overlay(Capsule().strokeBorder(.white.opacity(0.18)))
                .shadow(color: .black.opacity(0.5), radius: 8, y: 3)
                .fixedSize()
                .onExitCommand { close() }
                .onChange(of: focused) { _, now in if !now { close() } }
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .leading)))
            }
        }
    }

    private func close() {
        withAnimation(.easeOut(duration: 0.35)) { open = false }
    }
}
