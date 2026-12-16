import AnnotationKit
import AppKit
import SettingsKit

/// Displays and edits an `AnnotationEditorModel`.
///
/// In `.overlay` mode only annotations are drawn (the frozen screen image is drawn underneath by the overlay) and the
/// view's coordinate space equals document space. In `.editor` mode the full composited output (background, image,
/// annotations) is drawn and the view's bounds equal the output canvas.
@MainActor
public final class AnnotationCanvasView: NSView, AnnotationCanvasHost, NSTextViewDelegate {
    public enum Mode { case overlay, editor }

    public let model: AnnotationEditorModel
    public let renderer: AnnotationRenderer
    public let mode: Mode

    /// Magnification of the view relative to document points (editor zoom); 1 in the overlay.
    public var zoomProvider: () -> CGFloat = { 1 }
    /// Whether ⌘-shortcuts (undo, copy, …) are handled here instead of by the menu bar.
    public var handlesCommandKeys = false
    /// Called for keys the canvas does not handle (the overlay uses this for its own shortcuts).
    public var unhandledKeyDown: ((NSEvent) -> Bool)?
    /// Editor crop mode: the draft crop rect in document points, or nil when not cropping.
    public var cropDraft: CGRect? {
        didSet {
            needsDisplay = true
            window?.invalidateCursorRects(for: self)
        }
    }

    private var textView: CanvasTextView?
    private var trackingArea: NSTrackingArea?
    private var cropDrag: (handle: HandleKind?, start: CGPoint, original: CGRect)?

    public init(model: AnnotationEditorModel, renderer: AnnotationRenderer, mode: Mode) {
        self.model = model
        self.renderer = renderer
        self.mode = mode
        super.init(frame: .zero)
        wantsLayer = true
        layer?.drawsAsynchronously = false
        model.host = self
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(L("Screenshot canvas"))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// When true (overlay), clicks fall through to the superview, which forwards them selectively.
    public var forwardsMouseToSuperview = false

    override public var isFlipped: Bool { true }
    override public var acceptsFirstResponder: Bool { true }

    override public func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        if forwardsMouseToSuperview, hit === self { return nil }
        return hit
    }
    override public func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: - Coordinate mapping

    /// View-space position of document point (0, 0).
    public var documentOrigin: CGPoint {
        switch mode {
        case .overlay:
            return .zero
        case .editor:
            if cropDraft != nil { return .zero }
            let document = model.document
            let layout = document.beautify.layout(imageSize: document.cropRect.size)
            return CGPoint(x: layout.imageRect.minX - document.cropRect.minX, y: layout.imageRect.minY - document.cropRect.minY)
        }
    }

    public func documentPoint(fromView point: CGPoint) -> CGPoint { point - documentOrigin }
    public func viewRect(fromDocument rect: CGRect) -> CGRect { rect.offsetBy(dx: documentOrigin.x, dy: documentOrigin.y) }

    private var tolerance: CGFloat { 4 / max(zoomProvider(), 0.05) }

    /// The size the view should have in editor mode.
    public var editorContentSize: CGSize {
        if cropDraft != nil { return model.document.imageBounds.size }
        let document = model.document
        return document.beautify.layout(imageSize: document.cropRect.size).canvasSize
    }

    // MARK: - Drawing

    override public func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let document = model.document
        let hidden: Set<UUID> = model.editingTextID.map { [$0] } ?? []

        switch mode {
        case .overlay:
            ctx.saveGState()
            ctx.clip(to: document.cropRect)
            renderer.drawAnnotations(of: document, in: ctx, hiddenIDs: hidden)
            ctx.restoreGState()
        case .editor:
            if let crop = cropDraft {
                drawCropMode(document: document, crop: crop, in: ctx)
                return
            }
            renderer.drawDocument(document, in: ctx, includeBeautify: true, hiddenAnnotationIDs: hidden)
        }

        ctx.saveGState()
        ctx.translateBy(x: documentOrigin.x, y: documentOrigin.y)
        SelectionChrome.draw(model: model, in: ctx, zoom: zoomProvider())
        ctx.restoreGState()
    }

    private func drawCropMode(document: AnnotationDocument, crop: CGRect, in ctx: CGContext) {
        renderer.drawBaseImage(of: document, in: ctx)
        renderer.drawAnnotations(of: document, in: ctx)
        let zoom = max(zoomProvider(), 0.05)
        ctx.saveGState()
        ctx.addRect(document.imageBounds)
        ctx.addRect(crop)
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.55).cgColor)
        ctx.fillPath(using: .evenOdd)
        ctx.restoreGState()
        SelectionChrome.drawCropFrame(crop, in: ctx, zoom: zoom)
    }

    // MARK: - Host callbacks

    public func canvasNeedsDisplay(_ rect: CGRect?) {
        if let rect, mode == .overlay {
            setNeedsDisplay(viewRect(fromDocument: rect).insetBy(dx: -12, dy: -12))
        } else {
            needsDisplay = true
        }
        if let textView, let id = model.editingTextID, let annotation = model.document.annotation(withID: id) {
            layoutTextView(textView, for: annotation)
        }
    }

    public func canvasBeginTextEditing(_ id: UUID) {
        guard let annotation = model.document.annotation(withID: id), case .text(_, let string) = annotation.shape else { return }
        textView?.removeFromSuperview()
        let textView = CanvasTextView(frame: .zero)
        textView.delegate = self
        textView.onCommit = { [weak self] in self?.model.endTextEditing() }
        textView.string = string
        configure(textView, style: annotation.style)
        addSubview(textView)
        self.textView = textView
        layoutTextView(textView, for: annotation)
        window?.makeFirstResponder(textView)
        textView.selectAll(nil)
        if string.isEmpty { textView.setSelectedRange(NSRange(location: 0, length: 0)) }
    }

    public func canvasEndTextEditing() {
        guard let textView else { return }
        let hadFocus = window?.firstResponder === textView
        textView.delegate = nil
        textView.removeFromSuperview()
        self.textView = nil
        if hadFocus { window?.makeFirstResponder(mode == .overlay ? superview : self) }
        needsDisplay = true
    }

    private func configure(_ textView: CanvasTextView, style: AnnotationStyle) {
        let attributes = TextLayout.attributes(for: style)
        textView.font = attributes[.font] as? NSFont
        textView.textColor = TextLayout.foregroundColor(for: style).nsColor
        textView.insertionPointColor = TextLayout.foregroundColor(for: style).nsColor
        textView.typingAttributes = attributes
        let padding = TextLayout.padding(for: style)
        textView.textContainerInset = NSSize(width: padding.width, height: padding.height)
        if style.textBackground == .pill {
            textView.drawsBackground = true
            textView.backgroundColor = style.color.nsColor
            textView.wantsLayer = true
            textView.layer?.cornerRadius = min(style.fontSize * 0.45, 20)
        } else {
            textView.drawsBackground = false
            textView.wantsLayer = true
            textView.layer?.cornerRadius = 4
            textView.layer?.borderWidth = 1
            textView.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.8).cgColor
        }
    }

    private func layoutTextView(_ textView: CanvasTextView, for annotation: Annotation) {
        guard case .text(let origin, let string) = annotation.shape else { return }
        let frame = TextLayout.frame(origin: origin, string: string, style: annotation.style)
        textView.frame = viewRect(fromDocument: frame).insetBy(dx: 0, dy: 0)
        textView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    }

    public func textDidChange(_ notification: Notification) {
        guard let textView else { return }
        model.updateEditingText(textView.string)
    }

    public func textDidEndEditing(_ notification: Notification) {
        if model.editingTextID != nil { model.endTextEditing() }
    }

    // MARK: - Mouse

    override public func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect, .cursorUpdate], owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    override public func mouseDown(with event: NSEvent) {
        handleMouseDown(event)
    }

    override public func mouseDragged(with event: NSEvent) {
        handleMouseDragged(event)
    }

    override public func mouseUp(with event: NSEvent) {
        handleMouseUp(event)
    }

    override public func mouseMoved(with event: NSEvent) {
        updateCursor(for: event)
    }

    override public func cursorUpdate(with event: NSEvent) {
        updateCursor(for: event)
    }

    override public func rightMouseDown(with event: NSEvent) {
        let point = documentPoint(fromView: convert(event.locationInWindow, from: nil))
        if let hit = model.hitTest(point, tolerance: tolerance), !model.selection.contains(hit.id) {
            model.selection = [hit.id]
        }
        guard !model.selection.isEmpty else {
            super.rightMouseDown(with: event)
            return
        }
        NSMenu.popUpContextMenu(contextMenu(), with: event, for: self)
    }

    public func handleMouseDown(_ event: NSEvent) {
        if window?.firstResponder !== self, model.editingTextID == nil { window?.makeFirstResponder(self) }
        let viewPoint = convert(event.locationInWindow, from: nil)
        if let crop = cropDraft {
            let zoom = max(zoomProvider(), 0.05)
            let handle = HandleKind.rectHandles.first { crop.point(for: $0).distance(to: viewPoint) <= 8 / zoom }
            if handle != nil || crop.contains(viewPoint) {
                cropDrag = (handle, viewPoint, crop)
            } else {
                cropDrag = (.bottomRight, viewPoint, CGRect(origin: viewPoint, size: .zero))
            }
            return
        }
        model.mouseDown(at: documentPoint(fromView: viewPoint), modifiers: event.modifierFlags, clickCount: event.clickCount, tolerance: tolerance)
        updateCursor(for: event)
    }

    public func handleMouseDragged(_ event: NSEvent) {
        let viewPoint = convert(event.locationInWindow, from: nil)
        if let drag = cropDrag {
            let bounds = model.document.imageBounds
            var rect: CGRect
            if let handle = drag.handle {
                rect = drag.original.resizing(handle: handle, to: viewPoint, keepAspect: event.modifierFlags.contains(.shift))
            } else {
                rect = drag.original.offsetBy(dx: viewPoint.x - drag.start.x, dy: viewPoint.y - drag.start.y).clampedInside(bounds)
            }
            rect = rect.intersection(bounds)
            if !rect.isNull { cropDraft = rect.pixelAligned(scale: model.document.scale) }
            return
        }
        model.mouseDragged(to: documentPoint(fromView: viewPoint), modifiers: event.modifierFlags)
        autoscroll(with: event)
    }

    public func handleMouseUp(_ event: NSEvent) {
        if cropDrag != nil {
            cropDrag = nil
            if let draft = cropDraft, draft.width < 4 || draft.height < 4 { cropDraft = model.document.cropRect }
            return
        }
        model.mouseUp(at: documentPoint(fromView: convert(event.locationInWindow, from: nil)), modifiers: event.modifierFlags)
        updateCursor(for: event)
    }

    public func updateCursor(for event: NSEvent) {
        let viewPoint = convert(event.locationInWindow, from: nil)
        if let crop = cropDraft {
            let zoom = max(zoomProvider(), 0.05)
            if let handle = HandleKind.rectHandles.first(where: { crop.point(for: $0).distance(to: viewPoint) <= 8 / zoom }) {
                AnnotationEditorModel.cursor(for: handle).set()
            } else if crop.contains(viewPoint) {
                NSCursor.openHand.set()
            } else {
                NSCursor.crosshair.set()
            }
            return
        }
        if let textView, textView.frame.contains(viewPoint) { return }
        model.cursor(at: documentPoint(fromView: viewPoint), tolerance: tolerance).set()
    }

    // MARK: - Keyboard

    override public func keyDown(with event: NSEvent) {
        if !handleKeyDown(event) { super.keyDown(with: event) }
    }

    /// Handles canvas keyboard shortcuts. Returns true when the event was consumed.
    @discardableResult
    public func handleKeyDown(_ event: NSEvent) -> Bool {
        if model.editingTextID != nil { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let characters = event.charactersIgnoringModifiers?.lowercased() ?? ""

        if flags.contains(.command) {
            guard handlesCommandKeys else { return unhandledKeyDown?(event) ?? false }
            switch characters {
            case "z":
                if flags.contains(.shift) { model.redo() } else { model.undo() }
                return true
            case "d":
                model.duplicateSelection()
                return true
            case "a":
                model.selectAll()
                return true
            default:
                return unhandledKeyDown?(event) ?? false
            }
        }

        switch event.keyCode {
        case 51, 117:  // delete, forward delete
            if !model.selection.isEmpty {
                model.deleteSelection()
                return true
            }
        case 53:  // escape
            if model.isInteracting {
                model.cancelInteraction()
                return true
            }
            if !model.selection.isEmpty {
                model.selection.removeAll()
                return true
            }
        case 123, 124, 125, 126:  // arrows
            if !model.selection.isEmpty {
                let step: CGFloat = flags.contains(.shift) ? 10 : 1
                let dx: CGFloat = event.keyCode == 123 ? -step : (event.keyCode == 124 ? step : 0)
                let dy: CGFloat = event.keyCode == 126 ? -step : (event.keyCode == 125 ? step : 0)
                model.nudgeSelection(dx: dx, dy: dy)
                return true
            }
        case 36, 76:  // return: edit selected text
            if let single = model.singleSelection, single.kind == .text, !single.isLocked {
                model.beginTextEditing(single.id, isNew: false)
                return true
            }
        default:
            break
        }

        if flags.isDisjoint(with: [.control, .option]), characters.count == 1, let character = characters.first {
            if let tool = model.settings.values.visibleTools.first(where: { $0.keyEquivalent == character }) {
                model.tool = tool
                return true
            }
        }
        return unhandledKeyDown?(event) ?? false
    }

    // MARK: - Context menu

    private func contextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: L("Duplicate"), action: #selector(contextDuplicate), keyEquivalent: "")
        menu.addItem(withTitle: L("Bring to Front"), action: #selector(contextBringToFront), keyEquivalent: "")
        menu.addItem(withTitle: L("Send to Back"), action: #selector(contextSendToBack), keyEquivalent: "")
        menu.addItem(.separator())
        if let single = model.singleSelection {
            let lock = menu.addItem(withTitle: single.isLocked ? L("Unlock") : L("Lock"), action: #selector(contextToggleLock), keyEquivalent: "")
            lock.representedObject = single.id
        }
        menu.addItem(withTitle: L("Delete"), action: #selector(contextDelete), keyEquivalent: "")
        for item in menu.items { item.target = self }
        return menu
    }

    @objc private func contextDuplicate() { model.duplicateSelection() }
    @objc private func contextBringToFront() { model.bringSelectionToFront() }
    @objc private func contextSendToBack() { model.sendSelectionToBack() }
    @objc private func contextDelete() { model.deleteSelection() }
    @objc private func contextToggleLock(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID, let annotation = model.document.annotation(withID: id) else { return }
        model.setLocked(!annotation.isLocked, for: id)
    }
}

/// Inline text editor for text annotations.
final class CanvasTextView: NSTextView {
    var onCommit: (() -> Void)?

    override init(frame frameRect: NSRect) {
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.widthTracksTextView = false
        container.heightTracksTextView = false
        layout.addTextContainer(container)
        super.init(frame: frameRect, textContainer: container)
        isRichText = false
        allowsUndo = true
        isHorizontallyResizable = true
        isVerticallyResizable = true
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isContinuousSpellCheckingEnabled = false
        focusRingType = .none
        setAccessibilityLabel(L("Text annotation"))
    }

    override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == 53 || ((event.keyCode == 36 || event.keyCode == 76) && flags.contains(.command)) {
            onCommit?()
            return
        }
        super.keyDown(with: event)
    }
}
