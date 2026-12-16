import AppKit
import CoreGraphics

/// A platform-independent sRGB color used by annotations and settings.
public struct RGBAColor: Codable, Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red.clamped01
        self.green = green.clamped01
        self.blue = blue.clamped01
        self.alpha = alpha.clamped01
    }

    /// Parses `#RGB`, `#RRGGBB` or `#RRGGBBAA` (the leading `#` is optional).
    public init?(hex: String) {
        var string = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if string.hasPrefix("#") { string.removeFirst() }
        if string.count == 3 { string = string.map { "\($0)\($0)" }.joined() }
        guard string.count == 6 || string.count == 8, let value = UInt64(string, radix: 16) else { return nil }
        if string.count == 6 {
            self.init(
                red: Double((value >> 16) & 0xFF) / 255,
                green: Double((value >> 8) & 0xFF) / 255,
                blue: Double(value & 0xFF) / 255
            )
        } else {
            self.init(
                red: Double((value >> 24) & 0xFF) / 255,
                green: Double((value >> 16) & 0xFF) / 255,
                blue: Double((value >> 8) & 0xFF) / 255,
                alpha: Double(value & 0xFF) / 255
            )
        }
    }

    public init(cgColor: CGColor) {
        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
        let converted = cgColor.converted(to: srgb, intent: .defaultIntent, options: nil) ?? cgColor
        let components = converted.components ?? [0, 0, 0, 1]
        if components.count >= 4 {
            self.init(red: components[0], green: components[1], blue: components[2], alpha: components[3])
        } else if components.count == 2 {
            self.init(red: components[0], green: components[0], blue: components[0], alpha: components[1])
        } else {
            self.init(red: 0, green: 0, blue: 0, alpha: 1)
        }
    }

    public init(nsColor: NSColor) {
        if let srgb = nsColor.usingColorSpace(.sRGB) {
            self.init(
                red: Double(srgb.redComponent),
                green: Double(srgb.greenComponent),
                blue: Double(srgb.blueComponent),
                alpha: Double(srgb.alphaComponent)
            )
        } else {
            self.init(cgColor: nsColor.cgColor)
        }
    }

    /// `#RRGGBB` (alpha omitted) in uppercase.
    public var hexString: String {
        String(format: "#%02X%02X%02X", Int((red * 255).rounded()), Int((green * 255).rounded()), Int((blue * 255).rounded()))
    }

    public var cgColor: CGColor {
        CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    public var nsColor: NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    public func withAlpha(_ alpha: Double) -> RGBAColor {
        RGBAColor(red: red, green: green, blue: blue, alpha: alpha)
    }

    /// Relative luminance (WCAG) of the color.
    public var luminance: Double {
        func channel(_ value: Double) -> Double {
            value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(red) + 0.7152 * channel(green) + 0.0722 * channel(blue)
    }

    /// Black or white, whichever contrasts best with this color.
    public var contrastingForeground: RGBAColor {
        luminance > 0.45 ? .black : .white
    }

    public static let red = RGBAColor(hex: "#FF3B30")!
    public static let orange = RGBAColor(hex: "#FF9500")!
    public static let yellow = RGBAColor(hex: "#FFCC00")!
    public static let green = RGBAColor(hex: "#34C759")!
    public static let teal = RGBAColor(hex: "#30B0C7")!
    public static let blue = RGBAColor(hex: "#007AFF")!
    public static let purple = RGBAColor(hex: "#AF52DE")!
    public static let pink = RGBAColor(hex: "#FF2D55")!
    public static let black = RGBAColor(red: 0, green: 0, blue: 0)
    public static let white = RGBAColor(red: 1, green: 1, blue: 1)

    /// The default annotation palette.
    public static let defaultPalette: [RGBAColor] = [.red, .orange, .yellow, .green, .blue, .purple, .black, .white]
}

extension Double {
    var clamped01: Double { Swift.min(1, Swift.max(0, self.isFinite ? self : 0)) }
}
