import AppKit
import SharedUI
import Sparkle

/// Sparkle integration. Updates are only enabled in builds that define an appcast URL (`SUFeedURL`) and a public
/// EdDSA key (`SUPublicEDKey`) — development builds have neither, so they never contact the network.
@MainActor
final class UpdaterController {
    private let controller: SPUStandardUpdaterController?

    init() {
        let info = Bundle.main.infoDictionary ?? [:]
        let feed = (info["SUFeedURL"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        let key = (info["SUPublicEDKey"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        if !feed.isEmpty, URL(string: feed) != nil, !key.isEmpty {
            controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        } else {
            controller = nil
        }
    }

    var isAvailable: Bool { controller != nil }

    func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }

    var settingsIntegration: UpdaterSettings? {
        guard let updater = controller?.updater else { return nil }
        return UpdaterSettings(
            automaticallyChecks: { updater.automaticallyChecksForUpdates },
            setAutomaticallyChecks: { updater.automaticallyChecksForUpdates = $0 },
            checkNow: { [weak self] in self?.checkForUpdates() },
            lastCheck: { updater.lastUpdateCheckDate }
        )
    }
}
