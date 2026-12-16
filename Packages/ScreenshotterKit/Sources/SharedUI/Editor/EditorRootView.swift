import AnnotationKit
import AppKit
import SettingsKit
import SwiftUI

/// Root SwiftUI view of an editor window.
struct EditorRootView: View {
    let controller: EditorWindowController
    @Bindable var viewModel: EditorViewModel

    private var model: AnnotationEditorModel { viewModel.model }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                if viewModel.isCropping {
                    CropBar(controller: controller)
                } else {
                    HStack {
                        ToolPaletteView(model: model, axis: .horizontal)
                        Spacer(minLength: 8)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    // The inspector already shows every style control; the compact style bar appears only when it is hidden.
                    if !viewModel.showsInspector && !model.displayedCapabilities.isEmpty {
                        HStack {
                            StyleBarView(model: model)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                    }
                }
                EditorCanvasRepresentable(scrollView: controller.scrollView)
                    .frame(minWidth: 400, minHeight: 300)
                StatusBar(controller: controller, viewModel: viewModel)
            }
            if viewModel.showsInspector && !viewModel.isCropping {
                Divider()
                InspectorView(controller: controller, viewModel: viewModel)
                    .frame(width: InspectorView.width)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    model.undo()
                } label: {
                    Label(L("Undo"), systemImage: "arrow.uturn.backward")
                }
                .disabled(!model.canUndo)
                .help(L("Undo (⌘Z)"))
                Button {
                    model.redo()
                } label: {
                    Label(L("Redo"), systemImage: "arrow.uturn.forward")
                }
                .disabled(!model.canRedo)
                .help(L("Redo (⇧⌘Z)"))
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    controller.beginCrop()
                } label: {
                    Label(L("Crop"), systemImage: "crop")
                }
                .help(L("Crop (⌘K)"))
                .disabled(viewModel.isCropping)
                Button {
                    controller.recognizeText()
                } label: {
                    Label(L("Copy Text"), systemImage: "text.viewfinder")
                }
                .help(L("Copy Text (⇧⌘T)"))
                Button {
                    controller.pinImage()
                } label: {
                    Label(L("Pin"), systemImage: "pin")
                }
                .help(L("Pin to Screen (⇧⌘P)"))
                ShareButton(controller: controller)
                Button {
                    controller.saveImage()
                } label: {
                    Label(L("Save"), systemImage: "square.and.arrow.down")
                }
                .help(L("Save (⌘S)"))
                Button {
                    controller.copyImage()
                } label: {
                    Label(L("Copy"), systemImage: "doc.on.doc")
                }
                .help(L("Copy Image (⇧⌘C)"))
                Button {
                    viewModel.showsInspector.toggle()
                } label: {
                    Label(L("Inspector"), systemImage: "sidebar.right")
                }
                .help(L("Show or hide the inspector (⌥⌘I)"))
            }
        }
    }
}

/// Toolbar button that opens the system share picker anchored to itself.
private struct ShareButton: View {
    let controller: EditorWindowController

    var body: some View {
        ShareAnchor(controller: controller)
            .frame(width: 28, height: 22)
            .help(L("Share"))
    }
}

private struct ShareAnchor: NSViewRepresentable {
    let controller: EditorWindowController

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(
            image: NSImage(systemSymbolName: "square.and.arrow.up", accessibilityDescription: L("Share")) ?? NSImage(), target: context.coordinator,
            action: #selector(Coordinator.share(_:)))
        button.isBordered = false
        button.setAccessibilityLabel(L("Share"))
        return button
    }

    func updateNSView(_ nsView: NSButton, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(controller: controller) }

    @MainActor
    final class Coordinator: NSObject {
        let controller: EditorWindowController
        init(controller: EditorWindowController) { self.controller = controller }
        @objc func share(_ sender: NSButton) { controller.share(from: sender) }
    }
}

private struct CropBar: View {
    let controller: EditorWindowController

    private struct AspectPreset {
        let title: String
        let ratio: CGFloat
    }

    private static let aspectPresets: [AspectPreset] = [
        AspectPreset(title: "1:1", ratio: 1),
        AspectPreset(title: "4:3", ratio: 4.0 / 3.0),
        AspectPreset(title: "16:9", ratio: 16.0 / 9.0),
        AspectPreset(title: "3:4", ratio: 3.0 / 4.0),
        AspectPreset(title: "9:16", ratio: 9.0 / 16.0),
    ]

    var body: some View {
        HStack(spacing: 10) {
            Label(L("Crop"), systemImage: "crop").font(.system(size: 13, weight: .semibold))
            Divider().frame(height: 18)
            Text(L("Aspect:")).foregroundStyle(.secondary)
            ForEach(Self.aspectPresets, id: \.title) { preset in
                let (title, ratio) = (preset.title, preset.ratio)
                Button(title) { controller.setCropAspect(ratio) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            Spacer()
            Button(L("Reset")) { controller.resetCrop() }
            Button(L("Cancel")) { controller.cancelCrop() }
                .keyboardShortcut(.cancelAction)
            Button(L("Apply")) { controller.applyCrop() }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}

private struct StatusBar: View {
    let controller: EditorWindowController
    var viewModel: EditorViewModel

    var body: some View {
        let document = viewModel.model.document
        let layout = document.beautify.layout(imageSize: document.cropRect.size)
        let width = Int((layout.canvasSize.width * document.scale).rounded())
        let height = Int((layout.canvasSize.height * document.scale).rounded())
        HStack(spacing: 10) {
            Text(verbatim: "\(width) × \(height) px")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
            if viewModel.model.document.annotations.count > 0 {
                Text(LF("%lld annotations", viewModel.model.document.annotations.count))
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
            Spacer()
            Button {
                controller.scrollView.zoom(by: 0.8)
            } label: {
                Image(systemName: "minus.magnifyingglass")
            }
            .buttonStyle(.borderless)
            .help(L("Zoom Out (⌘−)"))
            Menu {
                Button(L("Zoom to Fit")) { controller.scrollView.zoomToFit() }
                Divider()
                ForEach([0.25, 0.5, 1, 2, 4], id: \.self) { value in
                    Button("\(Int(value * 100))%") { controller.scrollView.setZoom(value) }
                }
            } label: {
                Text("\(Int((viewModel.zoom * 100).rounded()))%")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .frame(minWidth: 40)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            Button {
                controller.scrollView.zoom(by: 1.25)
            } label: {
                Image(systemName: "plus.magnifyingglass")
            }
            .buttonStyle(.borderless)
            .help(L("Zoom In (⌘+)"))
        }
        .padding(.horizontal, 12)
        .frame(height: 28)
        .background(.bar)
    }
}
