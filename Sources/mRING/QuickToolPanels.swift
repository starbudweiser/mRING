import AppKit
import AVFoundation
import CoreImage
import SwiftUI
import UniformTypeIdentifiers
import Vision

/// Contrôleur des mini-fenêtres flottantes qui s'ouvrent sous la souris pour les outils visuels
/// (Détourage HD, Recadrer, Dégradé, Annoter, Lumière, Masquer visage, Couper vidéo).
@MainActor
final class QuickToolPanelController: NSObject, NSWindowDelegate {
    static let shared = QuickToolPanelController()

    private var panel: NSPanel?

    private override init() {
        super.init()
    }

    func open(
        operation: ActionOperation,
        url: URL,
        extraTag: String?,
        at screenPoint: NSPoint,
        onComplete: @escaping (ConversionRecord) -> Void
    ) {
        close()

        let size: NSSize
        switch operation {
        case .videoTrim:
            size = NSSize(width: 600, height: 470)
        case .imageAnnotate, .imageCrop, .imageGradientFrame, .imageLightAdjust, .imageMaskFace, .imageRemoveBg:
            size = NSSize(width: 560, height: 480)
        default:
            return
        }

        let screenFrame = NSScreen.screens.first(where: { $0.frame.contains(screenPoint) })?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        var x = screenPoint.x - size.width / 2
        var y = screenPoint.y - size.height / 2
        x = max(screenFrame.minX + 16, min(screenFrame.maxX - size.width - 16, x))
        y = max(screenFrame.minY + 16, min(screenFrame.maxY - size.height - 16, y))

        let p = NSPanel(
            contentRect: NSRect(x: x, y: y, width: size.width, height: size.height),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        p.titleVisibility = .hidden
        p.titlebarAppearsTransparent = true
        p.isFloatingPanel = true
        p.level = .floating
        p.isMovableByWindowBackground = true
        p.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        p.backgroundColor = .clear
        p.isOpaque = false
        p.delegate = self

        let closeAction: () -> Void = { [weak self] in
            self?.close()
        }
        let doneAction: (ConversionRecord) -> Void = { [weak self] rec in
            AppStore.shared.recordConversion(rec)
            onComplete(rec)
            self?.close()
        }

        let rootView = QuickToolRootView(
            operation: operation,
            url: url,
            extraTag: extraTag,
            onClose: closeAction,
            onSaved: doneAction
        )
        .environmentObject(AppStore.shared)
        .environmentObject(BackgroundRemover.shared)

        p.contentView = NSHostingView(rootView: rootView)
        panel = p
        p.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() {
        panel?.orderOut(nil)
        panel = nil
    }

    func windowWillClose(_ notification: Notification) {
        panel = nil
    }
}

// MARK: - Conteneur Socle Flat Round Design

private struct QuickToolRootView: View {
    @EnvironmentObject var store: AppStore
    let operation: ActionOperation
    let url: URL
    let extraTag: String?
    let onClose: () -> Void
    let onSaved: (ConversionRecord) -> Void

    private var pal: SocleColors { SocleColors(isDark: store.isDarkResolved) }

    private var titleText: String {
        switch operation {
        case .imageRemoveBg:      return L.t("tool.rmbg.title")
        case .imageCrop:          return L.t("tool.crop.title")
        case .imageGradientFrame: return L.t("tool.grad.title")
        case .imageAnnotate:      return L.t("tool.annot.title")
        case .imageLightAdjust:   return L.t("tool.light.title")
        case .imageMaskFace:      return L.t("tool.face.title")
        case .videoTrim:          return L.t("tool.trim.title")
        default:                  return "mRING"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Circle().fill(pal.brand).frame(width: 8, height: 8)
                Text(titleText)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(pal.text)
                Text(url.lastPathComponent)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(pal.textMuted)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(pal.textMuted)
                        .frame(width: 24, height: 24)
                        .background(pal.control)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(pal.surface)

            Divider().overlay(pal.border)

            Group {
                switch operation {
                case .imageRemoveBg:
                    RemoveBgToolView(url: url, extraTag: extraTag, pal: pal, onClose: onClose, onSaved: onSaved)
                case .imageCrop:
                    CropToolView(url: url, initialRatio: extraTag, pal: pal, onClose: onClose, onSaved: onSaved)
                case .imageGradientFrame:
                    GradientFrameToolView(url: url, pal: pal, onClose: onClose, onSaved: onSaved)
                case .imageAnnotate:
                    AnnotateToolView(url: url, pal: pal, onClose: onClose, onSaved: onSaved)
                case .imageLightAdjust:
                    LightAdjustToolView(url: url, pal: pal, onClose: onClose, onSaved: onSaved)
                case .imageMaskFace:
                    MaskFaceToolView(url: url, initialMode: extraTag, pal: pal, onClose: onClose, onSaved: onSaved)
                case .videoTrim:
                    VideoTrimToolView(url: url, pal: pal, onClose: onClose, onSaved: onSaved)
                default:
                    EmptyView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(pal.bg)
        }
        .background(pal.bg)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(pal.border, lineWidth: 1)
        )
        .preferredColorScheme(store.isDarkResolved ? .dark : .light)
    }
}

// MARK: - 1. Détourage HD CoreML (RMBG-1.4)

private struct RemoveBgToolView: View {
    @EnvironmentObject var remover: BackgroundRemover
    let url: URL
    let extraTag: String?
    let pal: SocleColors
    let onClose: () -> Void
    let onSaved: (ConversionRecord) -> Void

    @State private var sourceCG: CGImage?
    @State private var alphaMask: CGImage?
    @State private var previewImage: NSImage?
    @State private var backdropChoice: String = "transparent"
    @State private var edgeFeather: Double = 0.6
    @State private var isProcessing = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                CheckerboardBg()
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                if let img = previewImage {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .padding(8)
                } else if let src = sourceCG {
                    Image(nsImage: NSImage(cgImage: src, size: .zero))
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .opacity(0.45)
                        .padding(8)
                }
                if isProcessing {
                    VStack(spacing: 8) {
                        ProgressView().controlSize(.regular)
                        Text(L.t("tool.rmbg.running"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.white)
                    }
                    .padding(14)
                    .background(Color.black.opacity(0.72))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(pal.border, lineWidth: 1))

            if !remover.isInstalled {
                modelInstallBar
            } else {
                HStack(spacing: 8) {
                    ForEach([
                        ("transparent", "PNG α"),
                        ("white", L.t("p.whiteBg")),
                        ("black", L.t("tool.rmbg.black")),
                        ("gradient", L.t("p.gradient")),
                        ("mask", L.t("tool.rmbg.mask"))
                    ], id: \.0) { id, label in
                        Button(label) {
                            backdropChoice = id
                            updateComposite()
                        }
                        .buttonStyle(QuickChipStyle(active: backdropChoice == id, pal: pal))
                    }
                }

                HStack(spacing: 10) {
                    Text(L.t("tool.rmbg.feather"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(pal.textMuted)
                    Slider(value: $edgeFeather, in: 0...2.5)
                        .onChange(of: edgeFeather) { _, _ in updateComposite() }
                    Text(String(format: "%.1f px", edgeFeather))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(pal.textMuted)
                        .frame(width: 44, alignment: .trailing)
                }
            }

            if let err = errorMessage {
                Text(err).font(.system(size: 11)).foregroundColor(.red).lineLimit(2)
            }

            HStack {
                Text("CoreML · RMBG-1.4 (ANE)")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(pal.textMuted)
                Spacer()
                Button(L.t("common.cancel"), action: onClose)
                    .buttonStyle(QuickSecondaryButtonStyle(pal: pal))
                Button(L.t("tool.export")) { exportResult() }
                    .buttonStyle(QuickPrimaryButtonStyle(pal: pal))
                    .disabled(alphaMask == nil || isProcessing)
            }
        }
        .padding(14)
        .onAppear {
            if let tag = extraTag, ["transparent", "white"].contains(tag) {
                backdropChoice = tag
            }
            loadSourceAndRun()
        }
    }

    @ViewBuilder
    private var modelInstallBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L.t("rmbg.downloadPrompt"))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(pal.text)
            switch remover.state {
            case .downloading(let p):
                ProgressView(value: p)
                Text("\(L.t("rmbg.downloading")) \(Int(p * 100)) %")
                    .font(.system(size: 11)).foregroundColor(pal.textMuted)
            case .compiling:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(L.t("rmbg.compiling")).font(.system(size: 11)).foregroundColor(pal.textMuted)
                }
            default:
                Button(L.t("rmbg.downloadBtn")) {
                    errorMessage = nil
                    Task {
                        do {
                            try await remover.downloadAndCompileModel()
                            await runMatting()
                        } catch {
                            await MainActor.run { errorMessage = error.localizedDescription }
                        }
                    }
                }
                .buttonStyle(QuickPrimaryButtonStyle(pal: pal))
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(pal.surface)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func loadSourceAndRun() {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            errorMessage = L.t("wheel.error")
            return
        }
        sourceCG = cg
        if remover.isInstalled {
            Task { await runMatting() }
        }
    }

    private func runMatting() async {
        guard let cg = sourceCG else { return }
        await MainActor.run { isProcessing = true; errorMessage = nil }
        do {
            let mask = try await Task.detached(priority: .userInitiated) {
                try BackgroundRemover.shared.generateAlphaMask(for: cg)
            }.value
            await MainActor.run {
                self.alphaMask = mask
                self.isProcessing = false
                self.updateComposite()
            }
        } catch {
            await MainActor.run {
                self.isProcessing = false
                self.errorMessage = error.localizedDescription
            }
        }
    }

    private func currentBackdrop() -> RemoveBgBackdrop {
        switch backdropChoice {
        case "white":    return .white
        case "black":    return .black
        case "gradient": return .gradient(NSColor(srgbRed: 1.0, green: 0.42, blue: 0.21, alpha: 1), NSColor(srgbRed: 0.37, green: 0.36, blue: 0.90, alpha: 1))
        case "mask":     return .alphaMask
        default:         return .transparent
        }
    }

    private func updateComposite() {
        guard let cg = sourceCG, let mask = alphaMask else { return }
        if let out = try? BackgroundRemover.shared.composite(source: cg, mask: mask, backdrop: currentBackdrop(), edgeFeather: edgeFeather) {
            previewImage = NSImage(cgImage: out, size: .zero)
        }
    }

    private func exportResult() {
        guard let cg = sourceCG, let mask = alphaMask else { return }
        do {
            let out = try BackgroundRemover.shared.composite(source: cg, mask: mask, backdrop: currentBackdrop(), edgeFeather: edgeFeather)
            let rec = try ConversionEngine.shared.saveCGImage(out, near: url, suffix: "_detoure", ext: "png", utType: .png, formatLabel: "PNG α")
            onSaved(rec)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - 2. Recadrer (Crop)

private struct CropToolView: View {
    let url: URL
    let initialRatio: String?
    let pal: SocleColors
    let onClose: () -> Void
    let onSaved: (ConversionRecord) -> Void

    @State private var sourceCG: CGImage?
    @State private var cropRect = CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8) // normalisé 0...1
    @State private var ratioKey = "free"
    @State private var dragStart: CGPoint?
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 12) {
            GeometryReader { geo in
                ZStack {
                    Color.black.opacity(0.25)
                    if let cg = sourceCG {
                        let fitted = aspectFitRect(imageSize: CGSize(width: cg.width, height: cg.height), in: geo.size)
                        Image(nsImage: NSImage(cgImage: cg, size: .zero))
                            .resizable()
                            .frame(width: fitted.width, height: fitted.height)
                            .position(x: fitted.midX, y: fitted.midY)

                        let r = CGRect(
                            x: fitted.minX + cropRect.minX * fitted.width,
                            y: fitted.minY + cropRect.minY * fitted.height,
                            width: cropRect.width * fitted.width,
                            height: cropRect.height * fitted.height
                        )

                        Rectangle()
                            .stroke(pal.brand, lineWidth: 2)
                            .background(pal.brand.opacity(0.08))
                            .frame(width: max(12, r.width), height: max(12, r.height))
                            .position(x: r.midX, y: r.midY)

                        Color.clear
                            .contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 2)
                                    .onChanged { val in
                                        let s = dragStart ?? val.startLocation
                                        dragStart = s
                                        let p0 = CGPoint(
                                            x: max(0, min(1, (s.x - fitted.minX) / max(1, fitted.width))),
                                            y: max(0, min(1, (s.y - fitted.minY) / max(1, fitted.height)))
                                        )
                                        let p1 = CGPoint(
                                            x: max(0, min(1, (val.location.x - fitted.minX) / max(1, fitted.width))),
                                            y: max(0, min(1, (val.location.y - fitted.minY) / max(1, fitted.height)))
                                        )
                                        let x0 = min(p0.x, p1.x), y0 = min(p0.y, p1.y)
                                        let w = max(0.05, abs(p1.x - p0.x))
                                        var h = max(0.05, abs(p1.y - p0.y))
                                        if let targetRatio = numericRatio(for: ratioKey, image: cg) {
                                            h = min(1 - y0, w / targetRatio)
                                        }
                                        cropRect = CGRect(x: x0, y: y0, width: min(1 - x0, w), height: min(1 - y0, h))
                                    }
                                    .onEnded { _ in dragStart = nil }
                            )
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(pal.border, lineWidth: 1))

            HStack(spacing: 6) {
                ForEach([("free", L.t("p.free")), ("1:1", "1:1"), ("16:9", "16:9"), ("4:5", "4:5"), ("3:2", "3:2")], id: \.0) { id, label in
                    Button(label) {
                        ratioKey = id
                        applyRatioPreset(id)
                    }
                    .buttonStyle(QuickChipStyle(active: ratioKey == id, pal: pal))
                }
                Spacer()
                if let cg = sourceCG {
                    Text("\(Int(cropRect.width * CGFloat(cg.width))) × \(Int(cropRect.height * CGFloat(cg.height))) px")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(pal.textMuted)
                }
            }

            if let err = errorMessage {
                Text(err).font(.system(size: 11)).foregroundColor(.red)
            }

            HStack {
                Text(L.t("tool.crop.hint")).font(.system(size: 11)).foregroundColor(pal.textMuted)
                Spacer()
                Button(L.t("common.cancel"), action: onClose).buttonStyle(QuickSecondaryButtonStyle(pal: pal))
                Button(L.t("tool.export")) { exportCrop() }.buttonStyle(QuickPrimaryButtonStyle(pal: pal))
            }
        }
        .padding(14)
        .onAppear {
            if let src = CGImageSourceCreateWithURL(url as CFURL, nil) {
                sourceCG = CGImageSourceCreateImageAtIndex(src, 0, nil)
            }
            if let r = initialRatio, ["free", "1:1", "16:9", "4:5", "3:2"].contains(r) {
                ratioKey = r
                applyRatioPreset(r)
            }
        }
    }

    private func numericRatio(for key: String, image: CGImage) -> CGFloat? {
        let imgAspect = CGFloat(image.width) / max(1, CGFloat(image.height))
        switch key {
        case "1:1":  return 1.0 / imgAspect
        case "16:9": return (16.0 / 9.0) / imgAspect
        case "4:5":  return (4.0 / 5.0) / imgAspect
        case "3:2":  return (3.0 / 2.0) / imgAspect
        default:     return nil
        }
    }

    private func applyRatioPreset(_ key: String) {
        guard let cg = sourceCG else { return }
        guard let r = numericRatio(for: key, image: cg) else {
            cropRect = CGRect(x: 0.08, y: 0.08, width: 0.84, height: 0.84)
            return
        }
        var w: CGFloat = 0.84
        var h: CGFloat = w / r
        if h > 0.84 {
            h = 0.84
            w = h * r
        }
        cropRect = CGRect(x: (1 - w) / 2, y: (1 - h) / 2, width: w, height: h)
    }

    private func exportCrop() {
        guard let cg = sourceCG else { return }
        let pxRect = CGRect(
            x: round(cropRect.minX * CGFloat(cg.width)),
            y: round(cropRect.minY * CGFloat(cg.height)),
            width: max(2, round(cropRect.width * CGFloat(cg.width))),
            height: max(2, round(cropRect.height * CGFloat(cg.height)))
        )
        guard let cropped = cg.cropping(to: pxRect) else {
            errorMessage = L.t("wheel.error")
            return
        }
        do {
            let rec = try ConversionEngine.shared.saveCGImage(cropped, near: url, suffix: "_crop", ext: "png", utType: .png, formatLabel: L.t("p.crop"))
            onSaved(rec)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - 3. Cadre dégradé (marges, coins arrondis, ombre)

private struct GradientPreset: Identifiable {
    let id: String
    let c1: NSColor
    let c2: NSColor
}

private let gradientPresets: [GradientPreset] = [
    GradientPreset(id: "sunset", c1: NSColor(srgbRed: 1.0, green: 0.42, blue: 0.21, alpha: 1), c2: NSColor(srgbRed: 0.85, green: 0.19, blue: 0.48, alpha: 1)),
    GradientPreset(id: "ocean",  c1: NSColor(srgbRed: 0.04, green: 0.52, blue: 1.0, alpha: 1), c2: NSColor(srgbRed: 0.19, green: 0.82, blue: 0.78, alpha: 1)),
    GradientPreset(id: "sand",   c1: NSColor(srgbRed: 0.93, green: 0.89, blue: 0.82, alpha: 1), c2: NSColor(srgbRed: 0.76, green: 0.39, blue: 0.10, alpha: 1)),
    GradientPreset(id: "night",  c1: NSColor(srgbRed: 0.11, green: 0.12, blue: 0.18, alpha: 1), c2: NSColor(srgbRed: 0.37, green: 0.36, blue: 0.90, alpha: 1)),
    GradientPreset(id: "forest", c1: NSColor(srgbRed: 0.12, green: 0.45, blue: 0.32, alpha: 1), c2: NSColor(srgbRed: 0.19, green: 0.82, blue: 0.35, alpha: 1)),
    GradientPreset(id: "clean",  c1: NSColor(srgbRed: 0.95, green: 0.95, blue: 0.96, alpha: 1), c2: NSColor(srgbRed: 0.88, green: 0.88, blue: 0.91, alpha: 1))
]

private struct GradientFrameToolView: View {
    let url: URL
    let pal: SocleColors
    let onClose: () -> Void
    let onSaved: (ConversionRecord) -> Void

    @State private var sourceCG: CGImage?
    @State private var presetID = "sunset"
    @State private var paddingPct: Double = 10
    @State private var cornerRadius: Double = 24
    @State private var shadowStrength: Double = 0.45
    @State private var errorMessage: String?

    private var activePreset: GradientPreset {
        gradientPresets.first(where: { $0.id == presetID }) ?? gradientPresets[0]
    }

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                LinearGradient(colors: [Color(nsColor: activePreset.c1), Color(nsColor: activePreset.c2)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                if let cg = sourceCG {
                    Image(nsImage: NSImage(cgImage: cg, size: .zero))
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: CGFloat(cornerRadius * 0.45), style: .continuous))
                        .shadow(color: .black.opacity(shadowStrength), radius: 14, y: 8)
                        .padding(CGFloat(paddingPct * 2.2))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(pal.border, lineWidth: 1))

            HStack(spacing: 8) {
                ForEach(gradientPresets) { p in
                    Button {
                        presetID = p.id
                    } label: {
                        Circle()
                            .fill(LinearGradient(colors: [Color(nsColor: p.c1), Color(nsColor: p.c2)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 24, height: 24)
                            .overlay(Circle().stroke(presetID == p.id ? pal.text : Color.clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }

            VStack(spacing: 6) {
                sliderRow(L.t("tool.grad.padding"), value: $paddingPct, range: 2...24, fmt: "%.0f %%")
                sliderRow(L.t("tool.grad.radius"), value: $cornerRadius, range: 0...64, fmt: "%.0f px")
                sliderRow(L.t("tool.grad.shadow"), value: $shadowStrength, range: 0...0.8, fmt: "%.0f %%", mult: 100)
            }

            if let err = errorMessage {
                Text(err).font(.system(size: 11)).foregroundColor(.red)
            }

            HStack {
                Spacer()
                Button(L.t("common.cancel"), action: onClose).buttonStyle(QuickSecondaryButtonStyle(pal: pal))
                Button(L.t("tool.export")) { exportFramed() }.buttonStyle(QuickPrimaryButtonStyle(pal: pal))
            }
        }
        .padding(14)
        .onAppear {
            if let src = CGImageSourceCreateWithURL(url as CFURL, nil) {
                sourceCG = CGImageSourceCreateImageAtIndex(src, 0, nil)
            }
        }
    }

    private func sliderRow(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, fmt: String, mult: Double = 1) -> some View {
        HStack(spacing: 10) {
            Text(label).font(.system(size: 11, weight: .medium)).foregroundColor(pal.textMuted).frame(width: 110, alignment: .leading)
            Slider(value: value, in: range)
            Text(String(format: fmt, value.wrappedValue * mult)).font(.system(size: 11, design: .monospaced)).foregroundColor(pal.textMuted).frame(width: 48, alignment: .trailing)
        }
    }

    private func exportFramed() {
        guard let cg = sourceCG else { return }
        let iw = CGFloat(cg.width), ih = CGFloat(cg.height)
        let pad = round(max(iw, ih) * CGFloat(paddingPct / 100.0))
        let outW = Int(iw + pad * 2), outH = Int(ih + pad * 2)
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: outW, height: outH, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return
        }
        let colors = [activePreset.c1.cgColor, activePreset.c2.cgColor] as CFArray
        if let grad = CGGradient(colorsSpace: cs, colors: colors, locations: [0, 1]) {
            ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: CGFloat(outH)), end: CGPoint(x: CGFloat(outW), y: 0), options: [])
        }
        let imgRect = CGRect(x: pad, y: pad, width: iw, height: ih)
        let rad = min(CGFloat(cornerRadius) * (max(iw, ih) / 900.0), min(iw, ih) * 0.45)
        let path = CGPath(roundedRect: imgRect, cornerWidth: rad, cornerHeight: rad, transform: nil)

        if shadowStrength > 0.02 {
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -pad * 0.18), blur: pad * 0.45, color: NSColor.black.withAlphaComponent(shadowStrength).cgColor)
            ctx.addPath(path)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillPath()
            ctx.restoreGState()
        }
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        ctx.draw(cg, in: imgRect)
        ctx.restoreGState()

        guard let outCG = ctx.makeImage() else { return }
        do {
            let rec = try ConversionEngine.shared.saveCGImage(outCG, near: url, suffix: "_cadre", ext: "png", utType: .png, formatLabel: L.t("p.gradient"))
            onSaved(rec)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - 4. Annoter (Flèches, cadres, cercles)

private enum AnnotShapeKind: String, CaseIterable {
    case arrow, rect, circle
}

private struct AnnotItem: Identifiable {
    let id = UUID()
    let kind: AnnotShapeKind
    let start: CGPoint // normalisé 0...1
    let end: CGPoint   // normalisé 0...1
    let color: NSColor
    let lineWidth: CGFloat
}

private struct AnnotateToolView: View {
    let url: URL
    let pal: SocleColors
    let onClose: () -> Void
    let onSaved: (ConversionRecord) -> Void

    @State private var sourceCG: CGImage?
    @State private var kind: AnnotShapeKind = .arrow
    @State private var colorIdx = 0
    @State private var thickness: Double = 4
    @State private var items: [AnnotItem] = []
    @State private var draftItem: AnnotItem?
    @State private var errorMessage: String?

    private let colors: [NSColor] = [
        NSColor(srgbRed: 1.0, green: 0.27, blue: 0.23, alpha: 1),
        NSColor(srgbRed: 1.0, green: 0.42, blue: 0.21, alpha: 1),
        NSColor(srgbRed: 1.0, green: 0.84, blue: 0.04, alpha: 1),
        NSColor(srgbRed: 0.19, green: 0.82, blue: 0.35, alpha: 1),
        NSColor(srgbRed: 0.04, green: 0.52, blue: 1.0, alpha: 1),
        .white
    ]

    var body: some View {
        VStack(spacing: 10) {
            GeometryReader { geo in
                ZStack {
                    Color.black.opacity(0.25)
                    if let cg = sourceCG {
                        let fitted = aspectFitRect(imageSize: CGSize(width: cg.width, height: cg.height), in: geo.size)
                        Image(nsImage: NSImage(cgImage: cg, size: .zero))
                            .resizable()
                            .frame(width: fitted.width, height: fitted.height)
                            .position(x: fitted.midX, y: fitted.midY)

                        Canvas { ctx, _ in
                            let all = items + (draftItem.map { [$0] } ?? [])
                            for it in all {
                                let p0 = CGPoint(x: fitted.minX + it.start.x * fitted.width, y: fitted.minY + it.start.y * fitted.height)
                                let p1 = CGPoint(x: fitted.minX + it.end.x * fitted.width, y: fitted.minY + it.end.y * fitted.height)
                                drawAnnotationCanvas(ctx: &ctx, item: it, p0: p0, p1: p1)
                            }
                        }
                        .allowsHitTesting(false)

                        Color.clear
                            .contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 2)
                                    .onChanged { val in
                                        let p0 = CGPoint(
                                            x: max(0, min(1, (val.startLocation.x - fitted.minX) / max(1, fitted.width))),
                                            y: max(0, min(1, (val.startLocation.y - fitted.minY) / max(1, fitted.height)))
                                        )
                                        let p1 = CGPoint(
                                            x: max(0, min(1, (val.location.x - fitted.minX) / max(1, fitted.width))),
                                            y: max(0, min(1, (val.location.y - fitted.minY) / max(1, fitted.height)))
                                        )
                                        draftItem = AnnotItem(kind: kind, start: p0, end: p1, color: colors[colorIdx], lineWidth: CGFloat(thickness))
                                    }
                                    .onEnded { _ in
                                        if let d = draftItem {
                                            items.append(d)
                                            draftItem = nil
                                        }
                                    }
                            )
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(pal.border, lineWidth: 1))

            HStack(spacing: 8) {
                Button(L.t("tool.annot.arrow")) { kind = .arrow }.buttonStyle(QuickChipStyle(active: kind == .arrow, pal: pal))
                Button(L.t("tool.annot.rect")) { kind = .rect }.buttonStyle(QuickChipStyle(active: kind == .rect, pal: pal))
                Button(L.t("tool.annot.circle")) { kind = .circle }.buttonStyle(QuickChipStyle(active: kind == .circle, pal: pal))
                Spacer()
                ForEach(Array(colors.enumerated()), id: \.offset) { idx, c in
                    Button { colorIdx = idx } label: {
                        Circle().fill(Color(nsColor: c)).frame(width: 18, height: 18)
                            .overlay(Circle().stroke(colorIdx == idx ? pal.text : Color.clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack {
                Button(L.t("tool.undo")) { _ = items.popLast() }
                    .buttonStyle(QuickSecondaryButtonStyle(pal: pal))
                    .disabled(items.isEmpty)
                Button(L.t("tool.clear")) { items.removeAll() }
                    .buttonStyle(QuickSecondaryButtonStyle(pal: pal))
                    .disabled(items.isEmpty)
                Spacer()
                Button(L.t("common.cancel"), action: onClose).buttonStyle(QuickSecondaryButtonStyle(pal: pal))
                Button(L.t("tool.export")) { exportAnnotated() }.buttonStyle(QuickPrimaryButtonStyle(pal: pal))
            }
        }
        .padding(14)
        .onAppear {
            if let src = CGImageSourceCreateWithURL(url as CFURL, nil) {
                sourceCG = CGImageSourceCreateImageAtIndex(src, 0, nil)
            }
        }
    }

    private func drawAnnotationCanvas(ctx: inout GraphicsContext, item: AnnotItem, p0: CGPoint, p1: CGPoint) {
        let style = StrokeStyle(lineWidth: item.lineWidth, lineCap: .round, lineJoin: .round)
        let col = Color(nsColor: item.color)
        switch item.kind {
        case .rect:
            let r = CGRect(x: min(p0.x, p1.x), y: min(p0.y, p1.y), width: abs(p1.x - p0.x), height: abs(p1.y - p0.y))
            ctx.stroke(Path(roundedRect: r, cornerRadius: 4), with: .color(col), style: style)
        case .circle:
            let r = CGRect(x: min(p0.x, p1.x), y: min(p0.y, p1.y), width: abs(p1.x - p0.x), height: abs(p1.y - p0.y))
            ctx.stroke(Path(ellipseIn: r), with: .color(col), style: style)
        case .arrow:
            var path = Path()
            path.move(to: p0)
            path.addLine(to: p1)
            let ang = atan2(p1.y - p0.y, p1.x - p0.x)
            let headLen = max(12, item.lineWidth * 3.5)
            path.move(to: p1)
            path.addLine(to: CGPoint(x: p1.x - headLen * cos(ang - .pi / 6), y: p1.y - headLen * sin(ang - .pi / 6)))
            path.move(to: p1)
            path.addLine(to: CGPoint(x: p1.x - headLen * cos(ang + .pi / 6), y: p1.y - headLen * sin(ang + .pi / 6)))
            ctx.stroke(path, with: .color(col), style: style)
        }
    }

    private func exportAnnotated() {
        guard let cg = sourceCG else { return }
        let w = cg.width, h = cg.height
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))

        let scaleFactor = max(1.0, CGFloat(max(w, h)) / 500.0)
        for it in items {
            let p0 = CGPoint(x: it.start.x * CGFloat(w), y: (1 - it.start.y) * CGFloat(h))
            let p1 = CGPoint(x: it.end.x * CGFloat(w), y: (1 - it.end.y) * CGFloat(h))
            let lw = it.lineWidth * scaleFactor
            ctx.setStrokeColor(it.color.cgColor)
            ctx.setLineWidth(lw)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            switch it.kind {
            case .rect:
                let r = CGRect(x: min(p0.x, p1.x), y: min(p0.y, p1.y), width: abs(p1.x - p0.x), height: abs(p1.y - p0.y))
                ctx.stroke(r)
            case .circle:
                let r = CGRect(x: min(p0.x, p1.x), y: min(p0.y, p1.y), width: abs(p1.x - p0.x), height: abs(p1.y - p0.y))
                ctx.strokeEllipse(in: r)
            case .arrow:
                ctx.move(to: p0)
                ctx.addLine(to: p1)
                let ang = atan2(p1.y - p0.y, p1.x - p0.x)
                let headLen = max(14 * scaleFactor, lw * 3.5)
                ctx.move(to: p1)
                ctx.addLine(to: CGPoint(x: p1.x - headLen * cos(ang - .pi / 6), y: p1.y - headLen * sin(ang - .pi / 6)))
                ctx.move(to: p1)
                ctx.addLine(to: CGPoint(x: p1.x - headLen * cos(ang + .pi / 6), y: p1.y - headLen * sin(ang + .pi / 6)))
                ctx.strokePath()
            }
        }

        guard let outCG = ctx.makeImage() else { return }
        do {
            let rec = try ConversionEngine.shared.saveCGImage(outCG, near: url, suffix: "_annote", ext: "png", utType: .png, formatLabel: L.t("p.annotate"))
            onSaved(rec)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - 5. Retoucher la lumière (CoreImage)

private struct LightAdjustToolView: View {
    let url: URL
    let pal: SocleColors
    let onClose: () -> Void
    let onSaved: (ConversionRecord) -> Void

    @State private var sourceCI: CIImage?
    @State private var previewImage: NSImage?
    @State private var exposure: Double = 0.0
    @State private var contrast: Double = 1.0
    @State private var highlights: Double = 1.0
    @State private var shadows: Double = 0.0
    @State private var saturation: Double = 1.0
    @State private var errorMessage: String?

    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                Color.black.opacity(0.25)
                if let img = previewImage {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fit).padding(8)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(pal.border, lineWidth: 1))

            VStack(spacing: 5) {
                adjRow(L.t("tool.light.exposure"), $exposure, -2...2)
                adjRow(L.t("tool.light.contrast"), $contrast, 0.5...1.6)
                adjRow(L.t("tool.light.highlights"), $highlights, 0.3...1.2)
                adjRow(L.t("tool.light.shadows"), $shadows, -0.5...0.8)
                adjRow(L.t("tool.light.saturation"), $saturation, 0...2)
            }

            if let err = errorMessage {
                Text(err).font(.system(size: 11)).foregroundColor(.red)
            }

            HStack {
                Button(L.t("tool.reset")) {
                    exposure = 0; contrast = 1; highlights = 1; shadows = 0; saturation = 1
                    renderPreview()
                }
                .buttonStyle(QuickSecondaryButtonStyle(pal: pal))
                Spacer()
                Button(L.t("common.cancel"), action: onClose).buttonStyle(QuickSecondaryButtonStyle(pal: pal))
                Button(L.t("tool.export")) { exportAdjusted() }.buttonStyle(QuickPrimaryButtonStyle(pal: pal))
            }
        }
        .padding(14)
        .onAppear {
            sourceCI = CIImage(contentsOf: url)
            renderPreview()
        }
    }

    private func adjRow(_ label: String, _ binding: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack(spacing: 10) {
            Text(label).font(.system(size: 11, weight: .medium)).foregroundColor(pal.textMuted).frame(width: 110, alignment: .leading)
            Slider(value: binding, in: range).onChange(of: binding.wrappedValue) { _, _ in renderPreview() }
            Text(String(format: "%.2f", binding.wrappedValue)).font(.system(size: 11, design: .monospaced)).foregroundColor(pal.textMuted).frame(width: 44, alignment: .trailing)
        }
    }

    private func applyFilters(to input: CIImage) -> CIImage {
        var img = input
        if let f = CIFilter(name: "CIExposureAdjust") {
            f.setValue(img, forKey: kCIInputImageKey)
            f.setValue(exposure, forKey: kCIInputEVKey)
            img = f.outputImage ?? img
        }
        if let f = CIFilter(name: "CIColorControls") {
            f.setValue(img, forKey: kCIInputImageKey)
            f.setValue(contrast, forKey: kCIInputContrastKey)
            f.setValue(saturation, forKey: kCIInputSaturationKey)
            img = f.outputImage ?? img
        }
        if let f = CIFilter(name: "CIHighlightShadowAdjust") {
            f.setValue(img, forKey: kCIInputImageKey)
            f.setValue(highlights, forKey: "inputHighlightAmount")
            f.setValue(shadows, forKey: "inputShadowAmount")
            img = f.outputImage ?? img
        }
        return img
    }

    private func renderPreview() {
        guard let src = sourceCI else { return }
        let scale = min(1.0, 900.0 / max(1, max(src.extent.width, src.extent.height)))
        let small = src.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let out = applyFilters(to: small)
        if let cg = ciContext.createCGImage(out, from: small.extent) {
            previewImage = NSImage(cgImage: cg, size: .zero)
        }
    }

    private func exportAdjusted() {
        guard let src = sourceCI else { return }
        let out = applyFilters(to: src)
        guard let cg = ciContext.createCGImage(out, from: src.extent) else { return }
        do {
            let rec = try ConversionEngine.shared.saveCGImage(cg, near: url, suffix: "_lumiere", ext: "jpg", utType: .jpeg, quality: 0.92, formatLabel: L.t("p.light"))
            onSaved(rec)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - 6. Masquer un visage (Vision auto + zones manuelles)

private struct MaskFaceToolView: View {
    let url: URL
    let initialMode: String?
    let pal: SocleColors
    let onClose: () -> Void
    let onSaved: (ConversionRecord) -> Void

    @State private var sourceCG: CGImage?
    @State private var zones: [CGRect] = [] // normalisé top-left 0...1
    @State private var maskMode = "blur"    // blur | pixel | bar
    @State private var intensity: Double = 24
    @State private var draftRect: CGRect?
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 10) {
            GeometryReader { geo in
                ZStack {
                    Color.black.opacity(0.25)
                    if let cg = sourceCG {
                        let fitted = aspectFitRect(imageSize: CGSize(width: cg.width, height: cg.height), in: geo.size)
                        Image(nsImage: NSImage(cgImage: cg, size: .zero))
                            .resizable()
                            .frame(width: fitted.width, height: fitted.height)
                            .position(x: fitted.midX, y: fitted.midY)

                        ForEach(Array((zones + (draftRect.map { [$0] } ?? [])).enumerated()), id: \.offset) { _, z in
                            let r = CGRect(
                                x: fitted.minX + z.minX * fitted.width,
                                y: fitted.minY + z.minY * fitted.height,
                                width: z.width * fitted.width,
                                height: z.height * fitted.height
                            )
                            RoundedRectangle(cornerRadius: 6)
                                .fill(maskMode == "bar" ? Color.black.opacity(0.92) : pal.brand.opacity(0.32))
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(pal.brand, lineWidth: 2))
                                .frame(width: max(8, r.width), height: max(8, r.height))
                                .position(x: r.midX, y: r.midY)
                        }

                        Color.clear
                            .contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 3)
                                    .onChanged { val in
                                        let p0 = CGPoint(
                                            x: max(0, min(1, (val.startLocation.x - fitted.minX) / max(1, fitted.width))),
                                            y: max(0, min(1, (val.startLocation.y - fitted.minY) / max(1, fitted.height)))
                                        )
                                        let p1 = CGPoint(
                                            x: max(0, min(1, (val.location.x - fitted.minX) / max(1, fitted.width))),
                                            y: max(0, min(1, (val.location.y - fitted.minY) / max(1, fitted.height)))
                                        )
                                        draftRect = CGRect(x: min(p0.x, p1.x), y: min(p0.y, p1.y), width: abs(p1.x - p0.x), height: abs(p1.y - p0.y))
                                    }
                                    .onEnded { _ in
                                        if let d = draftRect, d.width > 0.02, d.height > 0.02 {
                                            zones.append(d)
                                        }
                                        draftRect = nil
                                    }
                            )
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(pal.border, lineWidth: 1))

            HStack(spacing: 8) {
                Button(L.t("p.blur")) { maskMode = "blur" }.buttonStyle(QuickChipStyle(active: maskMode == "blur", pal: pal))
                Button(L.t("p.pixel")) { maskMode = "pixel" }.buttonStyle(QuickChipStyle(active: maskMode == "pixel", pal: pal))
                Button(L.t("tool.face.bar")) { maskMode = "bar" }.buttonStyle(QuickChipStyle(active: maskMode == "bar", pal: pal))
                Spacer()
                Text(L.t("tool.face.count", zones.count)).font(.system(size: 11, weight: .semibold)).foregroundColor(pal.textMuted)
            }

            if maskMode != "bar" {
                HStack(spacing: 10) {
                    Text(L.t("tool.face.strength")).font(.system(size: 11)).foregroundColor(pal.textMuted)
                    Slider(value: $intensity, in: 8...60)
                }
            }

            HStack {
                Button(L.t("tool.undo")) { _ = zones.popLast() }
                    .buttonStyle(QuickSecondaryButtonStyle(pal: pal))
                    .disabled(zones.isEmpty)
                Spacer()
                Button(L.t("common.cancel"), action: onClose).buttonStyle(QuickSecondaryButtonStyle(pal: pal))
                Button(L.t("tool.export")) { exportMasked() }
                    .buttonStyle(QuickPrimaryButtonStyle(pal: pal))
                    .disabled(zones.isEmpty)
            }
        }
        .padding(14)
        .onAppear {
            if let m = initialMode, ["blur", "pixel", "bar"].contains(m) { maskMode = m }
            if let src = CGImageSourceCreateWithURL(url as CFURL, nil),
               let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) {
                sourceCG = cg
                detectFaces(in: cg)
            }
        }
    }

    private func detectFaces(in cg: CGImage) {
        let req = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        try? handler.perform([req])
        let detected = (req.results ?? []).map { obs -> CGRect in
            let b = obs.boundingBox // Vision: origine bas-gauche
            return CGRect(x: b.minX, y: 1.0 - b.maxY, width: b.width, height: b.height).insetBy(dx: -b.width * 0.08, dy: -b.height * 0.08)
        }
        zones = detected
    }

    private func exportMasked() {
        guard let cg = sourceCG else { return }
        let ciCtx = CIContext(options: [.useSoftwareRenderer: false])
        let extent = CGRect(x: 0, y: 0, width: cg.width, height: cg.height)
        var base = CIImage(cgImage: cg)

        let filtered: CIImage
        if maskMode == "pixel" {
            let f = CIFilter(name: "CIPixellate")!
            f.setValue(base.clampedToExtent(), forKey: kCIInputImageKey)
            f.setValue(max(8, intensity * (Double(max(cg.width, cg.height)) / 900.0)), forKey: kCIInputScaleKey)
            filtered = (f.outputImage ?? base).cropped(to: extent)
        } else if maskMode == "bar" {
            filtered = CIImage(color: .black).cropped(to: extent)
        } else {
            filtered = base.clampedToExtent().applyingGaussianBlur(sigma: intensity * (Double(max(cg.width, cg.height)) / 900.0)).cropped(to: extent)
        }

        for z in zones {
            let rect = CGRect(
                x: z.minX * extent.width,
                y: (1.0 - z.maxY) * extent.height,
                width: z.width * extent.width,
                height: z.height * extent.height
            ).intersection(extent)
            guard !rect.isEmpty else { continue }
            base = filtered.cropped(to: rect).composited(over: base)
        }

        guard let outCG = ciCtx.createCGImage(base, from: extent) else { return }
        do {
            let rec = try ConversionEngine.shared.saveCGImage(outCG, near: url, suffix: "_masque", ext: "jpg", utType: .jpeg, quality: 0.92, formatLabel: L.t("p.maskFace"))
            onSaved(rec)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - 7. Couper une vidéo (Frise + coupes auto + poignées aimantées)

private struct VideoTrimToolView: View {
    let url: URL
    let pal: SocleColors
    let onClose: () -> Void
    let onSaved: (ConversionRecord) -> Void

    @State private var duration: Double = 10
    @State private var startTime: Double = 0
    @State private var endTime: Double = 10
    @State private var playhead: Double = 0
    @State private var previewFrame: NSImage?
    @State private var stripFrames: [NSImage] = []
    @State private var sceneCuts: [Double] = []
    @State private var snapToCuts = true
    @State private var exportMode = "copy"     // copy | mp4 | hevc | gif
    @State private var exportWidth: Int? = nil // nil | 1920 | 1280
    @State private var isExporting = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                Color.black
                if let img = previewFrame {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fit)
                } else {
                    ProgressView()
                }
                VStack {
                    HStack {
                        Text("\(fmtTime(startTime)) → \(fmtTime(endTime)) (\(fmtTime(max(0, endTime - startTime))))")
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundColor(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.black.opacity(0.68))
                            .clipShape(Capsule())
                        Spacer()
                        if !sceneCuts.isEmpty {
                            Text(L.t("tool.trim.cutsFound", sceneCuts.count))
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(pal.brand.opacity(0.85))
                                .clipShape(Capsule())
                        }
                    }
                    Spacer()
                }
                .padding(8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(pal.border, lineWidth: 1))

            // Frise de vignettes + coupes détectées + poignées
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    HStack(spacing: 0) {
                        ForEach(Array(stripFrames.enumerated()), id: \.offset) { _, img in
                            Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                                .frame(width: geo.size.width / CGFloat(max(1, stripFrames.count)), height: geo.size.height)
                                .clipped()
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 6))

                    // Coupes détectées
                    ForEach(sceneCuts, id: \.self) { cut in
                        let x = CGFloat(cut / max(0.01, duration)) * geo.size.width
                        Rectangle().fill(Color.yellow).frame(width: 2, height: geo.size.height).offset(x: x)
                    }

                    // Zone active
                    let x0 = CGFloat(startTime / max(0.01, duration)) * geo.size.width
                    let x1 = CGFloat(endTime / max(0.01, duration)) * geo.size.width
                    Rectangle().fill(Color.black.opacity(0.55)).frame(width: max(0, x0), height: geo.size.height)
                    Rectangle().fill(Color.black.opacity(0.55)).frame(width: max(0, geo.size.width - x1), height: geo.size.height).offset(x: x1)
                    Rectangle().stroke(pal.brand, lineWidth: 2).frame(width: max(8, x1 - x0), height: geo.size.height).offset(x: x0)

                    // Poignée début
                    RoundedRectangle(cornerRadius: 4).fill(pal.brand).frame(width: 10, height: geo.size.height)
                        .offset(x: max(0, x0 - 5))
                        .gesture(DragGesture().onChanged { val in
                            let raw = max(0, min(endTime - 0.15, Double(val.location.x / max(1, geo.size.width)) * duration))
                            startTime = snapped(raw)
                            updatePreview(at: startTime)
                        })

                    // Poignée fin
                    RoundedRectangle(cornerRadius: 4).fill(pal.brand).frame(width: 10, height: geo.size.height)
                        .offset(x: min(geo.size.width - 10, x1 - 5))
                        .gesture(DragGesture().onChanged { val in
                            let raw = max(startTime + 0.15, min(duration, Double(val.location.x / max(1, geo.size.width)) * duration))
                            endTime = snapped(raw)
                            updatePreview(at: endTime)
                        })
                }
            }
            .frame(height: 52)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(pal.border, lineWidth: 1))

            HStack(spacing: 6) {
                ForEach([("copy", L.t("tool.trim.copy")), ("mp4", "MP4"), ("hevc", "HEVC"), ("gif", "GIF")], id: \.0) { id, label in
                    Button(label) { exportMode = id }.buttonStyle(QuickChipStyle(active: exportMode == id, pal: pal))
                }
                Spacer()
                if exportMode != "copy" {
                    ForEach([(nil as Int?, L.t("p.original")), (1920, "1080p"), (1280, "720p")], id: \.1) { w, label in
                        Button(label) { exportWidth = w }.buttonStyle(QuickChipStyle(active: exportWidth == w, pal: pal))
                    }
                }
            }

            if let err = errorMessage {
                Text(err).font(.system(size: 11)).foregroundColor(.red)
            }

            HStack {
                Toggle(L.t("tool.trim.snap"), isOn: $snapToCuts)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
                    .foregroundColor(pal.textMuted)
                Spacer()
                Button(L.t("common.cancel"), action: onClose).buttonStyle(QuickSecondaryButtonStyle(pal: pal))
                Button(isExporting ? L.t("wheel.converting") : L.t("tool.export")) { runTrim() }
                    .buttonStyle(QuickPrimaryButtonStyle(pal: pal))
                    .disabled(isExporting)
            }
        }
        .padding(14)
        .onAppear { loadVideo() }
    }

    private func snapped(_ t: Double) -> Double {
        guard snapToCuts else { return t }
        let threshold = max(0.2, duration * 0.025)
        for cut in sceneCuts where abs(cut - t) <= threshold {
            return cut
        }
        return t
    }

    private func fmtTime(_ sec: Double) -> String {
        let total = max(0, sec)
        let m = Int(total) / 60
        let s = total - Double(m * 60)
        return String(format: "%02d:%04.1f", m, s)
    }

    private func loadVideo() {
        Task {
            let asset = AVURLAsset(url: url)
            let dur = (try? await asset.load(.duration).seconds) ?? 10.0
            let safeDur = max(0.5, dur)
            await MainActor.run {
                self.duration = safeDur
                self.startTime = 0
                self.endTime = safeDur
            }
            let gen = AVAssetImageGenerator(asset: asset)
            gen.appliesPreferredTrackTransform = true
            gen.maximumSize = CGSize(width: 480, height: 270)
            var frames: [NSImage] = []
            let count = 10
            for i in 0..<count {
                let t = safeDur * Double(i) / Double(max(1, count - 1))
                if let cg = try? gen.copyCGImage(at: CMTime(seconds: t, preferredTimescale: 600), actualTime: nil) {
                    frames.append(NSImage(cgImage: cg, size: .zero))
                }
            }
            await MainActor.run {
                self.stripFrames = frames
                self.previewFrame = frames.first
            }
            let cuts = await ConversionEngine.shared.detectVideoSceneCuts(url: url)
            await MainActor.run {
                self.sceneCuts = cuts
            }
        }
    }

    private func updatePreview(at seconds: Double) {
        playhead = seconds
        DispatchQueue.global(qos: .userInitiated).async {
            let asset = AVURLAsset(url: url)
            let gen = AVAssetImageGenerator(asset: asset)
            gen.appliesPreferredTrackTransform = true
            gen.maximumSize = CGSize(width: 720, height: 420)
            gen.requestedTimeToleranceBefore = CMTime(seconds: 0.05, preferredTimescale: 600)
            gen.requestedTimeToleranceAfter = CMTime(seconds: 0.05, preferredTimescale: 600)
            if let cg = try? gen.copyCGImage(at: CMTime(seconds: seconds, preferredTimescale: 600), actualTime: nil) {
                let img = NSImage(cgImage: cg, size: .zero)
                DispatchQueue.main.async { self.previewFrame = img }
            }
        }
    }

    private func runTrim() {
        isExporting = true
        errorMessage = nil
        Task {
            do {
                let rec = try await ConversionEngine.shared.trimVideo(
                    url: url,
                    startSec: startTime,
                    endSec: endTime,
                    mode: exportMode,
                    maxWidth: exportWidth
                )
                await MainActor.run {
                    isExporting = false
                    onSaved(rec)
                }
            } catch {
                await MainActor.run {
                    isExporting = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}

// MARK: - Helpers UI partagés

private func aspectFitRect(imageSize: CGSize, in container: CGSize) -> CGRect {
    guard imageSize.width > 0, imageSize.height > 0, container.width > 0, container.height > 0 else {
        return .zero
    }
    let scale = min(container.width / imageSize.width, container.height / imageSize.height)
    let w = imageSize.width * scale
    let h = imageSize.height * scale
    return CGRect(x: (container.width - w) / 2, y: (container.height - h) / 2, width: w, height: h)
}

private struct CheckerboardBg: View {
    var body: some View {
        Canvas { ctx, size in
            let step: CGFloat = 12
            let cols = Int(ceil(size.width / step))
            let rows = Int(ceil(size.height / step))
            for r in 0..<rows {
                for c in 0..<cols {
                    let color = ((r + c) % 2 == 0) ? Color.white.opacity(0.14) : Color.black.opacity(0.14)
                    ctx.fill(Path(CGRect(x: CGFloat(c) * step, y: CGFloat(r) * step, width: step, height: step)), with: .color(color))
                }
            }
        }
    }
}

private struct QuickChipStyle: ButtonStyle {
    let active: Bool
    let pal: SocleColors
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(active ? .white : pal.text)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(active ? pal.accent : pal.control)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

private struct QuickPrimaryButtonStyle: ButtonStyle {
    let pal: SocleColors
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(pal.accent)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

private struct QuickSecondaryButtonStyle: ButtonStyle {
    let pal: SocleColors
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(pal.text)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(pal.control)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
