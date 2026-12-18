import AppKit

/// Storyboard-less apps get no menu bar by default — build the standard one
/// so ⌘Q quits, ⌘C/⌘V work in the web view's text fields, ⌘W closes, and
/// fullscreen has its shortcut.
@MainActor
enum MainMenu {
    static func install() {
        let (main, window) = build()
        NSApp.windowsMenu = window
        NSApp.mainMenu = main
    }

    /// The menu bar and its Window menu (no NSApp needed, so tests can read it).
    static func build() -> (main: NSMenu, window: NSMenu) {
        let main = NSMenu()

        // App menu
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Vinyl 33⅓",
                        action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                        keyEquivalent: "")
        for item in UpdateMenu.items() { appMenu.addItem(item) }
        appMenu.addItem(withTitle: "What's New",
                        action: #selector(AppDelegate.showWhatsNew(_:)), keyEquivalent: "")
        appMenu.addItem(withTitle: "Welcome Tour",
                        action: #selector(AppDelegate.showWelcomeTour(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Vinyl 33⅓",
                        action: #selector(NSApplication.hide(_:)),
                        keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "Hide Others",
                                         action: #selector(NSApplication.hideOtherApplications(_:)),
                                         keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All",
                        action: #selector(NSApplication.unhideAllApplications(_:)),
                        keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Vinyl 33⅓",
                        action: #selector(NSApplication.terminate(_:)),
                        keyEquivalent: "q")
        addSubmenu(appMenu, titled: "Vinyl 33⅓", to: main)

        // File menu: a copy of the shelf, out and back in
        let file = NSMenu(title: "File")
        file.addItem(withTitle: "Export Shelf…",
                     action: #selector(AppDelegate.exportShelf(_:)), keyEquivalent: "")
        file.addItem(withTitle: "Import Shelf…",
                     action: #selector(AppDelegate.importShelf(_:)), keyEquivalent: "")
        addSubmenu(file, titled: "File", to: main)

        // Edit menu (copy/paste in login + search fields)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All",
                     action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        addSubmenu(edit, titled: "Edit", to: main)

        // View menu
        let view = NSMenu(title: "View")
        let fullscreen = view.addItem(withTitle: "Enter Full Screen",
                                      action: #selector(NSWindow.toggleFullScreen(_:)),
                                      keyEquivalent: "f")
        fullscreen.keyEquivalentModifierMask = [.command, .control]
        view.addItem(.separator())
        view.addItem(withTitle: "Full Player",
                     action: #selector(AppDelegate.showFullPlayer(_:)), keyEquivalent: "1")
        view.addItem(withTitle: "Mini Player",
                     action: #selector(AppDelegate.showMiniPlayer(_:)), keyEquivalent: "2")
        view.addItem(withTitle: "Dock Pill",
                     action: #selector(AppDelegate.showDockPill(_:)), keyEquivalent: "3")
        view.addItem(withTitle: "Notch Island",
                     action: #selector(AppDelegate.showNotchIsland(_:)), keyEquivalent: "4")
        view.addItem(.separator())
        // Brings up the wall that otherwise waits for a quiet minute (⇧⌘W).
        let wall = view.addItem(withTitle: "Show Album Wall",
                                action: #selector(AppDelegate.showAlbumWall(_:)), keyEquivalent: "w")
        wall.keyEquivalentModifierMask = [.command, .shift]
        view.addItem(.separator())
        let synced = view.addItem(withTitle: LyricsProvider.menuTitle,
                                  action: #selector(AppDelegate.toggleSyncedLyrics(_:)), keyEquivalent: "")
        synced.toolTip = LyricsProvider.menuHelp
        view.addItem(ColoredVinylMenu.item())
        view.addItem(ColoredVinylMenu.styleItem())
        view.addItem(withTitle: "Record Change Sounds",
                     action: #selector(AppDelegate.toggleRecordSounds(_:)), keyEquivalent: "")
        addSubmenu(view, titled: "View", to: main)

        // Song menu: like / not for me (also on the sleeve's and record's
        // right-click menu)
        let song = NSMenu(title: "Song")
        song.addItem(withTitle: "Like",
                     action: #selector(AppDelegate.likeSong(_:)), keyEquivalent: "l")
        song.addItem(withTitle: "Not for Me",
                     action: #selector(AppDelegate.dislikeSong(_:)), keyEquivalent: "")
        addSubmenu(song, titled: "Song", to: main)

        // Window menu
        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Minimize",
                       action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Zoom",
                       action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        window.addItem(withTitle: "Close",
                       action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        addSubmenu(window, titled: "Window", to: main)
        return (main, window)
    }

    private static func addSubmenu(_ menu: NSMenu, titled title: String, to main: NSMenu) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        main.addItem(item)
    }
}
