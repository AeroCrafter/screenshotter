import OSLog

/// Unified logging for the ExportKit module.
enum Log {
    static let subsystem = Bundle.main.bundleIdentifier ?? "dev.screenshotter.Screenshotter"
    static let general = Logger(subsystem: subsystem, category: "ExportKit")
}
