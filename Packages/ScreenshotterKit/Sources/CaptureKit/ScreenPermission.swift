import AppKit
import CoreGraphics

/// Screen Recording (TCC) permission helpers.
public enum ScreenPermission {
    /// Whether the app may capture screen content.
    public static var isGranted: Bool {
        CGPreflightScreenCaptureAccess()
    }

    /// Triggers the system permission prompt (only shown once per app; afterwards it adds the app to System Settings).
    @discardableResult
    public static func request() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    /// Opens System Settings ▸ Privacy & Security ▸ Screen & System Audio Recording.
    @MainActor
    public static func openSystemSettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture",
            "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture",
        ]
        for candidate in candidates {
            if let url = URL(string: candidate), NSWorkspace.shared.open(url) { return }
        }
    }
}
