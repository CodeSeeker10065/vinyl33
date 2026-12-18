import AppKit

/// View ▸ Colored Vinyl (coloured pressings on, or every record classic
/// black) and View ▸ Vinyl Looks (Mix of the ticked looks, or One Look),
/// the menu twins of the deck's vinyl looks button. Records follow both
/// live (they read them via @AppStorage).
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
        menu.delegate = Target.shared
        menu.addItem(entry("Mix of Ticked Looks", #selector(Target.selectMix(_:))))
        let one = NSMenu(title: "One Look")
        for look in VinylLook.allCases {
            let item = entry(look.title, #selector(Target.pickOne(_:)))
            item.representedObject = look.rawValue
            one.addItem(item)
        }
        let oneItem = NSMenuItem(title: "One Look", action: nil, keyEquivalent: "")
        oneItem.submenu = one
        oneItem.tag = Target.oneLookTag
        menu.addItem(oneItem)
        menu.addItem(.separator())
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
    final class Target: NSObject, NSMenuItemValidation, NSMenuDelegate {
        static let shared = Target()
        static let oneLookTag = 3301

        @objc func toggle(_ sender: Any?) {
            Settings.shared.coloredVinyl.toggle()
        }

        /// Back to the ticked mix, every record its old look.
        @objc func selectMix(_ sender: Any?) {
            Settings.shared.vinylLookChoice.mode = .mix
        }

        /// One look for every record (colour back on).
        @objc func pickOne(_ sender: NSMenuItem) {
            guard let look = (sender.representedObject as? String).flatMap(VinylLook.init(rawValue:))
            else { return }
            Settings.shared.vinylLookChoice.pick(look)
        }

        @objc func selectAll(_ sender: Any?) {
            Settings.shared.vinylLookChoice.setMix(Set(VinylLook.allCases))
        }

        /// In or out of the mix, and the mix in use again if One look was
        /// (the last look stays: the mix is never empty).
        @objc func toggleLook(_ sender: NSMenuItem) {
            guard let look = (sender.representedObject as? String).flatMap(VinylLook.init(rawValue:))
            else { return }
            var choice = Settings.shared.vinylLookChoice
            guard choice.toggle(look) else { NSSound.beep(); return }
            Settings.shared.vinylLookChoice = choice
        }

        @objc func toggleRare(_ sender: Any?) {
            Settings.shared.vinylRareStayRare.toggle()
        }

        func menuNeedsUpdate(_ menu: NSMenu) {
            let choice = Settings.shared.vinylLookChoice
            menu.item(withTag: Self.oneLookTag)?.state = choice.mode == .one ? .on : .off
        }

        func validateMenuItem(_ item: NSMenuItem) -> Bool {
            let settings = Settings.shared
            let choice = settings.vinylLookChoice
            let mixInUse = choice.mode == .mix
            switch item.action {
            case #selector(toggle(_:)):
                item.state = settings.coloredVinyl ? .on : .off
                return true
            case #selector(selectMix(_:)):
                item.state = mixInUse ? .on : .off
                return true
            case #selector(pickOne(_:)):
                let look = (item.representedObject as? String).flatMap(VinylLook.init(rawValue:))
                item.state = !mixInUse && look == choice.shownOne ? .on : .off
                return true
            case #selector(selectAll(_:)):
                item.state = mixInUse && choice.ticked.count == VinylLook.allCases.count ? .on : .off
            case #selector(toggleLook(_:)):
                let look = (item.representedObject as? String).flatMap(VinylLook.init(rawValue:))
                item.state = look.map(choice.ticked.contains) == true ? .on : .off
            case #selector(toggleRare(_:)):
                item.state = settings.vinylRareStayRare ? .on : .off
                return settings.coloredVinyl && mixInUse && choice.ticked.count > 1
            default:
                break
            }
            // A look only shows on coloured vinyl.
            return settings.coloredVinyl
        }
    }
}
