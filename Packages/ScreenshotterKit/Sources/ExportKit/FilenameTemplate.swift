import Foundation

/// Values available to filename templates.
public struct FilenameContext: Sendable {
    public var date: Date
    public var applicationName: String?
    public var counter: Int
    public var pixelWidth: Int
    public var pixelHeight: Int

    public init(date: Date = Date(), applicationName: String? = nil, counter: Int = 1, pixelWidth: Int = 0, pixelHeight: Int = 0) {
        self.date = date
        self.applicationName = applicationName
        self.counter = counter
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }
}

/// Expands filename templates such as `Screenshot {date} at {time}`.
///
/// Supported tokens: `{date}` (2026-12-16), `{time}` (14.05.32), `{year}`, `{month}`, `{day}`, `{hour}`, `{minute}`,
/// `{second}`, `{app}`, `{counter}`, `{width}`, `{height}`.
public enum FilenameTemplate {
    public static let defaultTemplate = "Screenshot {date} at {time}"

    public static let tokens = [
        "{date}", "{time}", "{year}", "{month}", "{day}", "{hour}", "{minute}", "{second}", "{app}", "{counter}", "{width}", "{height}",
    ]

    public static func render(_ template: String, context: FilenameContext, calendar: Calendar = .current) -> String {
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: context.date)
        func two(_ value: Int?) -> String { String(format: "%02d", value ?? 0) }
        let year = String(components.year ?? 0)
        let replacements: [String: String] = [
            "{date}": "\(year)-\(two(components.month))-\(two(components.day))",
            "{time}": "\(two(components.hour)).\(two(components.minute)).\(two(components.second))",
            "{year}": year,
            "{month}": two(components.month),
            "{day}": two(components.day),
            "{hour}": two(components.hour),
            "{minute}": two(components.minute),
            "{second}": two(components.second),
            "{app}": context.applicationName ?? "Screen",
            "{counter}": String(context.counter),
            "{width}": String(context.pixelWidth),
            "{height}": String(context.pixelHeight),
        ]
        var result = template.isEmpty ? defaultTemplate : template
        for (token, value) in replacements {
            result = result.replacingOccurrences(of: token, with: value)
        }
        return sanitize(result)
    }

    /// Removes characters that are invalid in macOS filenames and trims the result.
    public static func sanitize(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "/:\\\0").union(.controlCharacters).union(.newlines)
        var cleaned = name.components(separatedBy: invalid).joined(separator: "-")
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        while cleaned.hasPrefix(".") { cleaned.removeFirst() }
        if cleaned.isEmpty { cleaned = "Screenshot" }
        if cleaned.count > 200 { cleaned = String(cleaned.prefix(200)) }
        return cleaned
    }

    /// Returns a URL in `directory` that does not collide with an existing file, appending " 2", " 3", … if needed.
    public static func uniqueURL(in directory: URL, baseName: String, fileExtension: String, fileManager: FileManager = .default) -> URL {
        var candidate = directory.appendingPathComponent(baseName).appendingPathExtension(fileExtension)
        var index = 2
        while fileManager.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(baseName) \(index)").appendingPathExtension(fileExtension)
            index += 1
        }
        return candidate
    }
}
