import AppKit

/// Builds the main menu shown while an app window (editor, history, settings) is active.
@MainActor
enum MainMenu {
    static func build() -> NSMenu {
        let main = NSMenu()
        let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Screenshotter"

        // App menu
        let appMenu = NSMenu(title: appName)
        appMenu.addItem(withTitle: String(format: String(localized: "About %@"), appName), action: #selector(AppDelegate.showAbout(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: String(localized: "Settings…"), action: #selector(AppDelegate.openSettings(_:)), keyEquivalent: ",")
        appMenu.addItem(.separator())
        let services = NSMenuItem(title: String(localized: "Services"), action: nil, keyEquivalent: "")
        let servicesMenu = NSMenu()
        services.submenu = servicesMenu
        NSApp.servicesMenu = servicesMenu
        appMenu.addItem(services)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: String(format: String(localized: "Hide %@"), appName), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(
            withTitle: String(localized: "Hide Others"), action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: String(localized: "Show All"), action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: String(format: String(localized: "Quit %@"), appName), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        addSubmenu(appMenu, to: main)

        // File
        let file = NSMenu(title: String(localized: "File"))
        file.addItem(withTitle: String(localized: "Capture Area"), action: #selector(AppDelegate.captureArea(_:)), keyEquivalent: "n")
        file.addItem(withTitle: String(localized: "Open…"), action: #selector(AppDelegate.openImage(_:)), keyEquivalent: "o")
        let recent = NSMenuItem(title: String(localized: "Open Recent"), action: nil, keyEquivalent: "")
        let recentMenu = NSMenu(title: String(localized: "Open Recent"))
        recentMenu.delegate = RecentDocumentsMenu.shared
        recent.submenu = recentMenu
        file.addItem(recent)
        file.addItem(withTitle: String(localized: "Capture History"), action: #selector(AppDelegate.openHistory(_:)), keyEquivalent: "y")
        file.addItem(.separator())
        file.addItem(withTitle: String(localized: "Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        file.addItem(withTitle: String(localized: "Save"), action: NSSelectorFromString("saveDocument:"), keyEquivalent: "s")
        let saveAs = file.addItem(withTitle: String(localized: "Save As…"), action: NSSelectorFromString("saveDocumentAs:"), keyEquivalent: "s")
        saveAs.keyEquivalentModifierMask = [.command, .shift]
        let saveProject = file.addItem(withTitle: String(localized: "Save Project…"), action: NSSelectorFromString("saveProjectDocument:"), keyEquivalent: "s")
        saveProject.keyEquivalentModifierMask = [.command, .option]
        file.addItem(.separator())
        let copyImage = file.addItem(withTitle: String(localized: "Copy Image"), action: NSSelectorFromString("copyImageAction:"), keyEquivalent: "c")
        copyImage.keyEquivalentModifierMask = [.command, .shift]
        let copyText = file.addItem(withTitle: String(localized: "Copy Text"), action: NSSelectorFromString("copyText:"), keyEquivalent: "t")
        copyText.keyEquivalentModifierMask = [.command, .shift]
        let pin = file.addItem(withTitle: String(localized: "Pin to Screen"), action: NSSelectorFromString("pinToScreen:"), keyEquivalent: "p")
        pin.keyEquivalentModifierMask = [.command, .shift]
        addSubmenu(file, to: main)

        // Edit
        let edit = NSMenu(title: String(localized: "Edit"))
        edit.addItem(withTitle: String(localized: "Undo"), action: NSSelectorFromString("undo:"), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: String(localized: "Redo"), action: NSSelectorFromString("redo:"), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: String(localized: "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: String(localized: "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: String(localized: "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: String(localized: "Duplicate"), action: NSSelectorFromString("duplicate:"), keyEquivalent: "d")
        edit.addItem(withTitle: String(localized: "Delete"), action: #selector(NSText.delete(_:)), keyEquivalent: "")
        edit.addItem(withTitle: String(localized: "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(.separator())
        let front = edit.addItem(withTitle: String(localized: "Bring to Front"), action: NSSelectorFromString("bringToFront:"), keyEquivalent: "]")
        front.keyEquivalentModifierMask = [.command, .shift]
        let back = edit.addItem(withTitle: String(localized: "Send to Back"), action: NSSelectorFromString("sendToBack:"), keyEquivalent: "[")
        back.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(withTitle: String(localized: "Crop"), action: NSSelectorFromString("cropImage:"), keyEquivalent: "k")
        addSubmenu(edit, to: main)

        // View
        let view = NSMenu(title: String(localized: "View"))
        view.addItem(withTitle: String(localized: "Zoom In"), action: NSSelectorFromString("zoomIn:"), keyEquivalent: "+")
        view.addItem(withTitle: String(localized: "Zoom Out"), action: NSSelectorFromString("zoomOut:"), keyEquivalent: "-")
        view.addItem(withTitle: String(localized: "Zoom to Fit"), action: NSSelectorFromString("zoomToFit:"), keyEquivalent: "0")
        view.addItem(withTitle: String(localized: "Actual Size"), action: NSSelectorFromString("zoomToActualSize:"), keyEquivalent: "1")
        view.addItem(.separator())
        let inspector = view.addItem(withTitle: String(localized: "Show Inspector"), action: NSSelectorFromString("toggleInspector:"), keyEquivalent: "i")
        inspector.keyEquivalentModifierMask = [.command, .option]
        let fullScreen = view.addItem(withTitle: String(localized: "Enter Full Screen"), action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fullScreen.keyEquivalentModifierMask = [.command, .control]
        addSubmenu(view, to: main)

        // Window
        let window = NSMenu(title: String(localized: "Window"))
        window.addItem(withTitle: String(localized: "Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: String(localized: "Zoom"), action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        window.addItem(.separator())
        window.addItem(withTitle: String(localized: "Bring All to Front"), action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        NSApp.windowsMenu = window
        addSubmenu(window, to: main)

        // Help
        let help = NSMenu(title: String(localized: "Help"))
        NSApp.helpMenu = help
        addSubmenu(help, to: main)
        return main
    }

    private static func addSubmenu(_ menu: NSMenu, to main: NSMenu) {
        let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        item.submenu = menu
        main.addItem(item)
    }
}

/// Populates "Open Recent" from the document controller's recent URLs.
@MainActor
final class RecentDocumentsMenu: NSObject, NSMenuDelegate {
    static let shared = RecentDocumentsMenu()
    var open: ((URL) -> Void)?

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let urls = NSDocumentController.shared.recentDocumentURLs.filter { FileManager.default.fileExists(atPath: $0.path) }
        for url in urls {
            let item = NSMenuItem(title: url.lastPathComponent, action: #selector(openRecent(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = url
            item.image = NSWorkspace.shared.icon(forFile: url.path)
            item.image?.size = NSSize(width: 16, height: 16)
            menu.addItem(item)
        }
        if !urls.isEmpty { menu.addItem(.separator()) }
        let clear = NSMenuItem(title: String(localized: "Clear Menu"), action: #selector(clearRecents), keyEquivalent: "")
        clear.target = self
        clear.isEnabled = !urls.isEmpty
        menu.addItem(clear)
    }

    @objc private func openRecent(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        open?(url)
    }

    @objc private func clearRecents() {
        NSDocumentController.shared.clearRecentDocuments(nil)
    }
}
