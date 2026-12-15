import AppKit
import SwiftUI

enum NavTab: String, CaseIterable, Identifiable {
    case wheel, packs, watched, history, exclusions, settings
    var id: String { rawValue }

    var titleKey: String { "nav.\(rawValue)" }
    var symbol: String {
        switch self {
        case .wheel:      return "circle.hexagongrid"
        case .packs:      return "sparkles"
        case .watched:    return "folder.badge.gearshape"
        case .history:    return "list.bullet.rectangle"
        case .exclusions: return "nosign"
        case .settings:   return "slider.horizontal.3"
        }
    }
    var badgeColor: Color {
        switch self {
        case .wheel:      return Color(hex: 0xE78A4E) // pêche sable
        case .packs:      return Color(hex: 0x9B97E8) // lavande pastel
        case .watched:    return Color(hex: 0x7AC7D4) // lagon pastel
        case .history:    return Color(hex: 0x85CCA2) // sauge pastel
        case .exclusions: return Color(hex: 0xE8BE74) // miel pastel
        case .settings:   return Color(hex: 0xCFA0E6) // lilas pastel
        }
    }
}

struct MainWindowView: View {
    @ObservedObject var store: AppStore
    @ObservedObject var updater = Updater.shared
    @ObservedObject var serviceManager = SystemServiceManager.shared
    @ObservedObject var remover = BackgroundRemover.shared

    @State private var previewMode: WheelMode = .convert
    @State private var previewType: MediaKind = .raw
    @State private var activePetalIndex: Int = -1
    @State private var animPreviewTrigger: Int = 0
    @State private var runningApps: [RunningAppInfo] = []

    struct RunningAppInfo: Identifiable, Hashable {
        let id: String // bundleIdentifier
        let name: String
        let icon: NSImage?
    }

    private var colors: SocleColors { SocleColors(isDark: store.isDarkResolved) }
    private var r: CGFloat { CGFloat(store.settings.cornerRadius) }

    private var activePack: WheelPack {
        BuiltinPacks.all.first(where: { $0.id == store.settings.activePackID }) ?? BuiltinPacks.all[0]
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            HStack(spacing: 8) {
                sidebar
                contentCard
            }
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(colors.bg)
        .clipped()
        .preferredColorScheme(store.isDarkResolved ? .dark : .light)
        .onAppear {
            previewMode = activePack.mode
            previewType = activePack.mediaKind
        }
        .onReceive(NotificationCenter.default.publisher(for: .mringOpenSettings)) { _ in
            store.selectedTab = .settings
        }
    }

    // MARK: - Top Bar (52 px, alignée sur l'axe des boutons de fenêtre, départ à 104 px)

    private var topBar: some View {
        HStack(spacing: 12) {
            BrandTitle(colors: colors, size: 15)
            Rectangle()
                .fill(colors.border)
                .frame(width: 1, height: 16)

            HStack(spacing: 7) {
                Circle()
                    .fill(store.accessibilityGranted ? colors.success : colors.warning)
                    .frame(width: 8, height: 8)
                Text(store.accessibilityGranted ? L.t("status.active") : L.t("status.noAccessibility"))
                    .font(Fonts.ui(12))
                    .foregroundColor(colors.textMuted)
                    .lineLimit(1)
            }

            Spacer()

            if !store.accessibilityGranted {
                Button(L.t("btn.grantAccess")) {
                    store.eventMonitor.requestAccessibilityPermission()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                        store.refreshAccessibility()
                    }
                }
                .buttonStyle(FlatPillButtonStyle(colors: colors, primary: false, radius: max(4, r * 0.55)))
            }

            Button(L.t("btn.testWheel")) {
                store.presentTestWheel()
            }
            .buttonStyle(FlatPillButtonStyle(colors: colors, primary: true, radius: max(4, r * 0.55)))
        }
        .padding(.leading, 96)
        .padding(.trailing, 18)
        .frame(height: 52)
        .background(colors.bg)
    }

    // MARK: - Sidebar (tuiles 100 % cliquables, icônes généreuses 26 px)

    private var sidebar: some View {
        VStack(spacing: 12) {
            VStack(spacing: 4) {
                ForEach(NavTab.allCases) { tab in
                    Button {
                        store.selectedTab = tab
                    } label: {
                        HStack(spacing: 11) {
                            ZStack {
                                RoundedRectangle(cornerRadius: max(4, r * 0.45), style: .continuous)
                                    .fill(tab.badgeColor)
                                    .frame(width: 26, height: 26)
                                Image(systemName: tab.symbol)
                                    .font(Fonts.ui(13, weight: .semibold))
                                    .foregroundColor(Color(hex: 0x18181B))
                            }
                            Text(L.t(tab.titleKey))
                                .font(.system(size: 13, weight: store.selectedTab == tab ? .semibold : .medium))
                                .foregroundColor(colors.text)
                                .lineLimit(1)
                            Spacer()
                            if let count = badgeCount(for: tab) {
                                Text("\(count)")
                                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                    .foregroundColor(colors.textMuted)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(colors.control))
                            }
                        }
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: max(4, r * 0.65), style: .continuous)
                                .fill(store.selectedTab == tab ? colors.selected : .clear)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            // Bloc Déclenchement
            VStack(alignment: .leading, spacing: 6) {
                Text(L.t("sec.triggers").uppercased())
                    .font(Fonts.ui(10.5, weight: .semibold))
                    .foregroundColor(colors.textMuted)
                    .padding(.horizontal, 4)

                VStack(spacing: 7) {
                    triggerRow(L.t("trig.rightClick"), badge: rightClickBadge)
                    triggerRow(L.t("trig.drag"), badge: "⇧ ⌃ ⌥")
                    triggerRow(L.t("trig.finderDouble"), badge: "2× ⇧")
                    HStack {
                        Text(L.t("trig.keepOriginal"))
                            .font(Fonts.ui(12))
                            .foregroundColor(colors.textMuted)
                        Spacer()
                        Text(L.t("trig.always"))
                            .font(Fonts.ui(10.5, weight: .semibold))
                            .foregroundColor(colors.success)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(colors.success.opacity(0.18)))
                    }
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: max(4, r * 0.8), style: .continuous)
                        .fill(colors.sunken)
                        .overlay(
                            RoundedRectangle(cornerRadius: max(4, r * 0.8), style: .continuous)
                                .strokeBorder(colors.border, lineWidth: 0.5)
                        )
                )
            }

            Spacer(minLength: 0)

            // Résumé centré (règle Socle « Encarts de résumé centrés »)
            VStack(spacing: 6) {
                Text(L.t("summary.conversions", store.history.count))
                    .font(Fonts.ui(12.5, weight: .semibold))
                    .foregroundColor(colors.text)
                    .multilineTextAlignment(.center)
                Text(L.t("summary.saved", FileTypeDetector.formatBytes(store.totalSavedBytes)))
                    .font(Fonts.ui(11.5))
                    .foregroundColor(colors.textMuted)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: max(4, r * 0.8), style: .continuous)
                    .fill(colors.sunken)
                    .overlay(
                        RoundedRectangle(cornerRadius: max(4, r * 0.8), style: .continuous)
                            .strokeBorder(colors.border, lineWidth: 0.5)
                    )
            )
        }
        .padding(10)
        .frame(width: 256)
        .frame(maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .fill(colors.surfaceRaised)
                .overlay(
                    RoundedRectangle(cornerRadius: r, style: .continuous)
                        .strokeBorder(colors.border, lineWidth: 0.5)
                )
        )
    }

    private var rightClickBadge: String {
        switch store.settings.rightClickTrigger {
        case .plainRight: return L.t("trig.plainBadge")
        case .combined:   return L.t("trig.combinedBadge")
        case .ctrlRight:  return L.t("trig.ctrlBadge")
        case .optRight:   return L.t("trig.optBadge")
        case .cmdRight:   return L.t("trig.cmdBadge")
        }
    }

    private func triggerRow(_ label: String, badge: String) -> some View {
        HStack {
            Text(label)
                .font(Fonts.ui(12))
                .foregroundColor(colors.text)
                .lineLimit(1)
            Spacer()
            Text(badge)
                .font(Fonts.ui(11, weight: .semibold))
                .foregroundColor(colors.text)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: max(3, r * 0.35), style: .continuous)
                        .fill(colors.control)
                )
        }
    }

    private func badgeCount(for tab: NavTab) -> Int? {
        switch tab {
        case .packs:      return BuiltinPacks.all.count
        case .watched:    return store.settings.watchedFolders.count
        case .history:    return store.history.count
        case .exclusions: return store.settings.excludedBundleIDs.count
        default:          return nil
        }
    }

    // MARK: - Contenu principal

    private var contentCard: some View {
        Group {
            switch store.selectedTab {
            case .wheel:      wheelStudioView
            case .packs:      packsView
            case .watched:    watchedFoldersView
            case .history:    historyView
            case .exclusions: exclusionsView
            case .settings:   settingsView
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .fill(colors.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: r, style: .continuous)
                        .strokeBorder(colors.border, lineWidth: 0.5)
                )
        )
    }

    // MARK: - Vue 1 : Roue et skins (identique à la maquette validée)

    private var wheelStudioView: some View {
        VStack(spacing: 12) {
            HStack {
                segmentedRow(
                    items: WheelMode.allCases,
                    selected: previewMode,
                    title: { L.t($0.labelKey) },
                    accentActive: true
                ) { mode in
                    previewMode = mode
                    activePetalIndex = -1
                    animPreviewTrigger += 1
                }
                Spacer()
                segmentedRow(
                    items: [MediaKind.image, .raw, .video, .audio, .pdf, .sequence],
                    selected: previewType,
                    title: { L.t($0.labelKey) },
                    accentActive: false
                ) { kind in
                    previewType = kind
                    if let matchingPack = BuiltinPacks.all.first(where: { $0.mediaKind == kind && $0.mode == .convert }) {
                        store.settings.activePackID = matchingPack.id
                    }
                    activePetalIndex = -1
                    animPreviewTrigger += 1
                }
            }

            HStack(spacing: 12) {
                // Panneau gauche : contrôles Skin / Thème / Texte + roue interactive native
                VStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 7) {
                        controlChipRow(label: L.t("ctrl.skin"), items: WheelSkin.allCases, selected: store.settings.skin, title: { L.t($0.labelKey) }) {
                            store.settings.skin = $0
                        }
                        controlChipRow(label: L.t("ctrl.palette"), items: WheelPalette.allCases, selected: store.settings.palette, title: { L.t($0.labelKey) }) {
                            store.settings.palette = $0
                        }
                        controlChipRow(label: L.t("ctrl.labels"), items: LabelLayout.allCases, selected: store.settings.labelLayout, title: { L.t($0.labelKey) }) {
                            store.settings.labelLayout = $0
                        }
                        controlChipRow(label: L.t("ctrl.anim"), items: WheelAnimation.allCases, selected: store.settings.wheelAnimation, title: { L.t($0.labelKey) }) { anim in
                            store.settings.wheelAnimation = anim
                            activePetalIndex = -1
                            animPreviewTrigger += 1
                        }
                    }

                    let currentPetals = BuiltinPacks.petals(
                        for: previewType,
                        mode: previewMode,
                        preferredPackID: store.settings.activePackID,
                        qualitySettings: store.settings.formatQuality
                    )
                    WheelPreviewRepresentable(
                        petals: currentPetals,
                        mode: previewMode,
                        skin: store.settings.skin,
                        palette: store.settings.palette,
                        labelLayout: store.settings.labelLayout,
                        wheelAnimation: store.settings.wheelAnimation,
                        animationTrigger: animPreviewTrigger,
                        isDark: store.isDarkResolved,
                        sourceBytes: previewType == .raw ? 62_000_000 : (previewType == .video ? 284_000_000 : 4_800_000),
                        activePetalIndex: $activePetalIndex
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(12)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: max(4, r * 0.85), style: .continuous)
                        .fill(colors.sunken)
                        .overlay(
                            RoundedRectangle(cornerRadius: max(4, r * 0.85), style: .continuous)
                                .strokeBorder(colors.border, lineWidth: 0.5)
                        )
                )

                // Panneau droit : Packs + Pétales actifs + Historique récent (défilement vertical si nécessaire)
                ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 10) {
                    // Packs
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(L.t("pack.title"))
                                .font(Fonts.ui(12.5, weight: .semibold))
                                .foregroundColor(colors.text)
                            Spacer()
                            Text(L.t("pack.ready", BuiltinPacks.all.count))
                                .font(Fonts.ui(10.5, weight: .semibold))
                                .foregroundColor(colors.success)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(colors.success.opacity(0.18)))
                        }
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                            ForEach(BuiltinPacks.all) { pack in
                                let isOn = pack.id == store.settings.activePackID
                                Button {
                                    store.settings.activePackID = pack.id
                                    previewMode = pack.mode
                                    previewType = pack.mediaKind == .mixed ? .image : pack.mediaKind
                                    activePetalIndex = 0
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(pack.name)
                                            .font(Fonts.ui(12, weight: .semibold))
                                            .foregroundColor(isOn ? colors.onAccent : colors.text)
                                            .lineLimit(1)
                                        Text(pack.desc)
                                            .font(Fonts.ui(10.5))
                                            .foregroundColor(isOn ? colors.onAccent.opacity(0.82) : colors.textMuted)
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 7)
                                    .background(
                                        RoundedRectangle(cornerRadius: max(4, r * 0.55), style: .continuous)
                                            .fill(isOn ? colors.accent : colors.control)
                                    )
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(11)
                    .background(cardBackground)

                    // Pétales actifs
                    let currentPetals = BuiltinPacks.petals(for: previewType, mode: previewMode, preferredPackID: store.settings.activePackID)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(L.t("petals.active", activePack.name))
                                .font(Fonts.ui(12.5, weight: .semibold))
                                .foregroundColor(colors.text)
                            Spacer()
                            Text(L.t("petals.count", currentPetals.count))
                                .font(Fonts.ui(11))
                                .foregroundColor(colors.textMuted)
                        }
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                            ForEach(Array(currentPetals.enumerated()), id: \.element.id) { idx, p in
                                Button {
                                    activePetalIndex = idx
                                } label: {
                                    HStack(spacing: 7) {
                                        Circle()
                                            .fill(Color(hex: p.dotHex))
                                            .frame(width: 8, height: 8)
                                        Text(p.title)
                                            .font(Fonts.ui(12, weight: .semibold))
                                            .foregroundColor(colors.text)
                                            .lineLimit(1)
                                        Spacer()
                                        Text(p.subtitle)
                                            .font(Fonts.ui(11))
                                            .foregroundColor(colors.textMuted)
                                            .lineLimit(1)
                                    }
                                    .padding(.horizontal, 9)
                                    .frame(maxWidth: .infinity, minHeight: 32)
                                    .background(
                                        RoundedRectangle(cornerRadius: max(4, r * 0.55), style: .continuous)
                                            .fill(idx == activePetalIndex ? colors.selected : colors.control)
                                    )
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(11)
                    .background(cardBackground)
                }
                }
                .frame(width: 344)
                .frame(maxHeight: .infinity)
            }
        }
    }

    // MARK: - Vue 2 : Packs et recettes

    private var packsView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(L.t("pack.title"))
                    .font(Fonts.ui(16, weight: .bold))
                    .foregroundColor(colors.text)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(BuiltinPacks.all) { pack in
                        let isOn = pack.id == store.settings.activePackID
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(pack.name)
                                    .font(Fonts.ui(14, weight: .bold))
                                    .foregroundColor(colors.text)
                                Spacer()
                                Text(L.t(pack.mediaKind.labelKey))
                                    .font(Fonts.ui(11, weight: .semibold))
                                    .foregroundColor(colors.accentText)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(colors.control))
                            }
                            Text(pack.desc)
                                .font(Fonts.ui(12))
                                .foregroundColor(colors.textMuted)

                            HStack(spacing: 6) {
                                ForEach(pack.petals.prefix(4)) { p in
                                    Text(p.title)
                                        .font(Fonts.ui(10.5, weight: .semibold))
                                        .foregroundColor(colors.text)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(Capsule().fill(colors.sunken))
                                }
                            }

                            Spacer(minLength: 4)
                            Button(isOn ? L.t("p.active") : L.t("btn.choose")) {
                                store.settings.activePackID = pack.id
                                previewMode = pack.mode
                                previewType = pack.mediaKind == .mixed ? .image : pack.mediaKind
                                store.selectedTab = .wheel
                            }
                            .buttonStyle(FlatPillButtonStyle(colors: colors, primary: isOn, radius: max(4, r * 0.55)))
                        }
                        .padding(14)
                        .background(cardBackground)
                    }
                }
            }
        }
    }

    // MARK: - Vue 3 : Dossiers surveillés

    private var watchedFoldersView: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L.t("watched.title"))
                    .font(Fonts.ui(16, weight: .bold))
                    .foregroundColor(colors.text)
                Spacer()
                Button(L.t("btn.addFolder")) {
                    pickWatchedFolder()
                }
                .buttonStyle(FlatPillButtonStyle(colors: colors, primary: true, radius: max(4, r * 0.55)))
            }

            if store.settings.watchedFolders.isEmpty {
                Text(L.t("watched.empty"))
                    .font(Fonts.ui(13))
                    .foregroundColor(colors.textMuted)
                    .padding(20)
                    .frame(maxWidth: .infinity)
                    .background(cardBackground)
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach($store.settings.watchedFolders) { $folder in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(URL(fileURLWithPath: folder.path).lastPathComponent)
                                        .font(Fonts.ui(13, weight: .semibold))
                                        .foregroundColor(colors.text)
                                        .lineLimit(1)
                                    Text("\(folder.path) · \(L.t(folder.sourceKind.labelKey)) → \(folder.targetOperation.rawValue)")
                                        .font(Fonts.ui(11.5))
                                        .foregroundColor(colors.textMuted)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Toggle("", isOn: $folder.enabled).labelsHidden()
                                Button {
                                    store.settings.watchedFolders.removeAll { $0.id == folder.id }
                                } label: {
                                    Image(systemName: "trash")
                                        .foregroundColor(colors.danger)
                                        .frame(width: 28, height: 28)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(12)
                            .background(cardBackground)
                        }
                    }
                }
            }
            Spacer()
        }
    }

    // MARK: - Vue 4 : Historique

    private var historyView: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L.t("history.recent"))
                    .font(Fonts.ui(16, weight: .bold))
                    .foregroundColor(colors.text)
                Spacer()
                if !store.history.isEmpty {
                    Button(L.t("btn.clearHistory")) {
                        store.clearHistory()
                    }
                    .buttonStyle(FlatPillButtonStyle(colors: colors, primary: false, radius: max(4, r * 0.55)))
                }
            }

            if store.history.isEmpty {
                Text(L.t("history.empty"))
                    .font(Fonts.ui(13))
                    .foregroundColor(colors.textMuted)
                    .padding(20)
                    .frame(maxWidth: .infinity)
                    .background(cardBackground)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(store.history) { rec in
                            historyRow(rec)
                        }
                    }
                }
            }
            Spacer()
        }
    }

    // MARK: - Vue 5 : Applications exclues

    private var exclusionsView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L.t("exclusions.title"))
                            .font(Fonts.ui(16, weight: .bold))
                            .foregroundColor(colors.text)
                        Text(L.t("exclusions.desc"))
                            .font(Fonts.ui(12))
                            .foregroundColor(colors.textMuted)
                    }
                    Spacer()
                    Button(L.t("btn.addExclusion")) {
                        pickExcludedApp()
                    }
                    .buttonStyle(FlatPillButtonStyle(colors: colors, primary: true, radius: max(4, r * 0.55)))
                }

                // Liste des applis exclues
                VStack(spacing: 6) {
                    ForEach(store.settings.excludedBundleIDs, id: \.self) { bid in
                        HStack(spacing: 10) {
                            if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: appURL.path))
                                    .resizable()
                                    .frame(width: 22, height: 22)
                            }
                            Text(bid)
                                .font(.system(size: 12.5, design: .monospaced))
                                .foregroundColor(colors.text)
                                .lineLimit(1)
                            Spacer()
                            Button {
                                store.settings.excludedBundleIDs.removeAll { $0 == bid }
                            } label: {
                                Image(systemName: "xmark")
                                    .foregroundColor(colors.textMuted)
                                    .frame(width: 28, height: 28)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(cardBackground)
                    }
                }

                // Applications actuellement ouvertes en mémoire
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(L.t("exclusions.running"))
                            .font(Fonts.ui(13.5, weight: .bold))
                            .foregroundColor(colors.text)
                        Spacer()
                        Button(L.t("exclusions.refresh")) {
                            refreshRunningApps()
                        }
                        .buttonStyle(FlatPillButtonStyle(colors: colors, primary: false, radius: max(4, r * 0.55)))
                    }

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(runningApps) { app in
                            let alreadyExcluded = store.settings.excludedBundleIDs.contains(app.id)
                            HStack(spacing: 10) {
                                if let icon = app.icon {
                                    Image(nsImage: icon)
                                        .resizable()
                                        .frame(width: 26, height: 26)
                                }
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(app.name)
                                        .font(Fonts.ui(12.5, weight: .semibold))
                                        .foregroundColor(colors.text)
                                        .lineLimit(1)
                                    Text(app.id)
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundColor(colors.textMuted)
                                        .lineLimit(1)
                                }
                                .layoutPriority(1)
                                Spacer(minLength: 4)
                                Button(alreadyExcluded ? L.t("exclusions.excluded") : L.t("exclusions.exclude")) {
                                    if alreadyExcluded {
                                        store.settings.excludedBundleIDs.removeAll { $0 == app.id }
                                    } else {
                                        store.settings.excludedBundleIDs.append(app.id)
                                    }
                                }
                                .buttonStyle(FlatPillButtonStyle(colors: colors, primary: !alreadyExcluded, radius: max(4, r * 0.55)))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(cardBackground)
                        }
                    }
                }
                .padding(.top, 6)
            }
        }
        .onAppear {
            refreshRunningApps()
        }
    }

    private func refreshRunningApps() {
        let myBundleID = Bundle.main.bundleIdentifier ?? "fr.stephan.mring"
        var seen = Set<String>()
        runningApps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app -> RunningAppInfo? in
                guard let bid = app.bundleIdentifier,
                      bid != myBundleID,
                      bid != "com.apple.finder",
                      seen.insert(bid).inserted else { return nil }
                return RunningAppInfo(id: bid, name: app.localizedName ?? bid, icon: app.icon)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: - Vue 6 : Réglages + Mise à jour

    private var settingsView: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 12) {
                Text(L.t("nav.settings"))
                    .font(Fonts.ui(16, weight: .bold))
                    .foregroundColor(colors.text)

                HStack(alignment: .top, spacing: 12) {
                    // Colonne gauche : Apparence, Comportement, Service système, Moteurs
                    VStack(alignment: .leading, spacing: 12) {
                        // Apparence
                        VStack(alignment: .leading, spacing: 10) {
                            Text(L.t("settings.appearance"))
                                .font(Fonts.ui(12.5, weight: .semibold))
                                .foregroundColor(colors.textMuted)

                            HStack {
                                Text(L.t("settings.theme"))
                                    .font(Fonts.ui(12.5))
                                    .foregroundColor(colors.text)
                                Spacer()
                                segmentedRow(
                                    items: AppThemeMode.allCases,
                                    selected: store.settings.themeMode,
                                    title: { L.t("settings.theme.\($0.rawValue)") },
                                    accentActive: true
                                ) {
                                    store.settings.themeMode = $0
                                }
                            }

                            Divider().overlay(colors.border.opacity(0.5))

                            HStack {
                                Text(L.t("look.legible"))
                                    .font(Fonts.ui(12.5))
                                    .foregroundColor(colors.text)
                                Spacer()
                                Toggle("", isOn: $store.settings.legibleFont)
                                    .labelsHidden()
                                    .toggleStyle(.switch)
                                    .tint(colors.accent)
                            }

                            Divider().overlay(colors.border.opacity(0.5))

                            VStack(alignment: .leading, spacing: 6) {
                                Text(L.t("look.size"))
                                    .font(Fonts.ui(12.5))
                                    .foregroundColor(colors.text)
                                let allowed = store.availableZoomLevels()
                                HStack(spacing: 2) {
                                    ForEach(InterfaceZoom.levels, id: \.self) { level in
                                        let fits = allowed.contains(where: { abs($0 - level) < 0.001 })
                                        let isOn = abs(store.appliedZoom - level) < 0.001
                                        Button {
                                            if fits { store.settings.interfaceZoom = level }
                                        } label: {
                                            Text(InterfaceZoom.label(level))
                                                .font(Fonts.ui(11.5, weight: isOn ? .semibold : .medium))
                                                .foregroundColor(isOn ? colors.onAccent : (fits ? colors.textMuted : colors.textMuted.opacity(0.4)))
                                                .lineLimit(1)
                                                .fixedSize(horizontal: true, vertical: false)
                                                .padding(.horizontal, 9)
                                                .padding(.vertical, 5)
                                                .background(Capsule().fill(isOn ? colors.accent : .clear))
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(!fits)
                                        .help(fits ? "" : L.t("look.sizeTooBig"))
                                    }
                                }
                                .padding(3)
                                .background(
                                    Capsule()
                                        .fill(colors.sunken)
                                        .overlay(Capsule().strokeBorder(colors.border, lineWidth: 0.5))
                                )
                            }

                            Divider().overlay(colors.border.opacity(0.5))

                            VStack(alignment: .leading, spacing: 6) {
                                Text(L.t("settings.progressStyle"))
                                    .font(Fonts.ui(12.5))
                                    .foregroundColor(colors.text)
                                segmentedRow(
                                    items: ProgressDisplayStyle.allCases,
                                    selected: store.settings.progressStyle,
                                    title: { L.t($0.labelKey) },
                                    accentActive: true
                                ) {
                                    store.settings.progressStyle = $0
                                }
                            }

                            Divider().overlay(colors.border.opacity(0.5))

                            HStack {
                                Text(L.t("settings.radius"))
                                    .font(Fonts.ui(12.5))
                                    .foregroundColor(colors.text)
                                Spacer()
                                Slider(value: $store.settings.cornerRadius, in: 0...24, step: 1)
                                    .frame(width: 140)
                                    .tint(colors.accent)
                                Text("\(Int(store.settings.cornerRadius)) px")
                                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                    .foregroundColor(colors.accentText)
                                    .frame(width: 40, alignment: .trailing)
                            }
                        }
                        .padding(14)
                        .background(cardBackground)

                        // Comportement & déclenchement
                        VStack(alignment: .leading, spacing: 10) {
                            Text(L.t("settings.behavior"))
                                .font(Fonts.ui(12.5, weight: .semibold))
                                .foregroundColor(colors.textMuted)

                            VStack(alignment: .leading, spacing: 6) {
                                Text(L.t("settings.triggerMode"))
                                    .font(Fonts.ui(12.5))
                                    .foregroundColor(colors.text)
                                Picker("", selection: $store.settings.rightClickTrigger) {
                                    ForEach(RightClickTrigger.allCases) { trig in
                                        Text(L.t(trig.labelKey)).tag(trig)
                                    }
                                }
                                .labelsHidden()
                                .frame(maxWidth: .infinity)
                            }

                            Divider().overlay(colors.border.opacity(0.5))

                            HStack {
                                Text(L.t("settings.presence"))
                                    .font(Fonts.ui(12.5))
                                    .foregroundColor(colors.text)
                                Spacer()
                                segmentedRow(
                                    items: PresenceMode.allCases,
                                    selected: store.settings.presenceMode,
                                    title: { L.t($0.labelKey) },
                                    accentActive: true
                                ) {
                                    store.settings.presenceMode = $0
                                }
                            }
                        }
                        .padding(14)
                        .background(cardBackground)

                        // Service système
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(L.t("settings.systemService"))
                                    .font(Fonts.ui(12.5, weight: .semibold))
                                    .foregroundColor(colors.textMuted)
                                Spacer()
                                Text(serviceManager.isEnabled ? L.t("settings.serviceActive") : L.t("settings.serviceInactive"))
                                    .font(Fonts.ui(11, weight: .semibold))
                                    .foregroundColor(serviceManager.isEnabled ? colors.success : colors.textMuted)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill((serviceManager.isEnabled ? colors.success : colors.control).opacity(0.22)))
                            }

                            HStack {
                                Text(L.t("settings.loginService"))
                                    .font(Fonts.ui(12.5))
                                    .foregroundColor(colors.text)
                                Spacer()
                                Toggle("", isOn: Binding(
                                    get: { serviceManager.isEnabled },
                                    set: { serviceManager.setEnabled($0) }
                                ))
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .tint(colors.accent)
                            }

                            HStack {
                                if !serviceManager.statusDetail.isEmpty {
                                    Text(serviceManager.statusDetail)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(colors.textMuted)
                                }
                                Spacer()
                                Button(L.t("settings.refreshFinderService")) {
                                    serviceManager.refreshFinderServices()
                                }
                                .buttonStyle(FlatPillButtonStyle(colors: colors, primary: false, radius: max(4, r * 0.55)))
                            }
                        }
                        .padding(14)
                        .background(cardBackground)

                        // Moteurs locaux détectés
                        VStack(alignment: .leading, spacing: 8) {
                            Text(L.t("settings.engines"))
                                .font(Fonts.ui(12.5, weight: .semibold))
                                .foregroundColor(colors.textMuted)

                            engineRow(L.t("settings.ffmpeg"), available: ConversionEngine.ffmpegURL != nil)
                            engineRow(L.t("settings.dng"), available: ConversionEngine.dngConverterURL != nil)
                        }
                        .padding(14)
                        .background(cardBackground)
                    }
                    .frame(maxWidth: .infinity)

                    // Colonne droite : Qualité par format, Détourage HD, Mises à jour
                    VStack(alignment: .leading, spacing: 12) {
                        // Qualité par format
                        VStack(alignment: .leading, spacing: 9) {
                            Text(L.t("settings.qualityByFormat"))
                                .font(Fonts.ui(12.5, weight: .semibold))
                                .foregroundColor(colors.textMuted)

                            qualitySliderRow("JPG", value: $store.settings.formatQuality.jpgQuality, range: 40...100, unit: "%")
                            qualitySliderRow("WEBP", value: $store.settings.formatQuality.webpQuality, range: 40...100, unit: "%")
                            qualitySliderRow("AVIF", value: $store.settings.formatQuality.avifQuality, range: 30...95, unit: "%")
                            qualitySliderRow("MP4 (H.264)", value: $store.settings.formatQuality.mp4Quality, range: 35...95, unit: "%")
                            qualitySliderRow("HEVC (H.265)", value: $store.settings.formatQuality.hevcQuality, range: 35...95, unit: "%")
                            qualitySliderRow("AV1 / WEBM", value: $store.settings.formatQuality.av1Quality, range: 35...95, unit: "%")

                            Divider().overlay(colors.border.opacity(0.5))

                            bitratePickerRow("MP3", value: $store.settings.formatQuality.mp3Bitrate, choices: [128, 192, 256, 320])
                            bitratePickerRow("M4A (AAC)", value: $store.settings.formatQuality.m4aBitrate, choices: [128, 192, 256, 320])
                            bitratePickerRow("OPUS", value: $store.settings.formatQuality.opusBitrate, choices: [64, 96, 128, 192])
                        }
                        .padding(14)
                        .background(cardBackground)

                        // Détourage HD CoreML (RMBG-1.4)
                        VStack(alignment: .leading, spacing: 10) {
                            Text(L.t("settings.rmbgTitle"))
                                .font(Fonts.ui(12.5, weight: .semibold))
                                .foregroundColor(colors.textMuted)

                            Text(L.t("settings.rmbgDesc"))
                                .font(Fonts.ui(11.5))
                                .foregroundColor(colors.textMuted)

                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(L.t("rmbg.folder"))
                                        .font(Fonts.ui(12))
                                        .foregroundColor(colors.text)
                                    Spacer()
                                    Text(remover.activeLocationDisplay)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(colors.textMuted)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                HStack(spacing: 6) {
                                    Button(L.t("btn.choose")) {
                                        let panel = NSOpenPanel()
                                        panel.canChooseDirectories = true
                                        panel.canChooseFiles = false
                                        panel.canCreateDirectories = true
                                        if panel.runModal() == .OK, let u = panel.url {
                                            store.settings.modelsFolderPath = u.path
                                        }
                                    }
                                    .buttonStyle(FlatPillButtonStyle(colors: colors, primary: false, radius: max(4, r * 0.55)))
                                    Button(L.t("rmbg.openFolder")) {
                                        let dir = remover.detectedModelURL?.deletingLastPathComponent() ?? remover.modelsDirectory
                                        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                                        NSWorkspace.shared.open(dir)
                                    }
                                    .buttonStyle(FlatPillButtonStyle(colors: colors, primary: false, radius: max(4, r * 0.55)))
                                    Button(L.t("rmbg.detect")) {
                                        remover.refreshState()
                                    }
                                    .buttonStyle(FlatPillButtonStyle(colors: colors, primary: false, radius: max(4, r * 0.55)))
                                    Spacer()
                                }
                            }

                            Divider().overlay(colors.border.opacity(0.5))

                            HStack {
                                switch remover.state {
                                case .ready:
                                    Text("\(L.t("settings.available")) · \(remover.installedSizeText)")
                                        .font(Fonts.ui(12, weight: .semibold))
                                        .foregroundColor(colors.success)
                                    Spacer()
                                    Button(L.t("rmbg.removeBtn")) {
                                        remover.removeInstalledModel()
                                    }
                                    .buttonStyle(FlatPillButtonStyle(colors: colors, primary: false, radius: max(4, r * 0.55)))
                                case .downloading(let p):
                                    ProgressView(value: p)
                                        .tint(colors.accent)
                                    Text("\(Int(p * 100)) %")
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundColor(colors.textMuted)
                                case .compiling:
                                    ProgressView().controlSize(.small)
                                    Text(L.t("rmbg.compiling"))
                                        .font(Fonts.ui(12))
                                        .foregroundColor(colors.textMuted)
                                    Spacer()
                                case .notInstalled, .failed:
                                    if case .failed(let msg) = remover.state {
                                        Text(msg)
                                            .font(Fonts.ui(11.5))
                                            .foregroundColor(colors.danger)
                                            .lineLimit(1)
                                    } else {
                                        Text(L.t("rmbg.notInstalled"))
                                            .font(Fonts.ui(12))
                                            .foregroundColor(colors.textMuted)
                                    }
                                    Spacer()
                                    Button(L.t("rmbg.downloadBtn")) {
                                        Task { try? await remover.downloadAndCompileModel() }
                                    }
                                    .buttonStyle(FlatPillButtonStyle(colors: colors, primary: true, radius: max(4, r * 0.55)))
                                }
                            }
                        }
                        .padding(14)
                        .background(cardBackground)

                        // Mises à jour automatiques
                        VStack(alignment: .leading, spacing: 10) {
                            Text(L.t("upd.title"))
                                .font(Fonts.ui(12.5, weight: .semibold))
                                .foregroundColor(colors.textMuted)

                            HStack {
                                Text(L.t("upd.auto"))
                                    .font(Fonts.ui(12.5))
                                    .foregroundColor(colors.text)
                                Spacer()
                                Toggle("", isOn: $store.settings.autoUpdate)
                                    .labelsHidden()
                                    .toggleStyle(.switch)
                                    .tint(colors.accent)
                            }

                            HStack {
                                Text(updaterStatusText)
                                    .font(Fonts.ui(12))
                                    .foregroundColor(colors.textMuted)
                                Spacer()
                                if case .available = updater.state {
                                    Button(L.t("upd.install")) {
                                        Task { await updater.install() }
                                    }
                                    .buttonStyle(FlatPillButtonStyle(colors: colors, primary: true, radius: max(4, r * 0.55)))
                                } else {
                                    Button(L.t("upd.check")) {
                                        Task { await updater.check() }
                                    }
                                    .buttonStyle(FlatPillButtonStyle(colors: colors, primary: false, radius: max(4, r * 0.55)))
                                }
                            }
                        }
                        .padding(14)
                        .background(cardBackground)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private var updaterStatusText: String {
        switch updater.state {
        case .idle:               return "v\(updater.currentVersion)"
        case .checking:           return L.t("upd.checking")
        case .upToDate:           return L.t("upd.upToDate")
        case .available(let v):   return L.t("upd.available", v)
        case .downloading:        return L.t("upd.downloading")
        case .failed(let msg):    return msg
        }
    }

    private func qualitySliderRow(_ label: String, value: Binding<Int>, range: ClosedRange<Int>, unit: String) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(Fonts.ui(12.5, weight: .medium))
                .foregroundColor(colors.text)
                .frame(width: 96, alignment: .leading)
            Slider(
                value: Binding(get: { Double(value.wrappedValue) }, set: { value.wrappedValue = Int($0.rounded()) }),
                in: Double(range.lowerBound)...Double(range.upperBound),
                step: 1
            )
            .tint(colors.accent)
            Text("\(value.wrappedValue) \(unit)")
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundColor(colors.textMuted)
                .frame(width: 48, alignment: .trailing)
        }
    }

    private func bitratePickerRow(_ label: String, value: Binding<Int>, choices: [Int]) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(Fonts.ui(12.5, weight: .medium))
                .foregroundColor(colors.text)
                .frame(width: 96, alignment: .leading)
            Spacer()
            segmentedRow(
                items: choices,
                selected: value.wrappedValue,
                title: { "\($0)k" },
                accentActive: true
            ) { value.wrappedValue = $0 }
        }
    }

    private func engineRow(_ name: String, available: Bool) -> some View {
        HStack {
            Text(name)
                .font(Fonts.ui(13))
                .foregroundColor(colors.text)
            Spacer()
            Text(available ? L.t("settings.available") : L.t("settings.missing"))
                .font(Fonts.ui(11, weight: .semibold))
                .foregroundColor(available ? colors.success : colors.warning)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill((available ? colors.success : colors.warning).opacity(0.18)))
        }
    }

    // MARK: - Helpers UI

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: max(4, r * 0.85), style: .continuous)
            .fill(colors.surfaceRaised)
            .overlay(
                RoundedRectangle(cornerRadius: max(4, r * 0.85), style: .continuous)
                    .strokeBorder(colors.border, lineWidth: 0.5)
            )
    }

    private func historyRow(_ rec: ConversionRecord) -> some View {
        let pct = rec.inputBytes > 0 ? Int(((Double(rec.outputBytes - rec.inputBytes) / Double(rec.inputBytes)) * 100.0).rounded()) : 0
        return Button {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: rec.outputPath)])
        } label: {
            HStack(spacing: 8) {
                Text(rec.sourceName)
                    .font(Fonts.ui(12, weight: .medium))
                    .foregroundColor(colors.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("→ \(rec.targetFormat)")
                    .font(Fonts.ui(11.5, weight: .semibold))
                    .foregroundColor(colors.accentText)
                    .fixedSize()
                Spacer(minLength: 6)
                Text("\(FileTypeDetector.formatBytes(rec.inputBytes)) → \(FileTypeDetector.formatBytes(rec.outputBytes))")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundColor(colors.textMuted)
                    .fixedSize()
                if pct < 0 {
                    Text("\(pct) %")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundColor(colors.success)
                        .fixedSize()
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: max(4, r * 0.55), style: .continuous)
                    .fill(colors.sunken)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func segmentedRow<T: Hashable>(
        items: [T],
        selected: T,
        title: @escaping (T) -> String,
        accentActive: Bool,
        onPick: @escaping (T) -> Void
    ) -> some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.self) { item in
                let isOn = item == selected
                Button {
                    onPick(item)
                } label: {
                    Text(title(item))
                        .font(Fonts.ui(12, weight: isOn ? .semibold : .medium))
                        .foregroundColor(isOn ? (accentActive ? colors.onAccent : colors.text) : colors.textMuted)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule().fill(isOn ? (accentActive ? colors.accent : colors.controlHover) : .clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            Capsule()
                .fill(colors.sunken)
                .overlay(Capsule().strokeBorder(colors.border, lineWidth: 0.5))
        )
    }

    private func controlChipRow<T: Hashable>(
        label: String,
        items: [T],
        selected: T,
        title: @escaping (T) -> String,
        onPick: @escaping (T) -> Void
    ) -> some View {
        HStack(spacing: 6) {
            Text(label.uppercased())
                .font(Fonts.ui(10, weight: .semibold))
                .foregroundColor(colors.textMuted)
                .frame(width: 44, alignment: .leading)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(items, id: \.self) { item in
                        let isOn = item == selected
                        Button {
                            onPick(item)
                        } label: {
                            Text(title(item))
                                .font(Fonts.ui(11, weight: isOn ? .semibold : .medium))
                                .foregroundColor(isOn ? colors.onAccent : colors.textMuted)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule()
                                        .fill(isOn ? colors.accent : colors.surfaceRaised)
                                        .overlay(Capsule().strokeBorder(isOn ? .clear : colors.border, lineWidth: 0.5))
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func pickWatchedFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            let wf = WatchedFolder(id: UUID(), path: url.path, sourceKind: .image, targetOperation: .imageJPG, quality: 0.85, enabled: true)
            store.settings.watchedFolders.append(wf)
        }
    }

    private func pickExcludedApp() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        if panel.runModal() == .OK, let url = panel.url,
           let bundle = Bundle(url: url),
           let bid = bundle.bundleIdentifier,
           !store.settings.excludedBundleIDs.contains(bid) {
            store.settings.excludedBundleIDs.append(bid)
        }
    }
}

struct FlatPillButtonStyle: ButtonStyle {
    let colors: SocleColors
    let primary: Bool
    let radius: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: primary ? .semibold : .medium))
            .foregroundColor(primary ? colors.onAccent : colors.text)
            .padding(.horizontal, 13)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(primary ? colors.accent : colors.control)
                    .opacity(configuration.isPressed ? 0.84 : 1.0)
            )
            .contentShape(Rectangle())
    }
}
