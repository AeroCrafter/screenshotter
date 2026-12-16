import OSLog

/// Unified logging for the CaptureKit module.
enum Log {
    static let subsystem = Bundle.main.bundleIdentifier ?? "dev.screenshotter.Screenshotter"
    static let general = Logger(subsystem: subsystem, category: "CaptureKit")
}
