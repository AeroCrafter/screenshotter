import CoreGraphics
import Foundation

/// An sRGB color sampled from a captured image.
public struct SampledColor: Equatable, Sendable {
    public var red: UInt8
    public var green: UInt8
    public var blue: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public var hexString: String { String(format: "#%02X%02X%02X", red, green, blue) }
    public var rgbString: String { "rgb(\(red), \(green), \(blue))" }
}

/// Reads pixels from captured images for the magnifier loupe and the color picker.
public enum PixelSampler {
    /// Returns the sRGB color of the pixel at `pixel` (top-left origin) or nil when out of bounds.
    public static func color(in image: CGImage, atPixel pixel: CGPoint) -> SampledColor? {
        let x = Int(pixel.x.rounded(.down)), y = Int(pixel.y.rounded(.down))
        guard x >= 0, y >= 0, x < image.width, y < image.height,
            let cropped = image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1))
        else { return nil }
        var data = [UInt8](repeating: 0, count: 4)
        let drawn: Bool = data.withUnsafeMutableBytes { buffer in
            guard
                let ctx = CGContext(
                    data: buffer.baseAddress,
                    width: 1,
                    height: 1,
                    bitsPerComponent: 8,
                    bytesPerRow: 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )
            else { return false }
            ctx.interpolationQuality = .none
            ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        guard drawn else { return nil }
        return SampledColor(red: data[0], green: data[1], blue: data[2])
    }

    /// Returns a square crop of `radius` pixels around `pixel`, padded with transparency at the image edges.
    public static func neighborhood(of image: CGImage, aroundPixel pixel: CGPoint, radius: Int) -> CGImage? {
        let side = radius * 2 + 1
        let originX = Int(pixel.x.rounded(.down)) - radius
        let originY = Int(pixel.y.rounded(.down)) - radius
        let request = CGRect(x: originX, y: originY, width: side, height: side)
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let available = request.intersection(bounds)
        guard !available.isNull, available.width >= 1, let cropped = image.cropping(to: available) else { return nil }
        if available == request { return cropped }
        guard
            let ctx = CGContext(
                data: nil,
                width: side,
                height: side,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { return nil }
        let dx = available.minX - request.minX
        let dyTop = available.minY - request.minY
        // Bitmap contexts are y-up; place the crop relative to the top edge.
        let y = CGFloat(side) - dyTop - available.height
        ctx.draw(cropped, in: CGRect(x: dx, y: y, width: available.width, height: available.height))
        return ctx.makeImage()
    }
}
