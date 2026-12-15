import SwiftUI
import WebKit

/// Two faces, one window: the real music.youtube.com UI for browsing and
/// sign-in, and the vinyl deck for listening. The web view is ALWAYS in the
/// hierarchy (the deck draws over it) so audio never stops or throttles.
struct RootView: View {
    let state: PlayerState
    let history: HistoryStore
    let commands: PlayerController
    let webView: WKWebView
    /// The album wall that comes up when nothing has played for a while.
    let wall: AlbumWallModel
    let onChangeMode: (DisplayMode) -> Void

    enum Mode {
        case browse, deck
    }

    @State private var mode: Mode = .browse

    var body: some View {
        ZStack {
            WebViewContainer(webView: webView)
                .allowsHitTesting(mode == .browse)

            if mode == .deck {
                VinylView(state: state, history: history, commands: commands,
                          onBrowse: {
                              withAnimation(.easeInOut(duration: 0.3)) { mode = .browse }
                          },
                          onChangeMode: onChangeMode)
                    .transition(.opacity)
            }

            // Always offered, even with nothing playing (YTM hides its own
            // player bar then) — the deck must never be out of reach.
            if mode == .browse {
                deckChip
            }

            if wall.isShown {
                AlbumWallView(model: wall)
                    .transition(.opacity)
                    .zIndex(10)
            }
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .onChange(of: state.isPlaying) { wasPlaying, isPlaying in
            // Song starts while browsing → flip to the turntable.
            if !wasPlaying, isPlaying, mode == .browse, Settings.shared.autoFlipToDeck {
                withAnimation(.easeInOut(duration: 0.35)) { mode = .deck }
            }
            wall.evaluate()
        }
        // A record picked on the wall: the deck comes back behind it.
        .onChange(of: wall.deckRequests) { mode = .deck }
    }

    private var deckChip: some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.3)) { mode = .deck }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "opticaldisc.fill")
                            .font(.system(size: 12, weight: .bold))
                        Text("DECK")
                            .font(.system(size: 11, weight: .heavy, design: .monospaced))
                            .kerning(1.5)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(.black.opacity(0.78)))
                    .overlay(Capsule().stroke(.white.opacity(0.25), lineWidth: 1))
                    .shadow(color: .black.opacity(0.5), radius: 10, y: 4)
                }
                .buttonStyle(.plain)
                .padding(22)
            }
        }
    }
}

struct WebViewContainer: NSViewRepresentable {
    let webView: WKWebView

    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
