import CoreGraphics
import Foundation

/// Capture modes offered by the menu bar, the all-in-one HUD and the URL scheme.
public enum CaptureMode: String, CaseIterable, Sendable, Identifiable {
    case area, window, fullscreen, scrolling, text

    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .area: "rectangle.dashed"
        case .window: "macwindow"
        case .fullscreen: "display"
        case .scrolling: "arrow.up.and.down.text.horizontal"
        case .text: "text.viewfinder"
        }
    }
}

/// Commands accepted through the `screenshotter://` URL scheme (for Raycast, Alfred, Shortcuts, scripts).
///
/// ```
/// screenshotter://capture?mode=area|window|fullscreen|scrolling|text[&delay=3][&action=copy,save,editor,pin]
/// screenshotter://capture?rect=x,y,width,height[&action=…]     (global points, origin at the top-left of the main display)
/// screenshotter://capture?mode=scrolling&rect=x,y,width,height[&duration=10][&action=…]   (scripted scrolling capture)
/// screenshotter://repeat[?action=…]
/// screenshotter://all-in-one
/// screenshotter://open?path=/path/to/image.png
/// screenshotter://history
/// screenshotter://settings
/// ```
public enum URLCommand: Equatable, Sendable {
    case capture(mode: CaptureMode, delay: Int, actions: [PostCaptureAction]?, rect: CGRect?)
    /// Scrolling capture of a fixed area that finishes automatically after `duration` seconds.
    case scrollingCapture(rect: CGRect, duration: Int, actions: [PostCaptureAction]?)
    case repeatLast(actions: [PostCaptureAction]?)
    case allInOne
    case open(URL)
    case history
    case settings

    public static let scheme = "screenshotter"

    public init?(url: URL) {
        guard url.scheme?.lowercased() == Self.scheme else { return nil }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        var query: [String: String] = [:]
        for item in components?.queryItems ?? [] {
            query[item.name.lowercased()] = item.value ?? ""
        }
        let command = (url.host ?? components?.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) ?? "").lowercased()
        let actions = query["action"].flatMap(Self.parseActions)

        switch command {
        case "capture":
            let mode = query["mode"].flatMap { CaptureMode(rawValue: $0.lowercased()) } ?? .area
            let delay = min(60, max(0, Int(query["delay"] ?? "") ?? 0))
            let rect = query["rect"].flatMap(Self.parseRect)
            if query["rect"] != nil && rect == nil { return nil }
            if mode == .scrolling, let rect {
                let duration = min(120, max(1, Int(query["duration"] ?? "") ?? 10))
                self = .scrollingCapture(rect: rect, duration: duration, actions: actions)
            } else {
                self = .capture(mode: mode, delay: delay, actions: actions, rect: rect)
            }
        case "repeat":
            self = .repeatLast(actions: actions)
        case "all-in-one", "allinone":
            self = .allInOne
        case "open":
            guard let path = query["path"], !path.isEmpty else { return nil }
            self = .open(URL(fileURLWithPath: (path as NSString).expandingTildeInPath))
        case "history":
            self = .history
        case "settings", "preferences":
            self = .settings
        default:
            return nil
        }
    }

    static func parseActions(_ value: String) -> [PostCaptureAction]? {
        let names = value.lowercased().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        let actions = names.compactMap { name -> PostCaptureAction? in
            switch name {
            case "copy": .copy
            case "save": .save
            case "editor", "edit", "openeditor": .openEditor
            case "pin": .pin
            default: nil
            }
        }
        return actions.isEmpty ? nil : actions
    }

    static func parseRect(_ value: String) -> CGRect? {
        let numbers = value.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard numbers.count == 4, numbers[2] > 0, numbers[3] > 0 else { return nil }
        return CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
    }
}
