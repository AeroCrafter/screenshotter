import AppKit
import ExportKit

/// Actions a pinned image can trigger in the app.
public struct PinActions {
    public var save: (CGImage, CGFloat) -> Void
    public var edit: (CGImage, CGFloat) -> Void

    public init(save: @escaping (CGImage, CGFloat) -> Void, edit: @escaping (CGImage, CGFloat) -> Void) {
        self.save = save
        self.edit = edit
    }
}

/// Keeps screenshots pinned on screen as floating, always-on-top windows.
@MainActor
public final class PinManager {
    public static let shared = PinManager()

    private var windows: [PinWindow] = []
    public var actions: PinActions?
    /// Called whenever pins are added or removed (to refresh menus).
    public var onChange: (() -> Void)?

    public var count: Int { windows.count }
    public var hasLockedPins: Bool { windows.contains(where: \.isLocked) }
    /// Window numbers of pins, which stay visible in later captures.
    public var windowNumbers: [Int] { windows.map(\.windowNumber) }

    /// Pins `image`. When `frame` (AppKit global) is given the pin appears exactly where the content was.
    public func pin(image: CGImage, pointScale: CGFloat, at frame: CGRect? = nil) {
        let size = CGSize(width: CGFloat(image.width) / pointScale, height: CGFloat(image.height) / pointScale)
        var target = frame ?? CGRect(origin: .zero, size: size)
        if frame == nil, let screen = NSScreen.underMouse ?? NSScreen.main {
            let visible = screen.visibleFrame
            let factor = min(1, visible.width * 0.6 / size.width, visible.height * 0.6 / size.height)
            target.size = CGSize(width: size.width * factor, height: size.height * factor)
            target.origin = CGPoint(x: visible.midX - target.width / 2, y: visible.midY - target.height / 2)
        }
        let window = PinWindow(image: image, pointScale: pointScale, frame: target, manager: self)
        windows.append(window)
        window.makeKeyAndOrderFront(nil)
        onChange?()
    }

    public func unlockAll() {
        for window in windows { window.setLocked(false) }
        onChange?()
    }

    public func closeAll() {
        for window in windows { window.orderOut(nil) }
        windows.removeAll()
        onChange?()
    }

    fileprivate func close(_ window: PinWindow) {
        window.orderOut(nil)
        windows.removeAll { $0 === window }
        onChange?()
    }

    fileprivate func save(_ window: PinWindow) { actions?.save(window.image, window.pointScale) }
    fileprivate func edit(_ window: PinWindow) { actions?.edit(window.image, window.pointScale) }
    fileprivate func lockChanged() { onChange?() }
}

@MainActor
final class PinWindow: NSPanel {
    let image: CGImage
    let pointScale: CGFloat
    private weak var manager: PinManager?
    private let imageView: PinImageView
    private(set) var isLocked = false
    private var zoom: CGFloat = 1
    private let naturalSize: CGSize

    init(image: CGImage, pointScale: CGFloat, frame: CGRect, manager: PinManager) {
        self.image = image
        self.pointScale = pointScale
        self.manager = manager
        naturalSize = CGSize(width: CGFloat(image.width) / pointScale, height: CGFloat(image.height) / pointScale)
        imageView = PinImageView(image: image)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
        zoom = frame.width / naturalSize.width
        level = .floating
        isFloatingPanel = true
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        contentAspectRatio = naturalSize
        minSize = CGSize(width: 40, height: 40 * naturalSize.height / max(naturalSize.width, 1))
        contentView = imageView
        imageView.menuProvider = { [weak self] in self?.makeMenu() }
        imageView.onDoubleClick = { [weak self] in
            guard let self else { return }
            self.manager?.edit(self)
        }
        imageView.onScroll = { [weak self] delta in self?.applyZoom(by: delta) }
        imageView.onClose = { [weak self] in
            guard let self else { return }
            self.manager?.close(self)
        }
        setAccessibilityLabel(L("Pinned screenshot"))
    }

    override var canBecomeKey: Bool { true }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let characters = event.charactersIgnoringModifiers?.lowercased()
        if event.keyCode == 53 || (flags.contains(.command) && characters == "w") {
            manager?.close(self)
        } else if flags.contains(.command), characters == "c" {
            copyImage()
        } else if flags.contains(.command), characters == "s" {
            manager?.save(self)
        } else if characters == "0" || (flags.contains(.command) && characters == "0") {
            setZoom(1)
        } else if characters == "+" || characters == "=" {
            applyZoom(by: 0.1)
        } else if characters == "-" {
            applyZoom(by: -0.1)
        } else {
            super.keyDown(with: event)
        }
    }

    override func magnify(with event: NSEvent) {
        applyZoom(by: event.magnification)
    }

    func setLocked(_ locked: Bool) {
        isLocked = locked
        ignoresMouseEvents = locked
        imageView.isLocked = locked
        manager?.lockChanged()
    }

    private func applyZoom(by delta: CGFloat) {
        setZoom(zoom * (1 + delta))
    }

    private func setZoom(_ value: CGFloat) {
        zoom = min(4, max(0.1, value))
        let size = CGSize(width: naturalSize.width * zoom, height: naturalSize.height * zoom)
        let center = CGPoint(x: frame.midX, y: frame.midY)
        setFrame(CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height), display: true)
    }

    private func copyImage() {
        PasteboardWriter.write(image: image, pointScale: pointScale)
        ToastPresenter.shared.show(L("Copied to clipboard"))
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(item(L("Copy"), action: #selector(menuCopy)))
        menu.addItem(item(L("Save…"), action: #selector(menuSave)))
        menu.addItem(item(L("Open in Editor"), action: #selector(menuEdit)))
        menu.addItem(.separator())
        let opacity = NSMenuItem(title: L("Opacity"), action: nil, keyEquivalent: "")
        let opacityMenu = NSMenu()
        for value in [100, 75, 50, 25] {
            let entry = item("\(value)%", action: #selector(menuOpacity(_:)))
            entry.tag = value
            entry.state = Int((alphaValue * 100).rounded()) == value ? .on : .off
            opacityMenu.addItem(entry)
        }
        opacity.submenu = opacityMenu
        menu.addItem(opacity)
        let zoomItem = NSMenuItem(title: L("Zoom"), action: nil, keyEquivalent: "")
        let zoomMenu = NSMenu()
        for value in [50, 100, 200] {
            let entry = item("\(value)%", action: #selector(menuZoom(_:)))
            entry.tag = value
            zoomMenu.addItem(entry)
        }
        zoomItem.submenu = zoomMenu
        menu.addItem(zoomItem)
        let lock = item(L("Lock and Click Through"), action: #selector(menuLock))
        lock.toolTip = L("Clicks pass through the pin. Unlock it from the menu bar icon.")
        menu.addItem(lock)
        menu.addItem(.separator())
        menu.addItem(item(L("Close"), action: #selector(menuClose)))
        return menu
    }

    private func item(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func menuCopy() { copyImage() }
    @objc private func menuSave() { manager?.save(self) }
    @objc private func menuEdit() { manager?.edit(self) }
    @objc private func menuOpacity(_ sender: NSMenuItem) { alphaValue = CGFloat(sender.tag) / 100 }
    @objc private func menuZoom(_ sender: NSMenuItem) { setZoom(CGFloat(sender.tag) / 100) }
    @objc private func menuLock() { setLocked(true) }
    @objc private func menuClose() { manager?.close(self) }
}

@MainActor
private final class PinImageView: NSView {
    private let image: CGImage
    var menuProvider: (() -> NSMenu?)?
    var onDoubleClick: (() -> Void)?
    var onScroll: ((CGFloat) -> Void)?
    var onClose: (() -> Void)?
    var isLocked = false { didSet { needsDisplay = true } }
    private var trackingArea: NSTrackingArea?
    private var isHovering = false { didSet { closeButton.isHidden = !isHovering } }
    private let closeButton = NSButton()

    init(image: CGImage) {
        self.image = image
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.masksToBounds = true
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor.white.withAlphaComponent(0.25).cgColor
        layer?.contents = image
        layer?.contentsGravity = .resize
        layer?.minificationFilter = .trilinear

        closeButton.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: L("Close"))
        closeButton.isBordered = false
        closeButton.contentTintColor = .white
        closeButton.target = self
        closeButton.action = #selector(closePin)
        closeButton.isHidden = true
        closeButton.setAccessibilityLabel(L("Close"))
        addSubview(closeButton)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layout() {
        super.layout()
        closeButton.frame = CGRect(x: 6, y: bounds.height - 24, width: 18, height: 18)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { isHovering = true }
    override func mouseExited(with event: NSEvent) { isHovering = false }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onDoubleClick?()
            return
        }
        window?.makeKey()
        window?.performDrag(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / 200 : event.scrollingDeltaY / 20
        onScroll?(delta)
    }

    override func menu(for event: NSEvent) -> NSMenu? { menuProvider?() }

    @objc private func closePin() { onClose?() }
}
