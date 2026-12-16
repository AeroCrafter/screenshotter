import AppKit
import CaptureKit
import KeyboardShortcuts
import ServiceManagement
import SettingsKit
import SwiftUI

/// First-run window: explains the app, requests Screen Recording permission and offers key preferences.
@MainActor
public final class OnboardingWindowController: NSWindowController, NSWindowDelegate {
    private let model: OnboardingModel
    public var onFinish: (() -> Void)?

    public init(settings: AppSettings, permissionOnly: Bool) {
        model = OnboardingModel(settings: settings, permissionOnly: permissionOnly)
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 560, height: 520),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.contentViewController = NSHostingController(
            rootView: OnboardingView(model: model) { [weak self] in
                self?.finish()
            })
        window.delegate = self
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    public func present() {
        window?.layoutIfNeeded()
        window?.center()
        showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        model.startPolling()
    }

    private func finish() {
        model.settings.hasCompletedOnboarding = true
        model.stopPolling()
        window?.close()
    }

    public func windowWillClose(_ notification: Notification) {
        model.stopPolling()
        onFinish?()
    }
}

@MainActor
@Observable
final class OnboardingModel {
    let settings: AppSettings
    let permissionOnly: Bool
    var permissionGranted = ScreenPermission.isGranted
    var requestedPermission = false
    var launchAtLogin = SMAppService.mainApp.status == .enabled
    @ObservationIgnored private var pollTask: Task<Void, Never>?

    init(settings: AppSettings, permissionOnly: Bool) {
        self.settings = settings
        self.permissionOnly = permissionOnly
    }

    func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self else { return }
                self.permissionGranted = ScreenPermission.isGranted
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    func requestPermission() {
        requestedPermission = true
        if !ScreenPermission.request() {
            ScreenPermission.openSystemSettings()
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        if enabled { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    /// Relaunches the app so a newly granted permission takes effect.
    func relaunch() {
        let path = Bundle.main.bundlePath
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-n", path]
        try? process.run()
        NSApp.terminate(nil)
    }
}

private struct OnboardingView: View {
    @Bindable var model: OnboardingModel
    var onDone: () -> Void

    var body: some View {
        VStack(spacing: 22) {
            VStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 84, height: 84)
                Text(model.permissionOnly ? L("Screen Recording Permission Needed") : L("Welcome to Screenshotter"))
                    .font(.system(size: 24, weight: .bold))
                Text(L("Fast, private screenshots with powerful annotations. Everything stays on your Mac."))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
            }

            VStack(spacing: 12) {
                StepRow(number: 1, title: L("Allow screen recording"), detail: permissionDetail, done: model.permissionGranted) {
                    if model.permissionGranted {
                        Label(L("Allowed"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else if model.requestedPermission {
                        HStack {
                            Button(L("Open Settings")) { ScreenPermission.openSystemSettings() }
                            Button(L("Relaunch")) { model.relaunch() }
                                .help(L("macOS applies the permission after the app restarts."))
                        }
                    } else {
                        Button(L("Allow…")) { model.requestPermission() }
                            .buttonStyle(.borderedProminent)
                    }
                }
                if !model.permissionOnly {
                    StepRow(
                        number: 2, title: L("Choose your shortcut"), detail: L("Press it anywhere to capture an area."),
                        done: KeyboardShortcuts.getShortcut(for: .captureArea) != nil
                    ) {
                        KeyboardShortcuts.Recorder(for: .captureArea)
                    }
                    StepRow(number: 3, title: L("Open at login"), detail: L("Keep Screenshotter ready in the menu bar."), done: model.launchAtLogin) {
                        Toggle("", isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
                            .toggleStyle(.switch)
                            .labelsHidden()
                    }
                }
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.04)))

            HStack {
                Text(L("You can change everything later in Settings."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(model.permissionGranted ? L("Start Capturing") : L("Later"), action: onDone)
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
            }
        }
        .padding(.horizontal, 36)
        .padding(.top, 40)
        .padding(.bottom, 28)
        .frame(width: 560)
    }

    private var permissionDetail: String {
        model.permissionGranted
            ? L("Screenshotter can capture your screen.")
            : L("Required by macOS to take screenshots. Turn on Screenshotter in System Settings, then relaunch.")
    }
}

private struct StepRow<Accessory: View>: View {
    var number: Int
    var title: String
    var detail: String
    var done: Bool
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            ZStack {
                Circle().fill(done ? Color.green.opacity(0.18) : Color.accentColor.opacity(0.15))
                if done {
                    Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.green)
                } else {
                    Text("\(number)").font(.system(size: 13, weight: .bold)).foregroundStyle(.tint)
                }
            }
            .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            accessory()
        }
        .accessibilityElement(children: .combine)
    }
}
