import AppKit
import ExportKit
import SettingsKit
import SwiftUI

/// Actions offered by a quick-access thumbnail.
public struct QuickAccessActions {
    public var copy: () -> Void
    public var save: () -> Void
    public var edit: () -> Void
    public var pin: () -> Void
    /// Returns a file URL for dragging (writing a temporary file if the capture was not saved).
    public var fileURL: () -> URL?

    public init(copy: @escaping () -> Void, save: @escaping () -> Void, edit: @escaping () -> Void, pin: @escaping () -> Void, fileURL: @escaping () -> URL?) {
        self.copy = copy
        self.save = save
        self.edit = edit
        self.pin = pin
        self.fileURL = fileURL
    }
}

/// Stack of floating thumbnails shown after captures (bottom corner of the screen).
@MainActor
public final class QuickAccessManager {
    public static let shared = QuickAccessManager()

    private var panels: [QuickAccessPanel] = []
    private let maximumVisible = 4
    private let settings: AppSettings

    public init(settings: AppSettings = .shared) {
        self.settings = settings
    }

    public func show(image: CGImage, pointScale: CGFloat, actions: QuickAccessActions) {
        let panel = QuickAccessPanel(image: image, pointScale: pointScale, actions: actions, manager: self)
        panels.insert(panel, at: 0)
        while panels.count > maximumVisible {
            panels.removeLast().dismiss(animated: false)
        }
        layout(animated: true, appearing: panel)
        let delay = settings.quickAccessAutoDismiss
        if delay > 0 { panel.scheduleAutoDismiss(after: delay) }
    }

    public func dismissAll() {
        for panel in panels { panel.dismiss(animated: false) }
        panels.removeAll()
    }

    /// Window numbers of visible thumbnails (excluded from captures).
    public var windowNumbers: [Int] { panels.map(\.windowNumber) }

    fileprivate func remove(_ panel: QuickAccessPanel) {
        panels.removeAll { $0 === panel }
        layout(animated: true, appearing: nil)
    }

    private func layout(animated: Bool, appearing: QuickAccessPanel?) {
        guard let screen = NSScreen.underMouse ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let margin: CGFloat = 16
        var y = visible.minY + margin
        let rightSide = settings.quickAccessPosition == .bottomRight
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        for panel in panels {
            let size = panel.frame.size
            let x = rightSide ? visible.maxX - size.width - margin : visible.minX + margin
            let target = CGRect(x: x, y: y, width: size.width, height: size.height)
            if panel === appearing {
                let start = target.offsetBy(dx: rightSide ? size.width + margin : -(size.width + margin), dy: 0)
                panel.setFrame(reduceMotion ? target : start, display: false)
                panel.alphaValue = reduceMotion ? 1 : 0
                panel.orderFrontRegardless()
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = reduceMotion ? 0 : 0.28
                    context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    panel.animator().setFrame(target, display: true)
                    panel.animator().alphaValue = 1
                }
            } else if animated && !reduceMotion {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.2
                    panel.animator().setFrame(target, display: true)
                }
            } else {
                panel.setFrame(target, display: true)
            }
            y += size.height + 10
        }
    }
}

@MainActor
final class QuickAccessPanel: FloatingPanel {
    private let actions: QuickAccessActions
    private weak var manager: QuickAccessManager?
    private var dismissWorkItem: DispatchWorkItem?
    private var isHovering = false
    private var isDismissed = false

    init(image: CGImage, pointScale: CGFloat, actions: QuickAccessActions, manager: QuickAccessManager) {
        self.actions = actions
        self.manager = manager
        let maxSize = CGSize(width: 240, height: 170)
        let imageSize = CGSize(width: CGFloat(image.width), height: CGFloat(image.height))
        let factor = min(maxSize.width / imageSize.width, maxSize.height / imageSize.height, 1)
        let thumbSize = CGSize(width: max(120, (imageSize.width * factor).rounded()), height: max(80, (imageSize.height * factor).rounded()))
        super.init(contentRect: CGRect(origin: .zero, size: thumbSize), level: WindowLevels.hud)
        hasShadow = true
        let model = QuickAccessViewModel()
        let thumbnail = ImageEncoder.thumbnail(of: image, maxPixelSize: 600) ?? image
        let view = QuickAccessView(
            image: NSImage(cgImage: thumbnail, size: thumbSize),
            model: model,
            onCopy: { [weak self] in self?.perform(actions.copy) },
            onSave: { [weak self] in self?.perform(actions.save) },
            onEdit: { [weak self] in self?.perform(actions.edit) },
            onPin: { [weak self] in self?.perform(actions.pin) },
            onClose: { [weak self] in self?.dismiss(animated: true) },
            onHover: { [weak self] hovering in self?.setHovering(hovering) }
        )
        let host = DraggableHostingView(rootView: view)
        host.fileURLProvider = actions.fileURL
        host.dragImage = NSImage(cgImage: thumbnail, size: thumbSize)
        host.onDragEnded = { [weak self] in self?.dismiss(animated: true) }
        contentView = host
        setAccessibilityLabel(L("Capture preview"))
    }

    private func perform(_ action: () -> Void) {
        action()
        dismiss(animated: true)
    }

    private func setHovering(_ hovering: Bool) {
        isHovering = hovering
        if hovering {
            dismissWorkItem?.cancel()
        } else {
            let delay = AppSettings.shared.quickAccessAutoDismiss
            if delay > 0 { scheduleAutoDismiss(after: max(2, delay / 2)) }
        }
    }

    func scheduleAutoDismiss(after seconds: TimeInterval) {
        dismissWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isHovering else { return }
            self.dismiss(animated: true)
        }
        dismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    func dismiss(animated: Bool) {
        guard !isDismissed else { return }
        isDismissed = true
        dismissWorkItem?.cancel()
        manager?.remove(self)
        guard animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            orderOut(nil)
            return
        }
        NSAnimationContext.runAnimationGroup(
            { context in
                context.duration = 0.2
                self.animator().alphaValue = 0
            },
            completionHandler: {
                Task { @MainActor in self.orderOut(nil) }
            })
    }
}

@MainActor
@Observable
final class QuickAccessViewModel {
    var isHovering = false
}

private struct QuickAccessView: View {
    var image: NSImage
    var model: QuickAccessViewModel
    var onCopy: () -> Void
    var onSave: () -> Void
    var onEdit: () -> Void
    var onPin: () -> Void
    var onClose: () -> Void
    var onHover: (Bool) -> Void

    var body: some View {
        ZStack {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
            if model.isHovering {
                Color.black.opacity(0.45)
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        pill(L("Copy"), symbol: "doc.on.doc", action: onCopy)
                        pill(L("Save"), symbol: "square.and.arrow.down", action: onSave)
                    }
                    HStack(spacing: 6) {
                        pill(L("Edit"), symbol: "pencil.tip.crop.circle", action: onEdit)
                        pill(L("Pin"), symbol: "pin", action: onPin)
                    }
                }
                VStack {
                    HStack {
                        Button(action: onClose) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 16))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, .black.opacity(0.6))
                        }
                        .buttonStyle(.plain)
                        .help(L("Close"))
                        .accessibilityLabel(L("Close"))
                        Spacer()
                    }
                    Spacer()
                }
                .padding(6)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.25), lineWidth: 0.5))
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) { model.isHovering = hovering }
            onHover(hovering)
        }
        .onTapGesture(perform: onEdit)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Capture preview"))
    }

    private func pill(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 11, weight: .semibold))
                .labelStyle(.titleAndIcon)
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(.white.opacity(0.22)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Hosting view that starts a file drag when the user drags the thumbnail.
final class DraggableHostingView<Content: View>: NSHostingView<Content> {
    var fileURLProvider: (() -> URL?)?
    var dragImage: NSImage?
    var onDragEnded: (() -> Void)? {
        didSet { dragSource.onEnded = onDragEnded }
    }
    private let dragSource = FileDragSource()
    private var mouseDownPoint: CGPoint?

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = event.locationInWindow
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownPoint, hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) > 4,
            let url = fileURLProvider?()
        else {
            super.mouseDragged(with: event)
            return
        }
        mouseDownPoint = nil
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        item.setDraggingFrame(bounds, contents: dragImage)
        beginDraggingSession(with: [item], event: event, source: dragSource)
    }
}

/// Dragging source for capture files.
final class FileDragSource: NSObject, NSDraggingSource {
    var onEnded: (() -> Void)?

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy] : [.copy, .generic]
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        if operation != [] { onEnded?() }
    }
}
