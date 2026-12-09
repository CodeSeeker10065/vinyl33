import AppKit

/// View ▸ Colored Vinyl: coloured pressings on, or every record classic
/// black. Records follow it live (they read the setting via @AppStorage).
@MainActor
enum ColoredVinylMenu {
    static func item() -> NSMenuItem {
        let item = NSMenuItem(title: "Colored Vinyl",
                              action: #selector(Target.toggle(_:)), keyEquivalent: "")
        item.target = Target.shared
        return item
    }

    @MainActor
    final class Target: NSObject, NSMenuItemValidation {
        static let shared = Target()

        @objc func toggle(_ sender: Any?) {
            Settings.shared.coloredVinyl.toggle()
        }

        func validateMenuItem(_ item: NSMenuItem) -> Bool {
            item.state = Settings.shared.coloredVinyl ? .on : .off
            return true
        }
    }
}
