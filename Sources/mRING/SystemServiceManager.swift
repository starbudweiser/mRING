import AppKit
import Foundation
import ServiceManagement

/// Gère l'enregistrement de mRING comme service système utilisateur (lancement silencieux à l'ouverture de session)
/// via SMAppService (macOS 13+) avec repli LaunchAgent utilisateur si nécessaire.
@MainActor
final class SystemServiceManager: ObservableObject {
    static let shared = SystemServiceManager()

    @Published private(set) var isEnabled: Bool = false
    @Published private(set) var statusDetail: String = ""

    private var launchAgentURL: URL {
        let dir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first!
            .appendingPathComponent("LaunchAgents", isDirectory: true)
        let label = Bundle.main.bundleIdentifier ?? "fr.stephan.mring"
        return dir.appendingPathComponent("\(label).plist")
    }

    private init() {
        refreshStatus()
    }

    func refreshStatus() {
        if SMAppService.mainApp.status == .enabled {
            isEnabled = true
            statusDetail = "SMAppService"
            return
        }
        if FileManager.default.fileExists(atPath: launchAgentURL.path) {
            isEnabled = true
            statusDetail = "LaunchAgent"
            return
        }
        isEnabled = false
        statusDetail = ""
    }

    func setEnabled(_ enable: Bool) {
        if enable {
            do {
                try SMAppService.mainApp.register()
                refreshStatus()
                if isEnabled { return }
            } catch {
                // Repli propre sur LaunchAgent utilisateur (lancement silencieux sans vol de focus)
            }
            installLaunchAgent()
        } else {
            try? SMAppService.mainApp.unregister()
            try? FileManager.default.removeItem(at: launchAgentURL)
        }
        refreshStatus()
    }

    func refreshFinderServices() {
        NSUpdateDynamicServices()
    }

    private func installLaunchAgent() {
        guard let execPath = Bundle.main.executablePath else { return }
        let label = Bundle.main.bundleIdentifier ?? "fr.stephan.mring"
        let dir = launchAgentURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [execPath, "--silent"],
            "RunAtLoad": true,
            "KeepAlive": false,
            "ProcessType": "Interactive"
        ]
        if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
            try? data.write(to: launchAgentURL, options: .atomic)
        }
    }
}
