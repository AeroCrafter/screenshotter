import AnnotationKit
import AppKit
import ExportKit
import SwiftUI
import UniformTypeIdentifiers

/// Scroll view hosting the editor canvas, with zoom, centering and image drag & drop.
@MainActor
final class EditorScrollView: NSScrollView {
    let canvas: AnnotationCanvasView
    var onDropImage: ((Data, CGImage, CGFloat) -> Void)?
    var onMagnificationChange: ((CGFloat) -> Void)?

    init(canvas: AnnotationCanvasView) {
        self.canvas = canvas
        super.init(frame: .zero)
        contentView = CenteringClipView()
        documentView = canvas
        hasVerticalScroller = true
        hasHorizontalScroller = true
        autohidesScrollers = true
        allowsMagnification = true
        minMagnification = 0.05
        maxMagnification = 16
        drawsBackground = true
        backgroundColor = NSColor.windowBackgroundColor.blended(withFraction: 0.04, of: .black) ?? .windowBackgroundColor
        borderType = .noBorder
        scrollerStyle = .overlay
        canvas.zoomProvider = { [weak self] in self?.magnification ?? 1 }
        registerForDraggedTypes([.fileURL, .png, .tiff])
        NotificationCenter.default.addObserver(self, selector: #selector(didEndMagnify), name: NSScrollView.didEndLiveMagnifyNotification, object: self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var magnification: CGFloat {
        didSet { onMagnificationChange?(magnification) }
    }

    @objc private func didEndMagnify() {
        onMagnificationChange?(magnification)
        canvas.needsDisplay = true
    }

    /// Resizes the canvas to its content size (after crop or beautify changes).
    func updateCanvasSize() {
        let size = canvas.editorContentSize
        if canvas.frame.size != size {
            canvas.frame = CGRect(origin: .zero, size: size)
        }
        canvas.needsDisplay = true
    }

    func zoomToFit() {
        updateCanvasSize()
        let available = contentSize
        let size = canvas.frame.size
        guard size.width > 0, size.height > 0, available.width > 0 else { return }
        let factor = min((available.width - 48) / size.width, (available.height - 48) / size.height, 1)
        setMagnification(max(minMagnification, factor), centeredAt: CGPoint(x: size.width / 2, y: size.height / 2))
        onMagnificationChange?(magnification)
    }

    func zoom(by factor: CGFloat) {
        let center = CGPoint(x: documentVisibleRect.midX, y: documentVisibleRect.midY)
        setMagnification(min(maxMagnification, max(minMagnification, magnification * factor)), centeredAt: center)
        onMagnificationChange?(magnification)
        canvas.needsDisplay = true
    }

    func setZoom(_ value: CGFloat) {
        let center = CGPoint(x: documentVisibleRect.midX, y: documentVisibleRect.midY)
        setMagnification(min(maxMagnification, max(minMagnification, value)), centeredAt: center)
        onMagnificationChange?(magnification)
        canvas.needsDisplay = true
    }

    // MARK: - Drag & drop of images

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        imagePayload(from: sender.draggingPasteboard) != nil ? .copy : []
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let payload = imagePayload(from: sender.draggingPasteboard) else { return false }
        onDropImage?(payload.data, payload.image, payload.scale)
        return true
    }

    func imagePayload(from pasteboard: NSPasteboard) -> (data: Data, image: CGImage, scale: CGFloat)? {
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingContentsConformToTypes: [UTType.image.identifier]]) as? [URL],
            let url = urls.first, let data = try? Data(contentsOf: url), let loaded = ImageEncoder.load(data: data)
        {
            return (Self.pngData(loaded.image, scale: loaded.scale) ?? data, loaded.image, loaded.scale)
        }
        for type in [NSPasteboard.PasteboardType.png, .tiff] {
            if let data = pasteboard.data(forType: type), let loaded = ImageEncoder.load(data: data) {
                return (Self.pngData(loaded.image, scale: loaded.scale) ?? data, loaded.image, loaded.scale)
            }
        }
        return nil
    }

    private static func pngData(_ image: CGImage, scale: CGFloat) -> Data? {
        try? ImageEncoder.encode(image, format: .png, pointScale: scale)
    }
}

/// Keeps the document centered when it is smaller than the visible area.
final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposedBounds)
        guard let documentView else { return rect }
        let documentFrame = documentView.frame
        if rect.width > documentFrame.width {
            rect.origin.x = (documentFrame.width - rect.width) / 2
        }
        if rect.height > documentFrame.height {
            rect.origin.y = (documentFrame.height - rect.height) / 2
        }
        return rect
    }
}

/// SwiftUI wrapper for the editor scroll view.
struct EditorCanvasRepresentable: NSViewRepresentable {
    let scrollView: EditorScrollView

    func makeNSView(context: Context) -> EditorScrollView { scrollView }
    func updateNSView(_ nsView: EditorScrollView, context: Context) {}
}
