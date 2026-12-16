import AppKit
import SwiftUI

/// Shared window levels.
public enum WindowLevels {
    /// The capture overlay: above the menu bar, Dock and other apps' panels, but below pop-up menus so the overlay's
    /// own menus (arrow styles, emoji picker) can appear on top of it.
    public static let overlay = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)
    /// HUDs and countdowns shown while no overlay is visible.
    public static let hud = NSWindow.Level.statusBar
    /// Color panel opened from the overlay.
    public static let aboveOverlay = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
}

/// A borderless, non-activating floating panel suitable for HUDs and toolbars.
open class FloatingPanel: NSPanel {
    public var allowsKey = false

    public init(contentRect: NSRect, level: NSWindow.Level = WindowLevels.hud, allowsKey: Bool = false) {
        super.init(contentRect: contentRect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        self.allowsKey = allowsKey
        self.level = level
        isFloatingPanel = true
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        animationBehavior = .utilityWindow
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
    }

    override open var canBecomeKey: Bool { allowsKey }
    override open var canBecomeMain: Bool { false }
}

/// SwiftUI background used by floating toolbars and HUDs.
struct HUDBackground: View {
    var cornerRadius: CGFloat = 12

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(.regularMaterial)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
            )
            .shadow(color: .black.opacity(0.22), radius: 10, y: 4)
    }
}

/// Square icon button used in toolbars.
struct ToolbarIconButton: View {
    var symbol: String
    var help: String
    var isSelected = false
    var isEnabled = true
    var size: CGFloat = 32
    var iconSize: CGFloat = 15
    var tint: Color? = nil
    var action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: iconSize, weight: .medium))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(isSelected ? Color.white : (tint ?? Color.primary))
                .frame(width: size, height: size)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isSelected ? Color.accentColor : (isHovering ? Color.primary.opacity(0.1) : Color.clear))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.35)
        .onHover { isHovering = $0 }
        .help(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A circular color swatch.
struct ColorSwatch: View {
    var color: Color
    var isSelected: Bool
    var size: CGFloat = 18
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(color)
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.25), lineWidth: 0.5))
                .frame(width: size, height: size)
                .padding(3)
                .overlay(
                    Circle().strokeBorder(Color.accentColor, lineWidth: isSelected ? 2 : 0)
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

extension NSScreen {
    /// The screen that currently contains the mouse pointer.
    static var underMouse: NSScreen? {
        let location = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(location, $0.frame, false) } ?? NSScreen.main
    }
}

/// Plays the capture sound when enabled.
@MainActor
public enum CaptureSound {
    private static let sound: NSSound? = {
        let path = "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Screen Capture.aif"
        if FileManager.default.fileExists(atPath: path) { return NSSound(contentsOfFile: path, byReference: true) }
        return NSSound(named: NSSound.Name("Pop"))
    }()

    public static func play() {
        guard let sound else { return }
        sound.stop()
        sound.play()
    }
}
