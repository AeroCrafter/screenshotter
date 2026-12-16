import AppKit
import CoreGraphics

/// A window visible on screen, as reported by the window server.
public struct WindowInfo: Identifiable, Equatable, Sendable {
    public var id: CGWindowID
    /// Frame in AppKit global coordinates.
    public var frame: CGRect
    public var title: String
    public var ownerName: String
    public var ownerPID: pid_t
    public var layer: Int

    public init(id: CGWindowID, frame: CGRect, title: String, ownerName: String, ownerPID: pid_t, layer: Int) {
        self.id = id
        self.frame = frame
        self.title = title
        self.ownerName = ownerName
        self.ownerPID = ownerPID
        self.layer = layer
    }

    /// A short human readable label ("Safari — Apple").
    public var displayName: String {
        title.isEmpty ? ownerName : "\(ownerName) — \(title)"
    }
}

public enum WindowList {
    /// Window levels worth snapping to: normal windows, floating panels, modal panels and pop-up menus.
    static let snappableLayers: Set<Int> = [
        Int(CGWindowLevelForKey(.normalWindow)),
        Int(CGWindowLevelForKey(.floatingWindow)),
        Int(CGWindowLevelForKey(.modalPanelWindow)),
        Int(CGWindowLevelForKey(.popUpMenuWindow)),
        Int(CGWindowLevelForKey(.mainMenuWindow)),
        Int(CGWindowLevelForKey(.statusWindow)),
        Int(CGWindowLevelForKey(.dockWindow)),
    ]

    /// On-screen windows ordered front to back, excluding windows owned by `excludedPID`.
    public static func onScreenWindows(excludingPID excludedPID: pid_t? = ProcessInfo.processInfo.processIdentifier) -> [WindowInfo] {
        guard let raw = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return raw.compactMap { entry in
            parse(entry, primaryScreenHeight: primaryHeight, excludedPID: excludedPID)
        }
    }

    /// Parses one window-server dictionary. Exposed for testing.
    static func parse(_ entry: [String: Any], primaryScreenHeight: CGFloat, excludedPID: pid_t?) -> WindowInfo? {
        guard let number = entry[kCGWindowNumber as String] as? NSNumber,
            let layer = (entry[kCGWindowLayer as String] as? NSNumber)?.intValue,
            let pid = (entry[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
            let boundsDictionary = entry[kCGWindowBounds as String] as? NSDictionary,
            let bounds = CGRect(dictionaryRepresentation: boundsDictionary)
        else { return nil }
        if let excludedPID, pid == excludedPID { return nil }
        guard snappableLayers.contains(layer) else { return nil }
        let alpha = (entry[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
        guard alpha > 0.01, bounds.width >= 24, bounds.height >= 24 else { return nil }
        let owner = entry[kCGWindowOwnerName as String] as? String ?? ""
        // The menu bar and Dock backgrounds are owned by these processes and are not meaningful snap targets.
        if owner == "Window Server" || (owner == "Dock" && layer != Int(CGWindowLevelForKey(.dockWindow))) { return nil }
        let title = entry[kCGWindowName as String] as? String ?? ""
        return WindowInfo(
            id: CGWindowID(number.uint32Value),
            frame: ScreenGeometry.appKitRect(fromCG: bounds, primaryScreenHeight: primaryScreenHeight),
            title: title,
            ownerName: owner,
            ownerPID: pid,
            layer: layer
        )
    }

    /// The front-most window containing `point` (AppKit global).
    public static func window(at point: CGPoint, in windows: [WindowInfo]) -> WindowInfo? {
        windows.first { $0.frame.contains(point) }
    }
}
