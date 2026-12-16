import CoreGraphics
import Foundation

/// Coordinate conversions between the three spaces used during capture:
///
/// * **CG global** – Quartz display space: origin at the top-left of the primary display, y down (window list, ScreenCaptureKit).
/// * **AppKit global** – origin at the bottom-left of the primary display, y up (`NSScreen.frame`, `NSWindow.frame`).
/// * **Screen local** – origin at the top-left of a given screen, y down, in points (overlay & document coordinates).
public enum ScreenGeometry {
    /// Converts a rect from CG global space to AppKit global space.
    public static func appKitRect(fromCG rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryScreenHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Converts a rect from AppKit global space to CG global space.
    public static func cgRect(fromAppKit rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryScreenHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Converts an AppKit global rect into the local (top-left, y down) space of a screen whose AppKit frame is `screenFrame`.
    public static func localRect(fromAppKit rect: CGRect, screenFrame: CGRect) -> CGRect {
        CGRect(x: rect.minX - screenFrame.minX, y: screenFrame.maxY - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Converts a local rect of a screen back to AppKit global space.
    public static func appKitRect(fromLocal rect: CGRect, screenFrame: CGRect) -> CGRect {
        CGRect(x: rect.minX + screenFrame.minX, y: screenFrame.maxY - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Converts an AppKit global point into a screen's local space.
    public static func localPoint(fromAppKit point: CGPoint, screenFrame: CGRect) -> CGPoint {
        CGPoint(x: point.x - screenFrame.minX, y: screenFrame.maxY - point.y)
    }

    /// Converts a CG global rect into a screen's local space.
    public static func localRect(fromCG rect: CGRect, screenFrame: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        localRect(fromAppKit: appKitRect(fromCG: rect, primaryScreenHeight: primaryScreenHeight), screenFrame: screenFrame)
    }

    /// Converts a local rect of a screen into CG global space.
    public static func cgRect(fromLocal rect: CGRect, screenFrame: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        cgRect(fromAppKit: appKitRect(fromLocal: rect, screenFrame: screenFrame), primaryScreenHeight: primaryScreenHeight)
    }

    /// Converts a local rect (points) to an integral pixel rect for an image captured at `scale`,
    /// clamped to the image's pixel bounds.
    public static func pixelRect(fromLocal rect: CGRect, scale: CGFloat, imageSize: CGSize) -> CGRect {
        let bounds = CGRect(origin: .zero, size: imageSize)
        let pixel = CGRect(
            x: (rect.minX * scale).rounded(),
            y: (rect.minY * scale).rounded(),
            width: (rect.width * scale).rounded(),
            height: (rect.height * scale).rounded()
        )
        return pixel.intersection(bounds)
    }
}
