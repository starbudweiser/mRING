import AppKit
import Combine
import Foundation
import SwiftUI

extension Notification.Name {
    static let mringPresenceChanged = Notification.Name("fr.stephan.mring.presenceChanged")
    static let mringOpenSettings = Notification.Name("fr.stephan.mring.openSettings")
    static let mringZoomChanged = Notification.Name("fr.stephan.mring.zoomChanged")
}

enum AppPaths {
    static var isDev: Bool {
        Bundle.main.bundleIdentifier?.hasSuffix(".dev") == true ||
        ProcessInfo.processInfo.arguments.contains("--dev")
    }

    static var appSupportDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let folder = isDev ? "mRING-dev" : "mRING"
        let dir = base.appendingPathComponent(folder, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var settingsURL: URL { appSupportDir.appendingPathComponent("settings.json") }
    static var historyURL: URL { appSupportDir.appendingPathComponent("history.json") }
}

@MainActor
final class AppStore: ObservableObject {
    static let shared = AppStore()

    static let baseWindowSize = NSSize(width: 1200, height: 760)
    static let minWindowSize = NSSize(width: 1180, height: 700)

    @Published var settings: AppSettings {
        didSet {
            saveSettings()
            watchedManager.sync(folders: settings.watchedFolders)
            if oldValue.presenceMode != settings.presenceMode {
                NotificationCenter.default.post(name: .mringPresenceChanged, object: nil)
            }
            if oldValue.legibleFont != settings.legibleFont {
                Fonts.apply(settings.legibleFont)
        BackgroundRemover.shared.customModelsFolderPath = settings.modelsFolderPath
            }
            if oldValue.modelsFolderPath != settings.modelsFolderPath {
                BackgroundRemover.shared.customModelsFolderPath = settings.modelsFolderPath
            }
            if abs(oldValue.interfaceZoom - settings.interfaceZoom) > 0.001 {
                NotificationCenter.default.post(name: .mringZoomChanged, object: nil)
            }
        }
    }
    @Published var appliedZoom: Double = 1.0
    @Published var selectedTab: NavTab = .wheel
    @Published var history: [ConversionRecord] = []
    @Published var activeConversions: Int = 0
    @Published var accessibilityGranted: Bool = false

    let eventMonitor = EventMonitor()
    let watchedManager = WatchedFolderManager()
    let wheelOverlay = WheelOverlayController()
    let toastOverlay = ProgressToastController()
    private var accessibilityPollTimer: Timer?

    private init() {
        if let data = try? Data(contentsOf: AppPaths.settingsURL),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            self.settings = decoded
        } else {
            self.settings = AppSettings()
        }

        if let data = try? Data(contentsOf: AppPaths.historyURL),
           let decoded = try? JSONDecoder().decode([ConversionRecord].self, from: data) {
            self.history = decoded
        }

        Fonts.apply(settings.legibleFont)
        BackgroundRemover.shared.customModelsFolderPath = settings.modelsFolderPath
        let screenArea = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame.size ?? NSSize(width: 1440, height: 900)
        appliedZoom = InterfaceZoom.fitting(settings.interfaceZoom, in: screenArea, base: Self.minWindowSize)

        setupMonitors()
    }

    func availableZoomLevels(for screen: NSScreen? = nil) -> [Double] {
        let area = (screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame.size ?? NSSize(width: 1440, height: 900)
        return InterfaceZoom.available(in: area, base: Self.minWindowSize)
    }

    func stepZoom(_ step: Int, screen: NSScreen? = nil) {
        let allowed = availableZoomLevels(for: screen)
        let next = InterfaceZoom.next(from: appliedZoom, step: step, in: allowed)
        if abs(next - settings.interfaceZoom) > 0.001 {
            settings.interfaceZoom = next
        }
    }

    var isDarkResolved: Bool {
        switch settings.themeMode {
        case .dark:  return true
        case .light: return false
        case .auto:
            let name = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
            return name != .aqua
        }
    }

    var totalSavedBytes: Int64 {
        history.reduce(Int64(0)) { acc, r in
            acc + max(0, r.inputBytes - r.outputBytes)
        }
    }

    private func setupMonitors() {
        eventMonitor.isPausedProvider = { [weak self] in self?.settings.isPaused ?? false }
        eventMonitor.excludedBundleIDsProvider = { [weak self] in self?.settings.excludedBundleIDs ?? [] }
        eventMonitor.rightClickTriggerProvider = { [weak self] in self?.settings.rightClickTrigger ?? .plainRight }
        eventMonitor.onTrigger = { [weak self] payload in
            self?.presentWheel(for: payload.urls, mediaKind: payload.mediaKind, mode: payload.mode, at: payload.screenPoint)
        }
        accessibilityGranted = eventMonitor.start()

        // Tant que l'accès complet au Mac n'est pas donné, vérifie toutes les 2 s jusqu'à activation (puis coupe le timer : 0 % CPU).
        if !accessibilityGranted {
            accessibilityPollTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if self.eventMonitor.start() {
                        self.accessibilityGranted = true
                        self.accessibilityPollTimer?.invalidate()
                        self.accessibilityPollTimer = nil
                    }
                }
            }
        }

        watchedManager.onNewFiles = { [weak self] folder, urls in
            self?.handleWatchedArrival(folder: folder, urls: urls)
        }
        watchedManager.sync(folders: settings.watchedFolders)
    }

    func refreshAccessibility() {
        accessibilityGranted = eventMonitor.start()
    }

    func presentWheel(for urls: [URL], mediaKind: MediaKind, mode: WheelMode, at point: NSPoint) {
        let dark = isDarkResolved
        wheelOverlay.show(
            at: point,
            urls: urls,
            mediaKind: mediaKind,
            mode: mode,
            settings: settings,
            isDark: dark
        ) { [weak self] petal, sub in
            guard let self else { return }
            let clickPt = NSEvent.mouseLocation
            // Sous-pétale « Couper » d'un format vidéo → ouvre la mini-fenêtre de coupe vidéo
            if sub?.extraTag == "trim", let first = urls.first {
                QuickToolPanelController.shared.open(operation: .videoTrim, url: first, extraTag: nil, at: clickPt) { [weak self] rec in
                    self?.showQuickSavedToast(rec)
                }
                return
            }
            // Détourage HD : si le modèle n'est pas installé ou si « Fenêtre » est choisi, ouvre la mini-fenêtre
            if petal.operation == .imageRemoveBg, let first = urls.first,
               (!BackgroundRemover.shared.isInstalled || sub == nil || sub?.extraTag == "panel") {
                QuickToolPanelController.shared.open(operation: .imageRemoveBg, url: first, extraTag: sub?.extraTag, at: clickPt) { [weak self] rec in
                    self?.showQuickSavedToast(rec)
                }
                return
            }
            // Autres outils visuels interactifs → mini-fenêtre flottante sous la souris
            if petal.operation.opensQuickPanel, petal.operation != .imageRemoveBg, let first = urls.first {
                QuickToolPanelController.shared.open(operation: petal.operation, url: first, extraTag: sub?.extraTag, at: clickPt) { [weak self] rec in
                    self?.showQuickSavedToast(rec)
                }
                return
            }
            self.runConversion(urls: urls, petal: petal, subPreset: sub)
        }
    }

    private func showQuickSavedToast(_ rec: ConversionRecord) {
        toastOverlay.update(
            progress: ConversionJobProgress(
                title: URL(fileURLWithPath: rec.outputPath).lastPathComponent,
                subtitle: "\(rec.targetFormat) · \(FileTypeDetector.formatBytes(rec.outputBytes))",
                fraction: 1.0,
                isDone: true,
                isError: false
            ),
            isDark: isDarkResolved,
            cornerRadius: settings.cornerRadius,
            style: settings.progressStyle
        )
    }

    func recordConversion(_ rec: ConversionRecord) {
        history.insert(rec, at: 0)
        if history.count > 200 {
            history = Array(history.prefix(200))
        }
        saveHistory()
    }

    func save() {
        saveSettings()
    }

    func presentTestWheel() {
        let pack = BuiltinPacks.all.first(where: { $0.id == settings.activePackID }) ?? BuiltinPacks.all[0]
        let mouse = NSEvent.mouseLocation
        wheelOverlay.show(
            at: mouse,
            urls: [],
            mediaKind: pack.mediaKind,
            mode: pack.mode,
            settings: settings,
            isDark: isDarkResolved
        ) { [weak self] petal, sub in
            guard let self else { return }
            let subLbl = sub.map { " · \($0.label)" } ?? ""
            self.toastOverlay.update(
                progress: ConversionJobProgress(
                    title: "\(petal.title)\(subLbl)",
                    subtitle: L.t("wheel.convertDone"),
                    fraction: 1.0,
                    isDone: true,
                    isError: false
                ),
                isDark: self.isDarkResolved,
                cornerRadius: self.settings.cornerRadius,
                style: self.settings.progressStyle
            )
        }
    }

    func runConversion(urls: [URL], petal: WheelPetal, subPreset: SubPreset?) {
        guard !urls.isEmpty else { return }
        activeConversions += 1
        let dark = isDarkResolved
        let radius = settings.cornerRadius
        let style = settings.progressStyle

        Task { [weak self] in
            let records = await ConversionEngine.shared.execute(
                urls: urls,
                petal: petal,
                subPreset: subPreset
            ) { progress in
                DispatchQueue.main.async {
                    self?.toastOverlay.update(progress: progress, isDark: dark, cornerRadius: radius, style: style, sourceURLs: urls)
                }
            }
            await MainActor.run {
                guard let self else { return }
                self.activeConversions = max(0, self.activeConversions - 1)
                if self.activeConversions == 0 { MemoryRelief.schedule() }
                if !records.isEmpty {
                    self.history.insert(contentsOf: records, at: 0)
                    if self.history.count > 200 {
                        self.history = Array(self.history.prefix(200))
                    }
                    self.saveHistory()
                }
            }
        }
    }

    private func handleWatchedArrival(folder: WatchedFolder, urls: [URL]) {
        let petal = WheelPetal(
            id: "watched",
            title: folder.targetOperation.rawValue.uppercased(),
            subtitle: "Auto",
            operation: folder.targetOperation,
            dotHex: 0x0A84FF,
            defaultRatio: 0.5,
            defaultQuality: folder.quality,
            defaultMaxWidth: nil,
            defaultBitrate: 192,
            subPresets: []
        )
        runConversion(urls: urls, petal: petal, subPreset: nil)
    }

    func clearHistory() {
        history.removeAll()
        saveHistory()
    }

    private func saveSettings() {
        if let data = try? JSONEncoder().encode(settings) {
            try? data.write(to: AppPaths.settingsURL, options: .atomic)
        }
    }

    private func saveHistory() {
        if let data = try? JSONEncoder().encode(history) {
            try? data.write(to: AppPaths.historyURL, options: .atomic)
        }
    }
}
