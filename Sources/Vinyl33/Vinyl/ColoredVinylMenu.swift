import AppKit

/// View ▸ Colored Vinyl (coloured pressings on, or every record classic
/// black) and View ▸ Vinyl Style (each look from its cover, or one look for
/// all). Records follow both live (they read them via @AppStorage).
@MainActor
enum ColoredVinylMenu {
    static func item() -> NSMenuItem {
        let item = NSMenuItem(title: "Colored Vinyl",
                              action: #selector(Target.toggle(_:)), keyEquivalent: "")
        item.target = Target.shared
        return item
    }

    static func styleItem() -> NSMenuItem {
        let menu = NSMenu(title: "Vinyl Style")
        menu.addItem(choice("Auto (from the cover)", Settings.vinylStyleAuto))
        menu.addItem(.separator())
        for look in VinylLook.allCases {
            menu.addItem(choice(look.title, look.rawValue))
        }
        let item = NSMenuItem(title: "Vinyl Style", action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    private static func choice(_ title: String, _ value: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(Target.choose(_:)), keyEquivalent: "")
        item.target = Target.shared
        item.representedObject = value
        return item
    }

    @MainActor
    final class Target: NSObject, NSMenuItemValidation {
        static let shared = Target()

        @objc func toggle(_ sender: Any?) {
            Settings.shared.coloredVinyl.toggle()
        }

        @objc func choose(_ sender: NSMenuItem) {
            if let value = sender.representedObject as? String { Settings.shared.vinylStyle = value }
        }

        func validateMenuItem(_ item: NSMenuItem) -> Bool {
            if item.action == #selector(choose(_:)) {
                item.state = item.representedObject as? String == Settings.shared.vinylStyle ? .on : .off
                // A look only shows on coloured vinyl.
                return Settings.shared.coloredVinyl
            }
            item.state = Settings.shared.coloredVinyl ? .on : .off
            return true
        }
    }
}
