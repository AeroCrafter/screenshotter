import AppKit
import KeyboardShortcuts
import SettingsKit
import SharedUI

/// The menu bar icon and its menu.
@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    private unowned let coordinator: AppCoordinator
    private var statusItem: NSStatusItem?
    private let menu = NSMenu()

    init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        super.init()
    }

    func install() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.behavior = .terminationOnRemoval
        item.autosaveName = "ScreenshotterStatusItem"
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        statusItem = item
        refresh()
    }

    func refresh() {
        guard let button = statusItem?.button else { return }
        let image = NSImage(systemSymbolName: coordinator.settings.menuBarIcon.symbolName, accessibilityDescription: "Screenshotter")
        image?.isTemplate = true
        button.image = image
        button.toolTip = "Screenshotter"
        button.setAccessibilityLabel("Screenshotter")
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        add(String(localized: "Capture Area"), symbol: "rectangle.dashed", shortcut: .captureArea) { $0.startCapture(.area) }
        add(String(localized: "Capture Window"), symbol: "macwindow", shortcut: .captureWindow) { $0.startCapture(.window) }
        add(String(localized: "Capture Fullscreen"), symbol: "display", shortcut: .captureFullscreen) { $0.startCapture(.fullscreen) }
        add(String(localized: "Scrolling Capture"), symbol: "arrow.up.and.down.text.horizontal", shortcut: .captureScrolling) { $0.startCapture(.scrolling) }
        add(String(localized: "Capture Text"), symbol: "text.viewfinder", shortcut: .captureText) { $0.startCapture(.text) }

        let timer = NSMenuItem(title: String(localized: "Capture with Timer"), action: nil, keyEquivalent: "")
        timer.image = NSImage(systemSymbolName: "timer", accessibilityDescription: nil)
        let timerMenu = NSMenu()
        for seconds in [3, 5, 10] {
            let entry = ClosureMenuItem(title: String(format: String(localized: "%lld Seconds"), seconds)) { [weak self] in
                self?.coordinator.startCapture(.area, delay: seconds)
            }
            timerMenu.addItem(entry)
        }
        timer.submenu = timerMenu
        menu.addItem(timer)

        let repeatItem = add(String(localized: "Repeat Last Capture"), symbol: "arrow.clockwise", shortcut: .repeatLastCapture) { $0.repeatLastCapture() }
        repeatItem.isEnabled = coordinator.settings.lastRegion != nil
        add(String(localized: "All-in-One…"), symbol: "square.grid.2x2", shortcut: .allInOne) { $0.showAllInOne() }

        menu.addItem(.separator())
        add(String(localized: "Open Image…"), symbol: "photo") { $0.presentOpenPanel() }
        add(String(localized: "Capture History…"), symbol: "clock.arrow.circlepath", shortcut: .openHistory) { $0.openHistory() }

        let pins = PinManager.shared
        if pins.count > 0 {
            let pinned = NSMenuItem(title: String(format: String(localized: "Pinned Screenshots (%lld)"), pins.count), action: nil, keyEquivalent: "")
            pinned.image = NSImage(systemSymbolName: "pin", accessibilityDescription: nil)
            let pinMenu = NSMenu()
            let unlock = ClosureMenuItem(title: String(localized: "Unlock All")) { pins.unlockAll() }
            unlock.isEnabled = pins.hasLockedPins
            pinMenu.addItem(unlock)
            pinMenu.addItem(ClosureMenuItem(title: String(localized: "Close All")) { pins.closeAll() })
            pinMenu.autoenablesItems = false
            pinned.submenu = pinMenu
            menu.addItem(pinned)
        }

        menu.addItem(.separator())
        add(String(localized: "Settings…"), symbol: "gearshape", key: ",") { $0.openSettings() }
        if coordinator.updater.isAvailable {
            add(String(localized: "Check for Updates…"), symbol: "arrow.triangle.2.circlepath") { $0.updater.checkForUpdates() }
        }
        add(String(localized: "About Screenshotter"), symbol: "info.circle") { $0.showAbout() }
        menu.addItem(.separator())
        let quit = ClosureMenuItem(title: String(localized: "Quit Screenshotter")) { NSApp.terminate(nil) }
        quit.keyEquivalent = "q"
        menu.addItem(quit)
    }

    @discardableResult
    private func add(
        _ title: String, symbol: String, shortcut: KeyboardShortcuts.Name? = nil, key: String = "", action: @escaping (AppCoordinator) -> Void
    ) -> NSMenuItem {
        let item = ClosureMenuItem(title: title) { [weak self] in
            guard let self else { return }
            action(self.coordinator)
        }
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        if let shortcut {
            item.setShortcut(for: shortcut)
        } else if !key.isEmpty {
            item.keyEquivalent = key
        }
        menu.addItem(item)
        return item
    }
}

/// Menu item that runs a closure.
@MainActor
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func run() {
        // Let the menu close before starting a capture so it is not part of the screenshot.
        DispatchQueue.main.async { [handler] in
            MainActor.assumeIsolated { handler() }
        }
    }
}
