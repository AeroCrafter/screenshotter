import KeyboardShortcuts

/// Global keyboard shortcuts. All of them can be changed in Settings ▸ Shortcuts.
public extension KeyboardShortcuts.Name {
    static let captureArea = Self("captureArea", initial: .init(.two, modifiers: [.command, .shift]))
    static let captureFullscreen = Self("captureFullscreen", initial: .init(.one, modifiers: [.command, .shift]))
    static let captureWindow = Self("captureWindow")
    static let captureScrolling = Self("captureScrolling")
    static let captureText = Self("captureText")
    static let repeatLastCapture = Self("repeatLastCapture")
    static let allInOne = Self("allInOne")
    static let openHistory = Self("openHistory")

    /// Every global shortcut, in the order shown in Settings.
    static let allCaptureShortcuts: [KeyboardShortcuts.Name] = [
        .captureArea, .captureWindow, .captureFullscreen, .captureScrolling, .captureText, .repeatLastCapture, .allInOne, .openHistory,
    ]
}
