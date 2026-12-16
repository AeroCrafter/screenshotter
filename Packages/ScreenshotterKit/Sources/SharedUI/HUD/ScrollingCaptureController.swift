import AppKit
import CaptureKit
import ExportKit
import SwiftUI

/// Captures a region repeatedly while the user scrolls and stitches the frames into one tall image.
@MainActor
public final class ScrollingCaptureController {
    private let displayID: CGDirectDisplayID
    private let rect: CGRect
    private let screenFrame: CGRect
    private let scale: CGFloat
    private let service: ScreenCaptureService
    private let completion: (CGImage?, CGFloat) -> Void
    private let stitcher = ScrollStitcher(maximumHeight: 40_000)
    private let model = ScrollingCaptureModel()

    private var frameWindow: NSPanel?
    private var controlPanel: FloatingPanel?
    private var loop: Task<Void, Never>?
    private var finished = false

    private let autoFinishAfter: TimeInterval?

    /// - Parameters:
    ///   - rect: region in the display's local coordinates (points, top-left origin).
    public convenience init(snapshot: DisplaySnapshot, rect: CGRect, service: ScreenCaptureService, completion: @escaping (CGImage?, CGFloat) -> Void) {
        self.init(displayID: snapshot.displayID, screenFrame: snapshot.frame, scale: snapshot.scale, rect: rect, service: service, completion: completion)
    }

    /// - Parameters:
    ///   - rect: region in the display's local coordinates (points, top-left origin).
    ///   - autoFinishAfter: finishes automatically after this many seconds (scripted captures); nil waits for Done.
    public init(
        displayID: CGDirectDisplayID,
        screenFrame: CGRect,
        scale: CGFloat,
        rect: CGRect,
        service: ScreenCaptureService,
        autoFinishAfter: TimeInterval? = nil,
        completion: @escaping (CGImage?, CGFloat) -> Void
    ) {
        self.displayID = displayID
        self.rect = rect
        self.screenFrame = screenFrame
        self.scale = scale
        self.service = service
        self.autoFinishAfter = autoFinishAfter
        self.completion = completion
    }

    public func start() {
        showFrame()
        showControls()
        loop = Task { [weak self] in
            await self?.runLoop()
        }
        if let autoFinishAfter {
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(autoFinishAfter))
                self?.finish(cancelled: false)
            }
        }
    }

    private func runLoop() async {
        var lastPreview = Date.distantPast
        while !Task.isCancelled, !finished {
            do {
                let frame = try await service.captureRegion(rect, displayID: displayID, showsCursor: false, excludeOwnWindows: true)
                guard !finished else { return }
                let result = stitcher.append(frame)
                switch result {
                case .started, .appended:
                    model.status = .capturing
                case .unchanged:
                    if stitcher.frameCount <= 1 { model.status = .waiting }
                case .lostTrack:
                    model.status = .tooFast
                case .limitReached:
                    model.status = .limit
                }
                model.heightPixels = stitcher.stitchedHeight
                if Date().timeIntervalSince(lastPreview) > 0.5, case .appended = result, let image = stitcher.makeImage() {
                    lastPreview = Date()
                    model.preview = ImageEncoder.thumbnail(of: image, maxPixelSize: 900).map { NSImage(cgImage: $0, size: .zero) }
                }
                if result == .limitReached {
                    finish(cancelled: false)
                    return
                }
            } catch {
                model.status = .error(error.localizedDescription)
            }
            try? await Task.sleep(for: .milliseconds(120))
        }
    }

    private func finish(cancelled: Bool) {
        guard !finished else { return }
        finished = true
        loop?.cancel()
        frameWindow?.orderOut(nil)
        controlPanel?.orderOut(nil)
        frameWindow = nil
        controlPanel = nil
        completion(cancelled ? nil : stitcher.makeImage(), scale)
    }

    // MARK: - Windows

    private func showFrame() {
        let global = ScreenGeometry.appKitRect(fromLocal: rect, screenFrame: screenFrame).insetBy(dx: -3, dy: -3)
        let panel = NSPanel(contentRect: global, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let border = NSView(frame: CGRect(origin: .zero, size: global.size))
        border.wantsLayer = true
        let shape = CAShapeLayer()
        shape.path = CGPath(rect: border.bounds.insetBy(dx: 1.5, dy: 1.5), transform: nil)
        shape.fillColor = nil
        shape.strokeColor = NSColor.controlAccentColor.cgColor
        shape.lineWidth = 3
        shape.lineDashPattern = [8, 5]
        border.layer?.addSublayer(shape)
        panel.contentView = border
        panel.orderFrontRegardless()
        frameWindow = panel
    }

    private func showControls() {
        let view = ScrollingCaptureControls(
            model: model, onDone: { [weak self] in self?.finish(cancelled: false) }, onCancel: { [weak self] in self?.finish(cancelled: true) })
        let host = NSHostingView(rootView: view)
        let size = host.fittingSize
        let global = ScreenGeometry.appKitRect(fromLocal: rect, screenFrame: screenFrame)
        // Prefer the right side of the region, then the left, then inside.
        var origin = CGPoint(x: global.maxX + 12, y: global.maxY - size.height)
        if origin.x + size.width > screenFrame.maxX { origin.x = global.minX - 12 - size.width }
        if origin.x < screenFrame.minX { origin.x = global.maxX - size.width - 12 }
        origin.y = min(max(origin.y, screenFrame.minY + 8), screenFrame.maxY - size.height - 8)
        let panel = FloatingPanel(contentRect: CGRect(origin: origin, size: size), level: .statusBar)
        panel.contentView = host
        panel.hasShadow = false
        panel.orderFrontRegardless()
        controlPanel = panel
    }
}

@MainActor
@Observable
final class ScrollingCaptureModel {
    enum Status: Equatable {
        case waiting, capturing, tooFast, limit
        case error(String)
    }

    var status: Status = .waiting
    var heightPixels = 0
    var preview: NSImage?
}

private struct ScrollingCaptureControls: View {
    var model: ScrollingCaptureModel
    var onDone: () -> Void
    var onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(L("Scrolling Capture"), systemImage: "arrow.up.and.down.text.horizontal")
                .font(.system(size: 13, weight: .semibold))
            Text(statusText)
                .font(.system(size: 11))
                .foregroundStyle(statusIsWarning ? Color.orange : Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 180, alignment: .leading)
            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06))
                if let preview = model.preview {
                    Image(nsImage: preview)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .padding(4)
                } else {
                    Image(systemName: "computermouse")
                        .font(.system(size: 22))
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(width: 180, height: 200)
            Text(LF("%lld px tall", model.heightPixels))
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
            HStack {
                Button(L("Cancel"), action: onCancel)
                Spacer()
                Button(L("Done"), action: onDone)
                    .buttonStyle(.borderedProminent)
                    .disabled(model.heightPixels == 0)
            }
        }
        .padding(14)
        .background(HUDBackground(cornerRadius: 14))
        .padding(12)
    }

    private var statusText: String {
        switch model.status {
        case .waiting: L("Scroll down slowly inside the highlighted area.")
        case .capturing: L("Capturing… keep scrolling, then click Done.")
        case .tooFast: L("Scrolled too fast. Scroll back up a little.")
        case .limit: L("Maximum height reached.")
        case .error(let message): message
        }
    }

    private var statusIsWarning: Bool {
        switch model.status {
        case .tooFast, .limit, .error: true
        default: false
        }
    }
}
