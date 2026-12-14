import AppKit
import SwiftUI

// Debug hook for the headless snapshot renderer (VINYL33_SNAPSHOT):
//   VINYL33_SNAPSHOT_VIEW = like-frames — VINYL33_SNAPSHOT is then a folder:
//   the sleeve's like marks animating (sticker on, peeled off, REJECT stamped,
//   ink faded), one PNG per frame at 30 fps, drawn by the same modifiers the
//   deck animates with.

@MainActor
enum LikeMarkDebug {
    private enum Step {
        case none
        case stick(Double), peel(Double), stamp(Double), fade(Double)
    }

    static func renderFramesIfAsked(to folder: String) -> Bool {
        guard ProcessInfo.processInfo.environment["VINYL33_SNAPSHOT_VIEW"] == "like-frames" else {
            return false
        }
        // Same durations as the deck's (linear 0.5 s like, 0.36 s dislike).
        func run(_ count: Int, _ make: (Double) -> Step) -> [Step] {
            (0..<count).map { make(Double($0) / Double(count - 1)) }
        }
        let steps: [Step] = Array(repeating: .none, count: 10)
            + run(15) { .stick($0) } + Array(repeating: .stick(1), count: 24)
            + run(15) { .peel($0) } + Array(repeating: .none, count: 14)
            + run(11) { .stamp($0) } + Array(repeating: .stamp(1), count: 24)
            + run(11) { .fade($0) } + Array(repeating: .none, count: 8)
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let cover = ColoredVinylDebug.cover(named: "teal")
        for (index, step) in steps.enumerated() {
            let renderer = ImageRenderer(content: Frame(cover: cover, step: step)
                .environment(\.colorScheme, .dark))
            renderer.scale = 2
            if let cg = renderer.cgImage {
                try? NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: folder)
                        .appendingPathComponent(String(format: "frame_%03d.png", index)))
            }
        }
        NSApp.terminate(nil)
        return true
    }

    /// The sleeve's top-right half, as on the deck (tilted, its light).
    private struct Frame: View {
        let cover: NSImage
        let step: Step
        private let sleeve: CGFloat = 340

        var body: some View {
            ZStack {
                BackgroundView(artwork: cover)
                Image(nsImage: cover)
                    .resizable()
                    .frame(width: sleeve, height: sleeve)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.white.opacity(0.10), lineWidth: 1))
                    .overlay { mark }
                    .rotationEffect(.degrees(-3.5))
                    .shadow(color: .black.opacity(0.55), radius: 26, x: -6, y: 14)
                    .offset(x: -sleeve * 0.22, y: sleeve * 0.30)
            }
            .frame(width: 340, height: 240)
            .clipped()
        }

        @ViewBuilder private var mark: some View {
            ZStack(alignment: .topTrailing) {
                switch step {
                case .none: EmptyView()
                case .stick(let t): SleeveLikeMark.sticker(sleeve).modifier(StickOn(t: t))
                case .peel(let t): SleeveLikeMark.sticker(sleeve).modifier(PeelOff(t: t, size: sleeve))
                case .stamp(let t): SleeveLikeMark.stamp(sleeve).modifier(StampDown(t: t))
                case .fade(let t): SleeveLikeMark.stamp(sleeve).modifier(InkFade(t: t))
                }
            }
            .frame(width: sleeve, height: sleeve, alignment: .topTrailing)
        }
    }
}
