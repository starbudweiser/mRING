import AppKit
import ApplicationServices
import Foundation

/// Écoute globale légère via CGEventTap (0 % CPU au repos) :
/// 1) Clic droit direct (ou avec touche configurée) sur un/des fichier(s) média dans Finder ou sur le Bureau :
///    - Média convertissable homogène (Images, RAW, Vidéo, Audio) → intercepte le clic droit et ouvre la roue adaptée.
///    - Tout autre fichier, dossier, zone vide, types mixtes ou touche ⌘ maintenue → laisse passer le menu contextuel macOS classique.
/// 2) Glisser un fichier + pression ⇧ / ⌃ / ⌥ → ouvre la roue sous le curseur.
/// 3) Double-tap ⇧ / ⌃ / ⌥ dans Finder → ouvre la roue pour la sélection courante.
final class EventMonitor {
    struct TriggerPayload {
        let urls: [URL]
        let mediaKind: MediaKind
        let mode: WheelMode
        let screenPoint: NSPoint
    }

    var onTrigger: ((TriggerPayload) -> Void)?
    var isPausedProvider: () -> Bool = { false }
    var excludedBundleIDsProvider: () -> [String] = { [] }
    var rightClickTriggerProvider: () -> RightClickTrigger = { .plainRight }

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var isLeftMouseDown = false
    private var lastModifierTap: (flag: CGEventFlags, time: TimeInterval)?

    var hasAccessibilityPermission: Bool {
        AXIsProcessTrusted()
    }

    func requestAccessibilityPermission() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
    }

    @discardableResult
    func start() -> Bool {
        guard eventTap == nil else { return true }
        guard AXIsProcessTrusted() else { return false }

        let mask: CGEventMask =
            (1 << CGEventType.rightMouseDown.rawValue) |
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.leftMouseUp.rawValue) |
            (1 << CGEventType.flagsChanged.rawValue)

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let monitor = Unmanaged<EventMonitor>.fromOpaque(userInfo).takeUnretainedValue()
                return monitor.handleEvent(type: type, event: event)
            },
            userInfo: refcon
        ) else {
            return false
        }

        eventTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    func stop() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        runLoopSource = nil
        eventTap = nil
    }

    private func isFrontmostAppExcluded() -> Bool {
        guard let bid = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else { return false }
        return excludedBundleIDsProvider().contains(bid)
    }

    private func isFinderFrontmost() -> Bool {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder"
    }

    private func handleEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        if isPausedProvider() || isFrontmostAppExcluded() {
            return Unmanaged.passUnretained(event)
        }

        switch type {
        case .leftMouseDown:
            isLeftMouseDown = true
            return Unmanaged.passUnretained(event)

        case .leftMouseUp:
            isLeftMouseDown = false
            return Unmanaged.passUnretained(event)

        case .rightMouseDown:
            return handleRightClick(event: event)

        case .flagsChanged:
            handleModifierTap(event: event)
            return Unmanaged.passUnretained(event)

        default:
            return Unmanaged.passUnretained(event)
        }
    }

    private func handleRightClick(event: CGEvent) -> Unmanaged<CGEvent>? {
        let flags = event.flags
        let trigger = rightClickTriggerProvider()
        FinderSelectionReader.log("rightMouseDown trigger=\(trigger.rawValue) loc=\(event.location)")

        let mode: WheelMode
        switch trigger {
        case .plainRight:
            // En mode Clic droit direct, ⌘ + Clic droit force le menu contextuel macOS classique
            if flags.contains(.maskCommand) {
                return Unmanaged.passUnretained(event)
            }
            if flags.contains(.maskAlternate) {
                mode = .tools
            } else {
                mode = .convert
            }

        case .combined:
            // Mode Combiné : les 3 raccourcis actifs en même temps, clic droit seul = menu macOS classique
            if flags.contains(.maskCommand) {
                mode = .actions
            } else if flags.contains(.maskAlternate) {
                mode = .tools
            } else if flags.contains(.maskControl) {
                mode = .convert
            } else {
                return Unmanaged.passUnretained(event)
            }

        case .ctrlRight:
            guard flags.contains(.maskControl) else { return Unmanaged.passUnretained(event) }
            mode = .convert

        case .optRight:
            guard flags.contains(.maskAlternate) else { return Unmanaged.passUnretained(event) }
            mode = .tools

        case .cmdRight:
            guard flags.contains(.maskCommand) else { return Unmanaged.passUnretained(event) }
            mode = .actions
        }

        // Détection instantanée (< 1 ms) via AXUIElement du/des fichier(s) Finder sous le curseur
        let urls = FinderSelectionReader.shared.finderFileURLs(atQuartzPoint: event.location)
        guard !urls.isEmpty else {
            return Unmanaged.passUnretained(event)
        }

        // En mode Actions (⌘ + Clic droit), tout fichier ou lot est accepté (.mixed si non-média).
        // Pour Convertir / Outils, seuls les formats média convertissables homogènes ouvrent la roue.
        let kind: MediaKind
        if let detected = FileTypeDetector.convertibleKind(for: urls) {
            kind = detected
        } else if mode == .actions {
            kind = .mixed
        } else {
            return Unmanaged.passUnretained(event)
        }

        let appKitPoint = NSEvent.mouseLocation
        DispatchQueue.main.async { [weak self] in
            self?.onTrigger?(TriggerPayload(urls: urls, mediaKind: kind, mode: mode, screenPoint: appKitPoint))
        }
        return nil // Consomme le clic droit uniquement quand la roue s'ouvre
    }

    private func handleModifierTap(event: CGEvent) {
        let flags = event.flags
        let relevant: CGEventFlags = flags.intersection([.maskShift, .maskControl, .maskAlternate])
        let mode: WheelMode?
        if relevant == .maskShift { mode = .convert }
        else if relevant == .maskControl { mode = .tools }
        else if relevant == .maskAlternate { mode = .actions }
        else { mode = nil }

        guard let activeMode = mode else { return }

        // Cas 1 : glisser-déposer en cours + touche
        if isLeftMouseDown {
            let dragged = FinderSelectionReader.shared.draggedFileURLs()
            if !dragged.isEmpty {
                let kind = FileTypeDetector.convertibleKind(for: dragged)
                if let kind = kind {
                    let point = NSEvent.mouseLocation
                    DispatchQueue.main.async { [weak self] in
                        self?.onTrigger?(TriggerPayload(urls: dragged, mediaKind: kind, mode: activeMode, screenPoint: point))
                    }
                } else if activeMode == .actions {
                    let point = NSEvent.mouseLocation
                    DispatchQueue.main.async { [weak self] in
                        self?.onTrigger?(TriggerPayload(urls: dragged, mediaKind: .mixed, mode: .actions, screenPoint: point))
                    }
                }
            }
            return
        }

        // Cas 2 : double-tap touche dans Finder (< 320 ms)
        let now = CFAbsoluteTimeGetCurrent()
        if let prev = lastModifierTap, prev.flag == relevant, (now - prev.time) < 0.32 {
            lastModifierTap = nil
            guard isFinderFrontmost() else { return }
            let urls = FinderSelectionReader.shared.selectedFinderURLs()
            guard !urls.isEmpty else { return }
            let kind = FileTypeDetector.convertibleKind(for: urls)
            if let kind = kind {
                let point = NSEvent.mouseLocation
                DispatchQueue.main.async { [weak self] in
                    self?.onTrigger?(TriggerPayload(urls: urls, mediaKind: kind, mode: activeMode, screenPoint: point))
                }
            } else if activeMode == .actions {
                let point = NSEvent.mouseLocation
                DispatchQueue.main.async { [weak self] in
                    self?.onTrigger?(TriggerPayload(urls: urls, mediaKind: .mixed, mode: .actions, screenPoint: point))
                }
            }
        } else {
            lastModifierTap = (relevant, now)
        }
    }
}
