import AppKit

/// View ▸ Colored Vinyl (coloured pressings on, or every record classic
/// black) and View ▸ Vinyl Looks (which looks are in the mix), the menu
/// twins of the deck's vinyl looks button. Records follow both live (they
/// read them via @AppStorage).
@MainActor
enum ColoredVinylMenu {
    static func item() -> NSMenuItem {
        let item = NSMenuItem(title: "Colored Vinyl",
                              action: #selector(Target.toggle(_:)), keyEquivalent: "")
        item.target = Target.shared
        return item
    }

    static func styleItem() -> NSMenuItem {
        let menu = NSMenu(title: "Vinyl Looks")
        menu.addItem(entry("All Looks (Random)", #selector(Target.selectAll(_:))))
        for look in VinylLook.allCases {
            let item = entry(look.title, #selector(Target.toggleLook(_:)))
            item.representedObject = look.rawValue
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(entry("Rare Pressings Stay Rare", #selector(Target.toggleRare(_:))))
        let item = NSMenuItem(title: "Vinyl Looks", action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    private static func entry(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = Target.shared
        return item
    }

    @MainActor
    final class Target: NSObject, NSMenuItemValidation {
        static let shared = Target()

        @objc func toggle(_ sender: Any?) {
            Settings.shared.coloredVinyl.toggle()
        }

        @objc func selectAll(_ sender: Any?) {
            Settings.shared.vinylLooks = Set(VinylLook.allCases)
        }

        /// In or out of the mix (the last look stays: the mix is never empty).
        @objc func toggleLook(_ sender: NSMenuItem) {
            guard let raw = sender.representedObject as? String, let look = VinylLook(rawValue: raw)
            else { return }
            var mix = Settings.shared.vinylLooks
            if mix.contains(look) {
                guard mix.count > 1 else { NSSound.beep(); return }
                mix.remove(look)
            } else {
                mix.insert(look)
            }
            Settings.shared.vinylLooks = mix
        }

        @objc func toggleRare(_ sender: Any?) {
            Settings.shared.vinylRareStayRare.toggle()
        }

        func validateMenuItem(_ item: NSMenuItem) -> Bool {
            let settings = Settings.shared
            switch item.action {
            case #selector(toggle(_:)):
                item.state = settings.coloredVinyl ? .on : .off
                return true
            case #selector(selectAll(_:)):
                item.state = settings.vinylLooks.count == VinylLook.allCases.count ? .on : .off
            case #selector(toggleLook(_:)):
                let look = (item.representedObject as? String).flatMap(VinylLook.init(rawValue:))
                item.state = look.map(settings.vinylLooks.contains) == true ? .on : .off
            case #selector(toggleRare(_:)):
                item.state = settings.vinylRareStayRare ? .on : .off
                return settings.coloredVinyl && settings.vinylLooks.count > 1
            default:
                break
            }
            // A look only shows on coloured vinyl.
            return settings.coloredVinyl
        }
    }
}
