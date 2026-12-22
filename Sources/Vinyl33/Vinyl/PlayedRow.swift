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

/// The played row's sleeves: 52 pt, side by side 10 pt apart.
enum BarLayout {
    static let sleeve: CGFloat = 52
    static let step: CGFloat = 62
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
    /// The search field is open beside it: the covers it pushed past the
    /// row's end fade out (and back in as it folds).
    var searchOpen = false

    /// The first sleeve in view, as scrolled.
    @State private var first = 0

    nonisolated static func == (a: PlayedRow, b: PlayedRow) -> Bool {
        a.history === b.history && a.currentID == b.currentID && a.commands === b.commands
            && a.searchOpen == b.searchOpen
    }

    var body: some View {
        let _ = CratePerf.shared.countPlayedRow()
        let entries = history.entries
        let sleeve = BarLayout.sleeve, step = BarLayout.step
        GeometryReader { geo in
            let shown = PlayedRowFit.count(in: geo.size.width, sleeve: sleeve, step: step, of: entries.count)
            let _ = CratePerf.shared.notePlayedRow(shown: shown)
            let width = PlayedRowFit.width(of: shown, sleeve: sleeve, step: step)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: step - sleeve) {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                        CrateSleeve(entry: entry, isCurrent: entry.id == currentID) {
                            commands.playFromCrate(entry)
                        }
                        // Past the end while search is open: faded away.
                        .opacity(searchOpen && index >= first + shown ? 0 : 1)
                        .animation(SearchMagnifier.fold, value: searchOpen)
                    }
                }
                .padding(.vertical, 4)
            }
            .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.x }) { _, now in
                CratePerf.shared.playedRowOffset = now
                first = max(Int((now / step).rounded()), 0)
            }
            // The scroller itself takes its new width at once: grown or
            // shrunk in an animation, it scrolls itself off whole records.
            // The clip round it moves instead (below).
            .scrollClipDisabled()
            .frame(width: width, height: geo.size.height)
            .transaction { $0.animation = nil }
            .frame(width: width, height: geo.size.height, alignment: .leading)
            .clipped()
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { CratePerf.shared.playedRowFrame = $0 }
        }
        .frame(height: 62)
        .frame(maxWidth: PlayedRowFit.width(of: entries.count, sleeve: sleeve, step: step))
    }
}

struct CrateSleeve: View {
    let entry: HistoryEntry
    let isCurrent: Bool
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
        .onHover { hovering = $0 }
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

/// Search, folded into a round magnifier the size of the skip buttons. A
/// click (or ⌘F, while the deck is up) unfolds it into the search field, in
/// the bar itself: it grows to 180 pt, 0.35 s ease-out, and the played row
/// slides right to make room (the covers that no longer fit fade out), so it
/// never lies over a cover. It folds back the same way as soon as it hasn't
/// the typing any more: a click anywhere else in the window, the window
/// losing the keyboard, Esc, or a search sent. Return leaves the deck and
/// shows YouTube Music's results.
struct SearchMagnifier: View {
    @Binding var text: String
    @Binding var open: Bool
    let onSubmit: () -> Void

    static let closedWidth: CGFloat = 28
    static let openWidth: CGFloat = 180
    static let fold = Animation.easeOut(duration: 0.35)

    @FocusState private var focused: Bool
    @State private var watch = SearchWatch()

    var body: some View {
        HStack(spacing: 0) {
            Button(action: unfold) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: open ? 10 : 11, weight: .bold))
                    .foregroundStyle(.white.opacity(open ? 0.35 : 0.75))
                    .frame(width: Self.closedWidth, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut("f", modifiers: .command)
            .accessibilityLabel("Search")
            .help("Search YouTube Music (⌘F)")
            if open {
                TextField("search…", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.9))
                    .focused($focused)
                    .onSubmit {
                        onSubmit()
                        fold()
                    }
                    .onExitCommand { fold() }
                    .padding(.trailing, 10)
                    .transition(.opacity)
                    .onAppear { focused = true }
            }
        }
        .frame(width: open ? Self.openWidth : Self.closedWidth, height: 28, alignment: .leading)
        .background(Capsule().fill(.white.opacity(open ? 0.07 : 0.08)))
        .clipShape(Capsule())
        .background(WindowReader { watch.window = $0 })
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) {
            watch.frame = $0
            CratePerf.shared.searchFrame = $0
        }
        .onChange(of: focused) { _, now in if !now { fold() } }
        .onChange(of: open, initial: true) { _, now in
            if now { watch.start(fold: fold) } else { watch.stop() }
        }
        .onDisappear { watch.stop() }
    }

    private func unfold() {
        withAnimation(Self.fold) { open = true }
        focused = true
    }

    private func fold() {
        guard open else { return }
        watch.stop()
        focused = false
        if let window = watch.window, window.firstResponder is NSText { window.makeFirstResponder(nil) }
        withAnimation(Self.fold) { open = false }
    }
}

/// While the search field is open: what folds it that SwiftUI doesn't see
/// (a click on something that takes no focus, the window losing the keyboard,
/// Esc anywhere).
@MainActor
final class SearchWatch {
    weak var window: NSWindow?
    /// The field, in the window's (flipped, SwiftUI) points.
    var frame: CGRect = .zero
    private var monitor: Any?
    private var resign: NSObjectProtocol?

    func start(fold: @escaping @MainActor () -> Void) {
        stop()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, let window = self.window, event.window === window else { return }
                if event.type == .keyDown {
                    if event.keyCode == 53 { fold() } // Esc
                } else if !self.frame.contains(self.point(of: event, in: window)) {
                    fold()
                }
            }
            return event
        }
        if let window {
            resign = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: window,
                                                            queue: .main) { _ in
                MainActor.assumeIsolated { fold() }
            }
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let resign { NotificationCenter.default.removeObserver(resign) }
        (monitor, resign) = (nil, nil)
    }

    /// A click's place, top-left first, as SwiftUI's global frames are.
    func point(of event: NSEvent, in window: NSWindow) -> CGPoint {
        guard let content = window.contentView else { return event.locationInWindow }
        let p = content.convert(event.locationInWindow, from: nil)
        return content.isFlipped ? p : CGPoint(x: p.x, y: content.bounds.height - p.y)
    }
}

/// The window a view is in.
private struct WindowReader: NSViewRepresentable {
    let found: @MainActor (NSWindow?) -> Void

    func makeNSView(context: Context) -> Probe { Probe(found: found) }
    func updateNSView(_ view: Probe, context: Context) {}

    final class Probe: NSView {
        let found: @MainActor (NSWindow?) -> Void
        init(found: @escaping @MainActor (NSWindow?) -> Void) {
            self.found = found
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            found(window)
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
