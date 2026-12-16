import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import libwebp

/// Output file formats.
public enum ImageFormat: String, Codable, CaseIterable, Sendable, Identifiable {
    case png
    case jpeg
    case heic
    case tiff
    case pdf
    case webp
    case avif

    public var id: String { rawValue }

    public var fileExtension: String {
        switch self {
        case .png: "png"
        case .jpeg: "jpg"
        case .heic: "heic"
        case .tiff: "tiff"
        case .pdf: "pdf"
        case .webp: "webp"
        case .avif: "avif"
        }
    }

    public var utType: UTType {
        switch self {
        case .png: .png
        case .jpeg: .jpeg
        case .heic: .heic
        case .tiff: .tiff
        case .pdf: .pdf
        case .webp: .webP
        case .avif: UTType("public.avif") ?? .image
        }
    }

    public var displayName: String {
        switch self {
        case .png: "PNG"
        case .jpeg: "JPEG"
        case .heic: "HEIC"
        case .tiff: "TIFF"
        case .pdf: "PDF"
        case .webp: "WebP"
        case .avif: "AVIF"
        }
    }

    /// Whether this Mac can write the format. WebP and PDF are encoded by the app itself; the others depend on
    /// ImageIO (AVIF, for example, cannot be written on every Mac).
    public var isEncodable: Bool {
        switch self {
        case .webp, .pdf: return true
        default:
            let identifiers = CGImageDestinationCopyTypeIdentifiers() as? [String] ?? []
            return identifiers.contains(utType.identifier)
        }
    }

    /// Formats that can be written on this Mac, in display order.
    public static var encodableCases: [ImageFormat] { allCases.filter(\.isEncodable) }

    /// `self` when it can be written on this Mac, otherwise PNG.
    public var encodableOrPNG: ImageFormat { isEncodable ? self : .png }

    /// Whether the format supports a lossy quality setting.
    public var supportsQuality: Bool { self == .jpeg || self == .heic || self == .webp || self == .avif }

    /// Whether the format preserves transparency.
    public var supportsTransparency: Bool { self != .jpeg }

    public init?(fileExtension: String) {
        switch fileExtension.lowercased() {
        case "png": self = .png
        case "jpg", "jpeg": self = .jpeg
        case "heic", "heif": self = .heic
        case "tif", "tiff": self = .tiff
        case "pdf": self = .pdf
        case "webp": self = .webp
        case "avif": self = .avif
        default: return nil
        }
    }
}

public enum ImageEncoderError: LocalizedError {
    case encodingFailed(ImageFormat)

    public var errorDescription: String? {
        switch self {
        case .encodingFailed(let format): "Could not encode the image as \(format.displayName)."
        }
    }
}

/// Encodes images to files or data.
public enum ImageEncoder {
    /// Encodes `image`.
    /// - Parameters:
    ///   - pointScale: pixels per point; stored as DPI so the image opens at its natural size.
    ///   - quality: 0…1 for lossy formats.
    public static func encode(_ image: CGImage, format: ImageFormat, pointScale: CGFloat, quality: Double = 0.9) throws -> Data {
        if format == .pdf {
            return try pdfData(image, pointScale: pointScale)
        }
        if format == .webp {
            return try webpData(image, quality: quality)
        }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, format.utType.identifier as CFString, 1, nil) else {
            throw ImageEncoderError.encodingFailed(format)
        }
        let dpi = 72 * max(pointScale, 0.01)
        var properties: [CFString: Any] = [
            kCGImagePropertyDPIWidth: dpi,
            kCGImagePropertyDPIHeight: dpi,
        ]
        if format.supportsQuality {
            properties[kCGImageDestinationLossyCompressionQuality] = min(1, max(0.05, quality))
        }
        let source = format.supportsTransparency ? image : (flattenedOnWhite(image) ?? image)
        CGImageDestinationAddImage(destination, source, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ImageEncoderError.encodingFailed(format) }
        return data as Data
    }

    /// Writes `image` to `url` atomically.
    public static func write(_ image: CGImage, to url: URL, format: ImageFormat, pointScale: CGFloat, quality: Double = 0.9) throws {
        let data = try encode(image, format: format, pointScale: pointScale, quality: quality)
        try data.write(to: url, options: .atomic)
    }

    /// Resamples `image` by `factor` (e.g. 0.5 to save a Retina capture at 1×).
    public static func resample(_ image: CGImage, factor: CGFloat) -> CGImage? {
        guard factor > 0, factor != 1 else { return image }
        let width = max(1, Int((CGFloat(image.width) * factor).rounded()))
        let height = max(1, Int((CGFloat(image.height) * factor).rounded()))
        let space = image.colorSpace.flatMap { $0.supportsOutput ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard
            let ctx = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            )
        else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }

    /// Creates a downscaled thumbnail whose longest side is at most `maxPixelSize`.
    public static func thumbnail(of image: CGImage, maxPixelSize: CGFloat) -> CGImage? {
        let longest = CGFloat(max(image.width, image.height))
        guard longest > maxPixelSize else { return image }
        return resample(image, factor: maxPixelSize / longest)
    }

    /// Loads an image file, returning the image and its point scale derived from DPI metadata.
    public static func load(contentsOf url: URL) -> (image: CGImage, scale: CGFloat)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return load(source: source)
    }

    public static func load(data: Data) -> (image: CGImage, scale: CGFloat)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return load(source: source)
    }

    private static func load(source: CGImageSource) -> (image: CGImage, scale: CGFloat)? {
        let options: [CFString: Any] = [kCGImageSourceShouldCache: true]
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, options as CFDictionary) else { return nil }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let dpi = (properties?[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue ?? 72
        let scale = CGFloat(max(1, min(4, (dpi / 72).rounded())))
        return (image, scale)
    }

    private static func pdfData(_ image: CGImage, pointScale: CGFloat) throws -> Data {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: CGFloat(image.width) / pointScale, height: CGFloat(image.height) / pointScale)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
            let ctx = CGContext(consumer: consumer, mediaBox: &box, nil)
        else {
            throw ImageEncoderError.encodingFailed(.pdf)
        }
        ctx.beginPDFPage(nil)
        ctx.interpolationQuality = .high
        ctx.draw(image, in: box)
        ctx.endPDFPage()
        ctx.closePDF()
        return data as Data
    }

    /// Encodes WebP with libwebp (ImageIO can only decode WebP). Quality 1.0 produces a lossless file.
    private static func webpData(_ image: CGImage, quality: Double) throws -> Data {
        let width = image.width, height = image.height
        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard
                let ctx = CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )
            else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { throw ImageEncoderError.encodingFailed(.webp) }
        // libwebp expects straight (non-premultiplied) alpha.
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Int(pixels[index + 3])
            guard alpha > 0, alpha < 255 else { continue }
            for channel in 0..<3 {
                pixels[index + channel] = UInt8(min(255, Int(pixels[index + channel]) * 255 / alpha))
            }
        }
        var output: UnsafeMutablePointer<UInt8>?
        let size = pixels.withUnsafeBufferPointer { buffer -> Int in
            guard let base = buffer.baseAddress else { return 0 }
            if quality >= 0.995 {
                return WebPEncodeLosslessRGBA(base, Int32(width), Int32(height), Int32(bytesPerRow), &output)
            }
            return WebPEncodeRGBA(base, Int32(width), Int32(height), Int32(bytesPerRow), Float(min(1, max(0.05, quality)) * 100), &output)
        }
        guard size > 0, let output else { throw ImageEncoderError.encodingFailed(.webp) }
        defer { WebPFree(output) }
        return Data(bytes: output, count: size)
    }

    private static func flattenedOnWhite(_ image: CGImage) -> CGImage? {
        guard image.alphaInfo != .none, image.alphaInfo != .noneSkipFirst, image.alphaInfo != .noneSkipLast else { return image }
        let space = image.colorSpace.flatMap { $0.supportsOutput ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard
            let ctx = CGContext(
                data: nil,
                width: image.width,
                height: image.height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: space,
                bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            )
        else { return nil }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(rect)
        ctx.draw(image, in: rect)
        return ctx.makeImage()
    }
}
