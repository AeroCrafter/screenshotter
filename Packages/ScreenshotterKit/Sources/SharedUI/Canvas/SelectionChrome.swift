import AnnotationKit
import AppKit

/// Draws selection outlines, handles, guides and the marquee. Sizes are divided by `zoom` so chrome keeps a constant
/// on-screen size regardless of magnification.
@MainActor
enum SelectionChrome {
    static let handleRadius: CGFloat = 4.5

    static func draw(model: AnnotationEditorModel, in ctx: CGContext, zoom: CGFloat) {
        let zoom = max(zoom, 0.05)
        let accent = NSColor.controlAccentColor.cgColor
        let editingID = model.editingTextID

        for annotation in model.selectedAnnotations where annotation.id != editingID && !annotation.isHidden {
            ctx.saveGState()
            let bounds = annotation.bounds.insetBy(dx: -2 / zoom, dy: -2 / zoom)
            switch annotation.kind {
            case .line, .arrow, .ruler:
                break
            default:
                ctx.setStrokeColor(accent)
                ctx.setLineWidth(1 / zoom)
                ctx.setLineDash(phase: 0, lengths: [4 / zoom, 3 / zoom])
                ctx.stroke(bounds)
            }
            ctx.restoreGState()
            if !annotation.isLocked, model.selection.count == 1 {
                for handle in annotation.handles {
                    drawHandle(at: handle.point, zoom: zoom, in: ctx, isControl: handle.kind == .control)
                }
            } else if annotation.isLocked {
                drawLockBadge(at: CGPoint(x: bounds.maxX, y: bounds.minY), zoom: zoom, in: ctx)
            }
        }

        if !model.guides.isEmpty {
            let crop = model.document.cropRect
            ctx.saveGState()
            ctx.setStrokeColor(NSColor.systemPink.cgColor)
            ctx.setLineWidth(1 / zoom)
            for guide in model.guides {
                switch guide.axis {
                case .vertical:
                    ctx.move(to: CGPoint(x: guide.position, y: crop.minY))
                    ctx.addLine(to: CGPoint(x: guide.position, y: crop.maxY))
                case .horizontal:
                    ctx.move(to: CGPoint(x: crop.minX, y: guide.position))
                    ctx.addLine(to: CGPoint(x: crop.maxX, y: guide.position))
                }
            }
            ctx.strokePath()
            ctx.restoreGState()
        }

        if let marquee = model.marqueeRect {
            ctx.saveGState()
            ctx.setFillColor(NSColor.controlAccentColor.withAlphaComponent(0.12).cgColor)
            ctx.fill(marquee)
            ctx.setStrokeColor(accent)
            ctx.setLineWidth(1 / zoom)
            ctx.stroke(marquee)
            ctx.restoreGState()
        }
    }

    static func drawHandle(at point: CGPoint, zoom: CGFloat, in ctx: CGContext, isControl: Bool = false) {
        let radius = (isControl ? handleRadius * 0.85 : handleRadius) / zoom
        let rect = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -0.5), blur: 2, color: NSColor.black.withAlphaComponent(0.35).cgColor)
        ctx.setFillColor(isControl ? NSColor.controlAccentColor.cgColor : NSColor.white.cgColor)
        ctx.fillEllipse(in: rect)
        ctx.restoreGState()
        ctx.saveGState()
        ctx.setStrokeColor(isControl ? NSColor.white.cgColor : NSColor.controlAccentColor.cgColor)
        ctx.setLineWidth(1.5 / zoom)
        ctx.strokeEllipse(in: rect)
        ctx.restoreGState()
    }

    static func drawLockBadge(at point: CGPoint, zoom: CGFloat, in ctx: CGContext) {
        guard let image = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil) else { return }
        let side = 14 / zoom
        let rect = CGRect(x: point.x - side / 2, y: point.y - side / 2, width: side, height: side)
        ctx.saveGState()
        ctx.setFillColor(NSColor.controlAccentColor.cgColor)
        ctx.fillEllipse(in: rect.insetBy(dx: -3 / zoom, dy: -3 / zoom))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        let tinted = image.withSymbolConfiguration(.init(paletteColors: [.white])) ?? image
        tinted.draw(in: rect.insetBy(dx: 1 / zoom, dy: 1 / zoom))
        NSGraphicsContext.restoreGraphicsState()
        ctx.restoreGState()
    }

    /// Crop frame with rule-of-thirds grid and handles.
    static func drawCropFrame(_ rect: CGRect, in ctx: CGContext, zoom: CGFloat) {
        ctx.saveGState()
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.45).cgColor)
        ctx.setLineWidth(1 / zoom)
        for fraction in [1.0 / 3.0, 2.0 / 3.0] {
            let x = rect.minX + rect.width * fraction
            let y = rect.minY + rect.height * fraction
            ctx.move(to: CGPoint(x: x, y: rect.minY)); ctx.addLine(to: CGPoint(x: x, y: rect.maxY))
            ctx.move(to: CGPoint(x: rect.minX, y: y)); ctx.addLine(to: CGPoint(x: rect.maxX, y: y))
        }
        ctx.strokePath()
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(2 / zoom)
        ctx.stroke(rect)
        ctx.restoreGState()
        for handle in HandleKind.rectHandles {
            drawHandle(at: rect.point(for: handle), zoom: zoom, in: ctx)
        }
    }
}
