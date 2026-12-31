import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

extension NSStatusItem {
    /// Règle Socle « Menu de la barre de menus (plusieurs écrans) » :
    /// Ne jamais assigner `statusItem.menu` ; calculer la position sur l'écran réel de l'icône ou sous le curseur.
    func socleShow(_ menu: NSMenu) {
        let mouse = NSEvent.mouseLocation
        var anchor = mouse
        if let btn = button, let win = btn.window {
            let rect = win.convertToScreen(btn.frame)
            if hypot(rect.midX - mouse.x, rect.midY - mouse.y) < 1000 {
                anchor = NSPoint(x: rect.minX, y: rect.minY - 4)
            }
        }
        menu.popUp(positioning: nil, at: anchor, in: nil)
    }
}

extension NSWindow {
    /// Règle Socle « Lancement centré, sans exception » : centre la fenêtre sur l'écran du pointeur.
    func socleCenter() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main ?? NSScreen.screens[0]
        let vf = screen.visibleFrame
        setFrameOrigin(NSPoint(x: vf.midX - frame.width / 2, y: vf.midY - frame.height / 2))
    }
}

@MainActor
private struct ZoomedRootView: View {
    @ObservedObject var store: AppStore

    var body: some View {
        ZoomedContent(zoom: CGFloat(store.appliedZoom)) {
            MainWindowView(store: store)
                .id("mring-\(store.settings.legibleFont)")
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem?
    private var mainWindow: ZoomableWindow?
    private var updateTimer: Timer?
    private var zoomKeyMonitor: Any?

    /// Lancé par l'ouverture de session (élément d'ouverture) : même régime que --silent, rien ne s'affiche.
    private var launchedAtLogin = false

    private var isSilentLaunch: Bool {
        ProcessInfo.processInfo.arguments.contains("--silent") || launchedAtLogin
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        if let ev = NSAppleEventManager.shared().currentAppleEvent, ev.eventID == kAEOpenApplication,
           ev.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem {
            launchedAtLogin = true
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = ProcessInfo.processInfo.arguments
        if let rmIdx = args.firstIndex(of: "--test-rmbg"), rmIdx + 2 < args.count {
            let inPath = args[rmIdx + 1], outPath = args[rmIdx + 2]
            if let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: inPath) as CFURL, nil),
               let cg = CGImageSourceCreateImageAtIndex(src, 0, nil),
               let out = try? BackgroundRemover.shared.removeBackground(from: cg, backdrop: .black, edgeFeather: 0.0),
               let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: outPath) as CFURL, UTType.png.identifier as CFString, 1, nil) {
                CGImageDestinationAddImage(dest, out, nil)
                CGImageDestinationFinalize(dest)
            }
            NSApp.terminate(nil)
            return
        }
        // Essai mémoire : conversions d'image réelles sur une copie, mesure avant / après / après MemoryRelief.
        if let i = args.firstIndex(of: "--test-relief"), i + 1 < args.count {
            let src = URL(fileURLWithPath: args[i + 1])
            Task { @MainActor in
                let fm = FileManager.default
                let dir = fm.temporaryDirectory.appendingPathComponent("mring-relief-\(UUID().uuidString)")
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let copy = dir.appendingPathComponent(src.lastPathComponent)
                try? fm.copyItem(at: src, to: copy)
                func footprint() -> String {
                    var info = task_vm_info_data_t()
                    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
                    _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
                    return "\(info.phys_footprint / 1_048_576) Mo"
                }
                print("avant :", footprint())
                let wanted: Set<ActionOperation> = [.imageJPG, .imagePNG, .imageHEIC, .imageTIFF16, .resizeImage]
                let settings = AppStore.shared.settings
                let petals = BuiltinPacks.petals(for: .image, mode: .convert, preferredPackID: settings.activePackID, qualitySettings: settings.formatQuality)
                    .filter { wanted.contains($0.operation) }
                for petal in petals { _ = await ConversionEngine.shared.execute(urls: [copy], petal: petal, subPreset: nil) { _ in } }
                print("après \(petals.count) conversions :", footprint())
                ConversionEngine.shared.releaseCaches()
                BackgroundRemover.shared.releaseModel()
                malloc_zone_pressure_relief(nil, 0)
                print("après libération :", footprint())
                try? fm.removeItem(at: dir)
                exit(0)
            }
            return
        }
        if let capIdx = args.firstIndex(of: "--capture"), capIdx + 1 < args.count {
            let outPath = args[capIdx + 1]
            let isLight = args.contains("light") || args.contains("clair")
            renderOffscreenCapture(to: outPath, isLight: isLight)
            NSApp.terminate(nil)
            return
        }

        SystemAccess.setUp(lang: { AppLang.current.rawValue }, why: [L.t("access.why")],
                           font: { Fonts.ui($0 * WindowChrome.scale, weight: $1) }, textScale: { WindowChrome.scale })
        let store = AppStore.shared
        NSApp.servicesProvider = self
        setupMainMenu()
        // La fenêtre principale et ses vues SwiftUI ne sont construites qu'à la première ouverture (lancement discret :
        // mRING ne garde en mémoire que la surveillance du clic droit et la roue).
        if !isSilentLaunch { setupMainWindow() }
        applyPresence(store.settings.presenceMode)

        NotificationCenter.default.addObserver(forName: .mringPresenceChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.applyPresence(AppStore.shared.settings.presenceMode)
            }
        }
        NotificationCenter.default.addObserver(forName: .mringZoomChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.applyInterfaceZoom()
            }
        }
        zoomKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] ev in
            guard let self, let win = self.mainWindow, win.isKeyWindow,
                  let step = InterfaceZoom.shortcut(ev) else {
                return ev
            }
            AppStore.shared.stepZoom(step, screen: win.screen)
            return nil
        }
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("fr.stephan.toolkit.presence"),
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let info = note.userInfo,
                  (info["appid"] as? String)?.lowercased() == "mring",
                  let visible = info["visible"] as? Bool else { return }
            Task { @MainActor [weak self] in
                AppStore.shared.settings.presenceMode = visible ? .both : .dockOnly
                self?.applyPresence(AppStore.shared.settings.presenceMode)
            }
        }

        if !isSilentLaunch {
            showMainWindow()
        }

        // Vérification quotidienne silencieuse des mises à jour
        updateTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in
            Task { @MainActor in
                Updater.shared.tick(busy: AppStore.shared.activeConversions > 0)
            }
        }
        Updater.shared.tick(busy: false)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return true
    }

    // MARK: - Service macOS (Clic droit Finder → Services → Ouvrir dans mRING)

    @objc func openInMRing(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        guard let urls = pboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
              !urls.isEmpty else {
            return
        }
        let kind = FileTypeDetector.convertibleKind(for: urls) ?? .mixed
        let mode: WheelMode = (kind == .mixed) ? .actions : .convert
        AppStore.shared.presentWheel(for: urls, mediaKind: kind, mode: mode, at: NSEvent.mouseLocation)
    }

    // MARK: - Présence (Barre de menus / Dock / Les deux)

    func applyPresence(_ mode: PresenceMode) {
        let wasVisible = mainWindow?.isVisible == true
        let showDock = (mode == .dockOnly || mode == .both)
        let showMenuBar = (mode == .menuBarOnly || mode == .both)

        NSApp.setActivationPolicy(showDock ? .regular : .accessory)

        if showMenuBar {
            if statusItem == nil { setupStatusItem() }
        } else if let existing = statusItem {
            NSStatusBar.system.removeStatusItem(existing)
            statusItem = nil
        }

        if wasVisible {
            mainWindow?.orderFrontRegardless()
        }
    }

    // MARK: - Barre de menus

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let btn = item.button {
            btn.image = makeStatusIcon()
            btn.target = self
            btn.action = #selector(statusItemClicked(_:))
            btn.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItem = item
    }

    private func makeStatusIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { rect in
            let center = NSPoint(x: rect.midX, y: rect.midY)
            // Silhouette radiale à 6 segments (sans carré de fond)
            NSColor.labelColor.setStroke()
            let outer = NSBezierPath(ovalIn: NSRect(x: center.x - 7, y: center.y - 7, width: 14, height: 14))
            outer.lineWidth = 2.0
            outer.stroke()
            let inner = NSBezierPath(ovalIn: NSRect(x: center.x - 2.6, y: center.y - 2.6, width: 5.2, height: 5.2))
            inner.lineWidth = 1.5
            inner.stroke()
            return true
        }
        img.isTemplate = true
        return img
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        let menu = NSMenu()
        menu.addItem(withTitle: L.t("menu.open"), action: #selector(openFromMenu), keyEquivalent: "")
        if case .available(let ver) = Updater.shared.state {
            menu.addItem(withTitle: L.t("menu.installUpdate", ver), action: #selector(checkUpdatesFromMenu), keyEquivalent: "")
        } else {
            menu.addItem(withTitle: L.t("menu.checkUpdate"), action: #selector(checkUpdatesFromMenu), keyEquivalent: "")
        }
        menu.addItem(.separator())
        let paused = AppStore.shared.settings.isPaused
        menu.addItem(withTitle: paused ? L.t("menu.resume") : L.t("menu.pause"), action: #selector(togglePause), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: L.t("menu.about"), action: #selector(openAbout), keyEquivalent: "")
        menu.addItem(withTitle: L.t("menu.quit"), action: #selector(quitApp), keyEquivalent: "q")
        for item in menu.items {
            item.target = self
        }
        statusItem?.socleShow(menu)
    }

    @objc private func openFromMenu() { showMainWindow() }
    @objc private func checkUpdatesFromMenu() {
        if case .available = Updater.shared.state {
            Task { await Updater.shared.install() }
        } else {
            showMainWindow()
            NotificationCenter.default.post(name: .mringOpenSettings, object: nil)
            Task { await Updater.shared.check() }
        }
    }
    @objc private func togglePause() { AppStore.shared.settings.isPaused.toggle() }
    @objc private func openAbout() { AboutWindow.show(isDark: AppStore.shared.isDarkResolved) }
    @objc private func quitApp() { NSApp.terminate(nil) }

    // MARK: - Menu Présentation (Zoom d'interface Socle)

    private func setupMainMenu() {
        let mainMenu = NSApp.mainMenu ?? NSMenu()
        if mainMenu.items.isEmpty {
            let appItem = NSMenuItem()
            let appMenu = NSMenu()
            appMenu.addItem(NSMenuItem(title: L.t("menu.about"), action: #selector(openAbout), keyEquivalent: ""))
            appMenu.addItem(.separator())
            let quitItem = NSMenuItem(title: L.t("menu.quit"), action: #selector(quitApp), keyEquivalent: "q")
            quitItem.target = self
            appMenu.addItem(quitItem)
            appItem.submenu = appMenu
            mainMenu.addItem(appItem)
        }
        let viewItem = NSMenuItem()
        let viewMenu = NSMenu(title: L.t("menu.view"))
        InterfaceZoom.addMenuItems(
            to: viewMenu,
            titles: (L.t("menu.zoomIn"), L.t("menu.zoomOut"), L.t("menu.zoomReset")),
            target: self,
            actions: (#selector(zoomInAction), #selector(zoomOutAction), #selector(zoomResetAction))
        )
        viewItem.submenu = viewMenu
        mainMenu.addItem(viewItem)
        NSApp.mainMenu = mainMenu
    }

    @objc private func zoomInAction() { AppStore.shared.stepZoom(1, screen: mainWindow?.screen) }
    @objc private func zoomOutAction() { AppStore.shared.stepZoom(-1, screen: mainWindow?.screen) }
    @objc private func zoomResetAction() { AppStore.shared.stepZoom(0, screen: mainWindow?.screen) }

    private func applyInterfaceZoom() {
        guard let w = mainWindow else { return }
        let area = (w.screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame.size ?? NSSize(width: 1440, height: 900)
        let target = InterfaceZoom.fitting(AppStore.shared.settings.interfaceZoom, in: area, base: AppStore.minWindowSize)
        AppStore.shared.appliedZoom = target
        InterfaceZoom.resize(w, to: CGFloat(target), base: AppStore.minWindowSize)
    }

    // MARK: - Fenêtre principale

    private func setupMainWindow() {
        let store = AppStore.shared
        let screenArea = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame.size ?? NSSize(width: 1440, height: 900)
        let zoom = InterfaceZoom.fitting(store.settings.interfaceZoom, in: screenArea, base: AppStore.minWindowSize)
        store.appliedZoom = zoom
        WindowChrome.scale = CGFloat(zoom)

        let initW = (AppStore.baseWindowSize.width * zoom).rounded()
        let initH = (AppStore.baseWindowSize.height * zoom).rounded()
        let w = ZoomableWindow(
            contentRect: NSRect(x: 0, y: 0, width: initW, height: initH),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        w.contentMinSize = NSSize(
            width: (AppStore.minWindowSize.width * zoom).rounded(),
            height: (AppStore.minWindowSize.height * zoom).rounded()
        )
        w.title = AppPaths.isDev ? "mRING (dev)" : "mRING"
        w.isReleasedWhenClosed = false
        w.backgroundColor = SocleColors(isDark: store.isDarkResolved).bgNS
        w.delegate = self
        WindowChrome.apply(w)

        w.contentViewController = NSHostingController(rootView: ZoomedRootView(store: store))
        w.socleCenter()
        DispatchQueue.main.async { WindowChrome.placeButtons(w) }
        mainWindow = w
    }

    /// Fenêtre fermée : ses vues sont libérées, elles seront reconstruites à la prochaine ouverture.
    func windowWillClose(_ notification: Notification) {
        guard let w = notification.object as? NSWindow, w === mainWindow else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, let w = self.mainWindow, !w.isVisible else { return }
            w.contentViewController = nil
            self.mainWindow = nil
        }
    }

    func windowDidResize(_ notification: Notification) {
        if let w = mainWindow { WindowChrome.placeButtons(w) }
    }
    func windowDidBecomeKey(_ notification: Notification) {
        if let w = mainWindow { WindowChrome.placeButtons(w) }
    }
    func windowDidResignKey(_ notification: Notification) {
        if let w = mainWindow { WindowChrome.placeButtons(w) }
    }
    func windowDidExitFullScreen(_ notification: Notification) {
        if let w = mainWindow { WindowChrome.placeButtons(w) }
    }

    private func showMainWindow() {
        if mainWindow == nil { setupMainWindow() }
        guard let w = mainWindow else { return }
        w.socleCenter()
        w.makeKeyAndOrderFront(nil)
        WindowChrome.placeButtons(w)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Rendu offscreen silencieux (sans voler le focus ni afficher de fenêtre) pour les captures mHUB sombre / clair.
    private func renderOffscreenCapture(to path: String, isLight: Bool) {
        NSApp.setActivationPolicy(.prohibited)
        let store = AppStore.shared
        store.settings.themeMode = isLight ? .light : .dark
        store.accessibilityGranted = true

        let size = NSSize(width: 1120, height: 700)
        let hosting = NSHostingView(rootView: MainWindowView(store: store))
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.appearance = NSAppearance(named: isLight ? .aqua : .darkAqua)
        hosting.wantsLayer = true

        let win = NSWindow(
            contentRect: NSRect(origin: NSPoint(x: -10000, y: -10000), size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        win.appearance = NSAppearance(named: isLight ? .aqua : .darkAqua)
        win.backgroundColor = SocleColors(isDark: !isLight).bgNS
        win.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        hosting.layoutSubtreeIfNeeded()

        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: path))
        }
    }
}
