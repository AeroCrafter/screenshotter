import OSLog

/// Unified logging for the SharedUI module.
enum Log {
    static let subsystem = Bundle.main.bundleIdentifier ?? "dev.screenshotter.Screenshotter"
    static let general = Logger(subsystem: subsystem, category: "SharedUI")
}
