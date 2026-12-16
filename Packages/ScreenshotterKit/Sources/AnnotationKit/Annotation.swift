import CoreGraphics
import Foundation

/// How arrows terminate.
public enum ArrowHeadStyle: String, Codable, CaseIterable, Sendable {
    case filled
    case open
    case double
    case none
}

/// How shapes are painted.
public enum ShapeFillStyle: String, Codable, CaseIterable, Sendable {
    case stroke
    case fill
    case strokeAndTint
}

/// Decoration applied behind or around text.
public enum TextBackgroundStyle: String, Codable, CaseIterable, Sendable {
    case plain
    case outline
    case pill
}

/// Visual attributes shared by all annotation kinds. Each kind reads only the fields relevant to it.
public struct AnnotationStyle: Codable, Equatable, Sendable {
    public var color: RGBAColor
    public var lineWidth: CGFloat
    public var opacity: Double
    public var fill: ShapeFillStyle
    public var cornerRadius: CGFloat
    public var arrowHead: ArrowHeadStyle
    public var fontSize: CGFloat
    public var textBackground: TextBackgroundStyle
    public var shadow: Bool
    /// Blur radius / pixel block size / magnification, depending on the kind.
    public var intensity: CGFloat

    public init(
        color: RGBAColor = .red,
        lineWidth: CGFloat = 4,
        opacity: Double = 1,
        fill: ShapeFillStyle = .stroke,
        cornerRadius: CGFloat = 6,
        arrowHead: ArrowHeadStyle = .filled,
        fontSize: CGFloat = 22,
        textBackground: TextBackgroundStyle = .plain,
        shadow: Bool = true,
        intensity: CGFloat = 12
    ) {
        self.color = color
        self.lineWidth = lineWidth
        self.opacity = opacity
        self.fill = fill
        self.cornerRadius = cornerRadius
        self.arrowHead = arrowHead
        self.fontSize = fontSize
        self.textBackground = textBackground
        self.shadow = shadow
        self.intensity = intensity
    }

    public static let `default` = AnnotationStyle()
}

/// Geometry of an annotation in document coordinates (points, origin top-left, y down).
public enum AnnotationShape: Codable, Equatable, Sendable {
    case rectangle(CGRect)
    case ellipse(CGRect)
    case line(start: CGPoint, end: CGPoint)
    case arrow(start: CGPoint, end: CGPoint, control: CGPoint?)
    case freehand([CGPoint])
    case highlighter([CGPoint])
    case text(origin: CGPoint, string: String)
    case counter(center: CGPoint, number: Int)
    case blur(CGRect)
    case pixelate(CGRect)
    case spotlight(CGRect, elliptical: Bool)
    case magnifier(CGRect)
    case stamp(center: CGPoint, symbol: String)
    case image(CGRect, assetID: UUID)
    case ruler(start: CGPoint, end: CGPoint)
}

/// The kind of an annotation, independent of its geometry.
public enum AnnotationKind: String, Codable, CaseIterable, Sendable {
    case rectangle, ellipse, line, arrow, freehand, highlighter, text, counter
    case blur, pixelate, spotlight, magnifier, stamp, image, ruler
}

public extension AnnotationShape {
    var kind: AnnotationKind {
        switch self {
        case .rectangle: .rectangle
        case .ellipse: .ellipse
        case .line: .line
        case .arrow: .arrow
        case .freehand: .freehand
        case .highlighter: .highlighter
        case .text: .text
        case .counter: .counter
        case .blur: .blur
        case .pixelate: .pixelate
        case .spotlight: .spotlight
        case .magnifier: .magnifier
        case .stamp: .stamp
        case .image: .image
        case .ruler: .ruler
        }
    }

    /// True for kinds that are defined by a rectangle and resize with eight handles.
    var isRectBased: Bool {
        switch self {
        case .rectangle, .ellipse, .blur, .pixelate, .spotlight, .magnifier, .image: true
        default: false
        }
    }

    /// True for kinds that obscure image content (used to keep them painted beneath other annotations).
    var isRedaction: Bool {
        switch self {
        case .blur, .pixelate: true
        default: false
        }
    }
}

/// A single editable annotation.
public struct Annotation: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var shape: AnnotationShape
    public var style: AnnotationStyle
    public var isLocked: Bool
    public var isHidden: Bool

    public init(
        id: UUID = UUID(),
        shape: AnnotationShape,
        style: AnnotationStyle = .default,
        isLocked: Bool = false,
        isHidden: Bool = false
    ) {
        self.id = id
        self.shape = shape
        self.style = style
        self.isLocked = isLocked
        self.isHidden = isHidden
    }

    public var kind: AnnotationKind { shape.kind }
}
