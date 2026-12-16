import AnnotationKit
import AppKit
import ExportKit
import Observation
import SettingsKit
import SwiftUI
import UniformTypeIdentifiers

/// App services the editor uses so that saving, copying and pinning behave exactly like the rest of the app.
public struct EditorServices {
    /// Copies a flattened image.
    public var copy: (CGImage, CGFloat) -> Void
    /// Saves a flattened image to the default folder; returns the written URL.
    public var save: (CGImage, AnnotationDocument) -> URL?
    /// Pins a flattened image.
    public var pin: (CGImage, CGFloat) -> Void
    /// Recognizes and copies text in an image.
    public var recognizeText: (CGImage) -> Void

    public init(
        copy: @escaping (CGImage, CGFloat) -> Void,
        save: @escaping (CGImage, AnnotationDocument) -> URL?,
        pin: @escaping (CGImage, CGFloat) -> Void,
        recognizeText: @escaping (CGImage) -> Void
    ) {
        self.copy = copy
        self.save = save
        self.pin = pin
        self.recognizeText = recognizeText
    }
}

/// UI state of one editor window.
@MainActor
@Observable
final class EditorViewModel {
    enum InspectorTab: String, CaseIterable, Identifiable {
        case style, beautify, layers
        var id: String { rawValue }
    }

    let model: AnnotationEditorModel
    var inspectorTab: InspectorTab = .style
    var showsInspector = true
    var isCropping = false
    var zoom: CGFloat = 1
    var isDirty = false

    init(model: AnnotationEditorModel) {
        self.model = model
    }
}

/// A window for editing a capture with the full tool set, beautifier and layers.
@MainActor
public final class EditorWindowController: NSWindowController, NSWindowDelegate, NSMenuItemValidation {
    public let model: AnnotationEditorModel
    let viewModel: EditorViewModel
    let scrollView: EditorScrollView
    private let renderer = AnnotationRenderer()
    private let services: EditorServices
    private let settings: AppSettings
    private let autosaveURL: URL
    private var autosaveTask: Task<Void, Never>?
    /// The image file this editor was opened from or last saved to.
    public private(set) var fileURL: URL?
    /// Project file (.screenshotter) the editor was opened from or saved to.
    public private(set) var projectURL: URL?
    public var onClose: ((EditorWindowController) -> Void)?

    public static var autosaveDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Screenshotter/Autosave", isDirectory: true)
    }

    public init(document: AnnotationDocument, fileURL: URL? = nil, projectURL: URL? = nil, services: EditorServices, settings: AppSettings = .shared) {
        model = AnnotationEditorModel(document: document, settings: settings)
        model.snappingEnabled = true
        viewModel = EditorViewModel(model: model)
        self.services = services
        self.settings = settings
        self.fileURL = fileURL
        self.projectURL = projectURL
        autosaveURL = Self.autosaveDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(ProjectFile.fileExtension)
        let canvas = AnnotationCanvasView(model: model, renderer: renderer, mode: .editor)
        scrollView = EditorScrollView(canvas: canvas)

        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 1100, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.titlebarAppearsTransparent = false
        window.toolbarStyle = .unified
        window.minSize = CGSize(width: 720, height: 480)
        window.isReleasedWhenClosed = false
        window.tabbingMode = .preferred
        window.collectionBehavior = [.fullScreenPrimary]
        super.init(window: window)
        window.delegate = self

        let root = EditorRootView(controller: self, viewModel: viewModel)
        let hosting = NSHostingController(rootView: root)
        hosting.sceneBridgingOptions = [.toolbars, .title]
        // Keep the window size chosen below instead of shrinking to the content's ideal size.
        hosting.sizingOptions = []
        window.contentViewController = hosting
        window.setContentSize(Self.initialWindowSize(for: document))
        window.center()
        window.setFrameAutosaveName("EditorWindow")
        updateTitle()

        scrollView.onDropImage = { [weak self] data, image, scale in
            self?.model.addImageLayer(data: data, image: image, pointScale: scale)
        }
        scrollView.onMagnificationChange = { [weak self] zoom in
            self?.viewModel.zoom = zoom
        }
        model.onChange = { [weak self] in
            guard let self else { return }
            self.viewModel.isDirty = true
            self.window?.isDocumentEdited = true
            self.scrollView.updateCanvasSize()
            self.scheduleAutosave()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private static func initialWindowSize(for document: AnnotationDocument) -> CGSize {
        let screen = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1440, height: 900)
        let canvas = document.cropRect.size
        let width = min(max(canvas.width + 320, 820), screen.width * 0.9)
        let height = min(max(canvas.height + 140, 560), screen.height * 0.9)
        return CGSize(width: width, height: height)
    }

    public func present() {
        showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        scrollView.updateCanvasSize()
        DispatchQueue.main.async { [weak self] in
            self?.scrollView.zoomToFit()
            self?.window?.makeFirstResponder(self?.scrollView.canvas)
        }
    }

    private func updateTitle() {
        if let url = projectURL ?? fileURL {
            window?.title = url.deletingPathExtension().lastPathComponent
            window?.representedURL = url
        } else {
            let formatter = DateFormatter()
            formatter.dateStyle = .medium
            formatter.timeStyle = .short
            window?.title = LF("Screenshot — %@", formatter.string(from: model.document.createdAt))
        }
    }

    // MARK: - Rendering

    func flattenedImage() -> CGImage? {
        model.endTextEditing()
        return renderer.renderFlattened(model.document)
    }

    private func markExported() {
        viewModel.isDirty = false
        window?.isDocumentEdited = false
    }

    // MARK: - Actions

    func copyImage() {
        guard let image = flattenedImage() else { return }
        services.copy(image, model.document.scale)
        markExported()
    }

    func saveImage() {
        guard let image = flattenedImage() else { return }
        if let fileURL, let format = ImageFormat(fileExtension: fileURL.pathExtension) {
            do {
                try ImageEncoder.write(image, to: fileURL, format: format, pointScale: model.document.scale, quality: settings.jpegQuality)
                ToastPresenter.shared.show(L("Saved"), symbol: "square.and.arrow.down.fill", detail: fileURL.lastPathComponent)
                markExported()
            } catch {
                presentError(error)
            }
            return
        }
        if let url = services.save(image, model.document) {
            fileURL = url
            updateTitle()
            markExported()
        }
    }

    func saveImageAs() {
        guard let window, let image = flattenedImage() else { return }
        let panel = NSSavePanel()
        let accessory = FormatAccessory(initial: settings.saveFormat)
        panel.accessoryView = accessory.view
        panel.allowedContentTypes = [accessory.format.utType]
        accessory.onChange = { format in panel.allowedContentTypes = [format.utType] }
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.directoryURL = fileURL?.deletingLastPathComponent() ?? settings.values.saveDirectoryURL
        panel.nameFieldStringValue = (fileURL?.deletingPathExtension().lastPathComponent ?? window.title)
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            do {
                try ImageEncoder.write(image, to: url, format: accessory.format, pointScale: self.model.document.scale, quality: self.settings.jpegQuality)
                self.fileURL = url
                self.updateTitle()
                self.markExported()
                ToastPresenter.shared.show(L("Saved"), symbol: "square.and.arrow.down.fill", detail: url.lastPathComponent)
            } catch {
                self.presentError(error)
            }
        }
    }

    func saveProject() {
        guard let window else { return }
        model.endTextEditing()
        if let projectURL {
            writeProject(to: projectURL)
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [ProjectFile.utType]
        panel.canCreateDirectories = true
        panel.directoryURL = settings.values.saveDirectoryURL
        panel.nameFieldStringValue = fileURL?.deletingPathExtension().lastPathComponent ?? window.title
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            self.writeProject(to: url)
        }
    }

    private func writeProject(to url: URL) {
        do {
            try ProjectFile.write(model.document, to: url)
            projectURL = url
            updateTitle()
            markExported()
            NSDocumentController.shared.noteNewRecentDocumentURL(url)
            ToastPresenter.shared.show(L("Project saved"), symbol: "square.and.arrow.down.fill", detail: url.lastPathComponent)
        } catch {
            presentError(error)
        }
    }

    func pinImage() {
        guard let image = flattenedImage() else { return }
        services.pin(image, model.document.scale)
    }

    func recognizeText() {
        guard let image = flattenedImage() else { return }
        services.recognizeText(image)
    }

    func share(from view: NSView) {
        guard let image = flattenedImage() else { return }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("Screenshotter", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let fileURL = url.appendingPathComponent(window?.title.isEmpty == false ? FilenameTemplate.sanitize(window?.title ?? "Screenshot") : "Screenshot")
            .appendingPathExtension("png")
        do {
            try ImageEncoder.write(image, to: fileURL, format: .png, pointScale: model.document.scale)
        } catch {
            presentError(error)
            return
        }
        let picker = NSSharingServicePicker(items: [fileURL])
        picker.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    }

    // MARK: - Crop

    func beginCrop() {
        model.endTextEditing()
        model.selection.removeAll()
        viewModel.isCropping = true
        scrollView.canvas.cropDraft = model.document.cropRect
        scrollView.updateCanvasSize()
        scrollView.zoomToFit()
    }

    func applyCrop() {
        guard let draft = scrollView.canvas.cropDraft else { return }
        scrollView.canvas.cropDraft = nil
        viewModel.isCropping = false
        if draft.width >= 2, draft.height >= 2 { model.setCropRect(draft) }
        scrollView.updateCanvasSize()
        scrollView.zoomToFit()
    }

    func cancelCrop() {
        scrollView.canvas.cropDraft = nil
        viewModel.isCropping = false
        scrollView.updateCanvasSize()
        scrollView.zoomToFit()
    }

    func resetCrop() {
        scrollView.canvas.cropDraft = model.document.imageBounds
    }

    func setCropAspect(_ ratio: CGFloat?) {
        guard let draft = scrollView.canvas.cropDraft else { return }
        guard let ratio else { return }
        let bounds = model.document.imageBounds
        var size = draft.size
        if size.width / max(size.height, 1) > ratio { size.width = size.height * ratio } else { size.height = size.width / ratio }
        let rect = CGRect(x: draft.midX - size.width / 2, y: draft.midY - size.height / 2, width: size.width, height: size.height).clampedInside(bounds)
        scrollView.canvas.cropDraft = rect.pixelAligned(scale: model.document.scale)
    }

    // MARK: - Autosave

    private func scheduleAutosave() {
        autosaveTask?.cancel()
        let document = model.document
        let url = autosaveURL
        autosaveTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            await Task.detached(priority: .utility) {
                try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? ProjectFile.write(document, to: url)
            }.value
        }
    }

    private func removeAutosave() {
        autosaveTask?.cancel()
        try? FileManager.default.removeItem(at: autosaveURL)
    }

    // MARK: - Window delegate

    public func windowShouldClose(_ sender: NSWindow) -> Bool {
        model.endTextEditing()
        guard viewModel.isDirty, model.hasAnnotations || model.document.beautify.isEnabled || model.document.cropRect != model.document.imageBounds else {
            return true
        }
        let alert = NSAlert()
        alert.messageText = L("Keep your edits?")
        alert.informativeText = L("This screenshot has changes that were not copied or saved.")
        alert.addButton(withTitle: L("Save"))
        alert.addButton(withTitle: L("Cancel"))
        alert.addButton(withTitle: L("Don’t Save"))
        alert.buttons.last?.hasDestructiveAction = true
        alert.beginSheetModal(for: sender) { [weak self] response in
            guard let self else { return }
            switch response {
            case .alertFirstButtonReturn:
                self.saveImage()
                if !self.viewModel.isDirty { sender.close() }
            case .alertThirdButtonReturn:
                self.viewModel.isDirty = false
                sender.close()
            default:
                break
            }
        }
        return false
    }

    public func windowWillClose(_ notification: Notification) {
        removeAutosave()
        renderer.purgeCaches()
        onClose?(self)
    }

    // MARK: - Menu actions (responder chain)

    @objc func undo(_ sender: Any?) { model.undo() }
    @objc func redo(_ sender: Any?) { model.redo() }

    @objc func copy(_ sender: Any?) {
        if !model.selection.isEmpty, model.copySelection() { return }
        copyImage()
    }

    @objc func cut(_ sender: Any?) {
        guard model.copySelection() else { return }
        model.deleteSelection()
    }

    @objc func paste(_ sender: Any?) {
        if model.pasteAnnotations() { return }
        if let payload = scrollView.imagePayload(from: .general) {
            model.addImageLayer(data: payload.data, image: payload.image, pointScale: payload.scale)
        }
    }

    @objc func delete(_ sender: Any?) { model.deleteSelection() }
    @objc func duplicate(_ sender: Any?) { model.duplicateSelection() }
    @objc override public func selectAll(_ sender: Any?) { model.selectAll() }
    @objc func saveDocument(_ sender: Any?) { saveImage() }
    @objc func saveDocumentAs(_ sender: Any?) { saveImageAs() }
    @objc func saveProjectDocument(_ sender: Any?) { saveProject() }
    @objc func zoomIn(_ sender: Any?) { scrollView.zoom(by: 1.25) }
    @objc func zoomOut(_ sender: Any?) { scrollView.zoom(by: 0.8) }
    @objc func zoomToFit(_ sender: Any?) { scrollView.zoomToFit() }
    @objc func zoomToActualSize(_ sender: Any?) { scrollView.setZoom(1) }
    @objc func toggleInspector(_ sender: Any?) { viewModel.showsInspector.toggle() }
    @objc func cropImage(_ sender: Any?) { viewModel.isCropping ? applyCrop() : beginCrop() }
    @objc func copyText(_ sender: Any?) { recognizeText() }
    @objc func copyImageAction(_ sender: Any?) { copyImage() }
    @objc func pinToScreen(_ sender: Any?) { pinImage() }
    @objc func bringToFront(_ sender: Any?) { model.bringSelectionToFront() }
    @objc func sendToBack(_ sender: Any?) { model.sendSelectionToBack() }

    override public func cancelOperation(_ sender: Any?) {
        if viewModel.isCropping { cancelCrop() }
    }

    public func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(undo(_:)): return model.canUndo
        case #selector(redo(_:)): return model.canRedo
        case #selector(delete(_:)), #selector(duplicate(_:)), #selector(cut(_:)), #selector(bringToFront(_:)), #selector(sendToBack(_:)):
            return !model.selection.isEmpty
        case #selector(toggleInspector(_:)):
            menuItem.title = viewModel.showsInspector ? L("Hide Inspector") : L("Show Inspector")
            return true
        default:
            return true
        }
    }
}

/// Format popup shown in the Save As panel.
@MainActor
private final class FormatAccessory: NSObject {
    let view: NSView
    private let popup: NSPopUpButton
    private(set) var format: ImageFormat
    var onChange: ((ImageFormat) -> Void)?

    init(initial requested: ImageFormat) {
        let initial = requested.encodableOrPNG
        format = initial
        popup = NSPopUpButton(frame: .zero, pullsDown: false)
        for format in ImageFormat.encodableCases {
            popup.addItem(withTitle: format.displayName)
            popup.lastItem?.representedObject = format.rawValue
        }
        popup.selectItem(at: ImageFormat.encodableCases.firstIndex(of: initial) ?? 0)
        let label = NSTextField(labelWithString: L("Format:"))
        let stack = NSStackView(views: [label, popup])
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 20, bottom: 10, right: 20)
        view = stack
        super.init()
        popup.target = self
        popup.action = #selector(changed)
    }

    @objc private func changed() {
        guard let raw = popup.selectedItem?.representedObject as? String, let format = ImageFormat(rawValue: raw) else { return }
        self.format = format
        onChange?(format)
    }
}
