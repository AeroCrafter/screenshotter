import CoreGraphics
import Foundation

/// The editable state of a document that participates in undo/redo.
public struct DocumentState: Equatable, Sendable {
    public var annotations: [Annotation]
    public var cropRect: CGRect
    public var beautify: BeautifyStyle

    public init(annotations: [Annotation], cropRect: CGRect, beautify: BeautifyStyle) {
        self.annotations = annotations
        self.cropRect = cropRect
        self.beautify = beautify
    }
}

/// A captured (or opened) image plus its vector annotations.
///
/// Coordinates are expressed in points of the base image: `pixelWidth / scale` × `pixelHeight / scale`,
/// with the origin in the top-left corner and y growing downward.
public struct AnnotationDocument {
    public var baseImage: CGImage
    /// Pixels per point of `baseImage` (2 for Retina captures, 1 for most opened files).
    public var scale: CGFloat
    public var annotations: [Annotation]
    /// The visible part of the base image, in document points.
    public var cropRect: CGRect
    public var beautify: BeautifyStyle
    /// PNG data for image layers, keyed by asset identifier.
    public var assets: [UUID: Data]
    /// Optional metadata describing where the capture came from.
    public var sourceApplication: String?
    public var createdAt: Date

    public init(
        baseImage: CGImage,
        scale: CGFloat,
        annotations: [Annotation] = [],
        cropRect: CGRect? = nil,
        beautify: BeautifyStyle = .none,
        assets: [UUID: Data] = [:],
        sourceApplication: String? = nil,
        createdAt: Date = Date()
    ) {
        let safeScale = scale > 0 ? scale : 1
        self.baseImage = baseImage
        self.scale = safeScale
        self.annotations = annotations
        let bounds = CGRect(x: 0, y: 0, width: CGFloat(baseImage.width) / safeScale, height: CGFloat(baseImage.height) / safeScale)
        self.cropRect = (cropRect ?? bounds).intersection(bounds).isNull ? bounds : (cropRect ?? bounds).intersection(bounds)
        self.beautify = beautify
        self.assets = assets
        self.sourceApplication = sourceApplication
        self.createdAt = createdAt
    }

    /// Bounds of the full base image in points.
    public var imageBounds: CGRect {
        CGRect(x: 0, y: 0, width: CGFloat(baseImage.width) / scale, height: CGFloat(baseImage.height) / scale)
    }

    /// Size in pixels of the exported image without beautification.
    public var croppedPixelSize: CGSize {
        let pixel = cropRect.pixelRect(scale: scale)
        return pixel.size
    }

    public var state: DocumentState {
        get { DocumentState(annotations: annotations, cropRect: cropRect, beautify: beautify) }
        set {
            annotations = newValue.annotations
            cropRect = newValue.cropRect.intersection(imageBounds).isNull ? imageBounds : newValue.cropRect.intersection(imageBounds)
            beautify = newValue.beautify
        }
    }

    public func annotation(withID id: UUID) -> Annotation? {
        annotations.first { $0.id == id }
    }

    public func index(of id: UUID) -> Int? {
        annotations.firstIndex { $0.id == id }
    }

    /// The number the next step-counter badge should display.
    public var nextCounterNumber: Int {
        let numbers = annotations.compactMap { annotation -> Int? in
            if case .counter(_, let number) = annotation.shape { return number }
            return nil
        }
        return (numbers.max() ?? 0) + 1
    }

    /// Returns a document whose base image is cropped to `cropRect`, with annotations translated accordingly.
    /// Used when an in-place (overlay) capture is handed to the editor so the editor starts with just the selection.
    public func croppedToCropRect() -> AnnotationDocument {
        let pixelRect = cropRect.pixelRect(scale: scale)
        guard pixelRect.width >= 1, pixelRect.height >= 1, let cropped = baseImage.cropping(to: pixelRect) else { return self }
        let origin = CGPoint(x: pixelRect.minX / scale, y: pixelRect.minY / scale)
        let delta = CGPoint(x: -origin.x, y: -origin.y)
        return AnnotationDocument(
            baseImage: cropped,
            scale: scale,
            annotations: annotations.map { $0.moved(by: delta) },
            cropRect: nil,
            beautify: beautify,
            assets: assets,
            sourceApplication: sourceApplication,
            createdAt: createdAt
        )
    }
}

/// Bounded undo/redo history of document states.
public struct UndoHistory: Sendable {
    public private(set) var undoStack: [DocumentState] = []
    public private(set) var redoStack: [DocumentState] = []
    public let limit: Int

    public init(limit: Int = 200) {
        self.limit = max(1, limit)
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    /// Records `state` (the state *before* a change) as an undo step.
    public mutating func record(_ state: DocumentState) {
        if undoStack.last == state { return }
        undoStack.append(state)
        if undoStack.count > limit { undoStack.removeFirst(undoStack.count - limit) }
        redoStack.removeAll()
    }

    /// Returns the state to restore, pushing `current` onto the redo stack.
    public mutating func undo(current: DocumentState) -> DocumentState? {
        guard let previous = undoStack.popLast() else { return nil }
        redoStack.append(current)
        return previous
    }

    /// Returns the state to restore, pushing `current` onto the undo stack.
    public mutating func redo(current: DocumentState) -> DocumentState? {
        guard let next = redoStack.popLast() else { return nil }
        undoStack.append(current)
        return next
    }

    public mutating func removeAll() {
        undoStack.removeAll()
        redoStack.removeAll()
    }
}

// `CGImage` is immutable and thread-safe and every other stored property is a value type, so documents can be
// handed to background tasks for encoding.
extension AnnotationDocument: @unchecked Sendable {}
