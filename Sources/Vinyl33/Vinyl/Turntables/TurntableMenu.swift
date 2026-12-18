import AppKit

/// View ▸ Turntable: every deck by name, to go straight to one, and the
/// next one, as the deck's turntable button does. The deck follows live
/// (it reads the choice via @AppStorage).
@MainActor
enum TurntableMenu {
    static func item() -> NSMenuItem {
        let menu = NSMenu(title: "Turntable")
        for table in Turntable.allCases {
            let item = NSMenuItem(title: table.name, action: #selector(Target.choose(_:)), keyEquivalent: "")
            item.representedObject = table.rawValue
            item.target = Target.shared
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let next = NSMenuItem(title: "Next Turntable", action: #selector(Target.next(_:)), keyEquivalent: "")
        next.target = Target.shared
        menu.addItem(next)
        let item = NSMenuItem(title: "Turntable", action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    @MainActor
    final class Target: NSObject, NSMenuItemValidation {
        static let shared = Target()
        var settings = Settings.shared

        @objc func choose(_ sender: NSMenuItem) {
            guard let raw = sender.representedObject as? String, let table = Turntable(rawValue: raw) else { return }
            settings.turntable = table
        }

        @objc func next(_ sender: Any?) {
            settings.turntable = settings.turntable.next
        }

        func validateMenuItem(_ item: NSMenuItem) -> Bool {
            if item.action == #selector(choose(_:)) {
                let raw = item.representedObject as? String
                item.state = raw == settings.turntable.rawValue ? .on : .off
            }
            return true
        }
    }
}
