import AppKit
import CoreImage
import CoreML
import Foundation

enum RemoveBgBackdrop: Equatable {
    case transparent
    case white
    case black
    case gradient(NSColor, NSColor)
    case alphaMask
}

enum RemoveBgModelState: Equatable {
    case notInstalled
    case downloading(Double)
    case compiling
    case ready
    case failed(String)
}

/// Détourage HD hors ligne via CoreML (RMBG-1.4 sur Apple Neural Engine, zéro Python, pas de masque Apple Vision).
/// Le modèle (~40 Mo) est téléchargé à la demande dans `~/Library/Application Support/mRING/Models/` et compilé en `.mlmodelc`.
final class BackgroundRemover: NSObject, ObservableObject {
    static let shared = BackgroundRemover()

    static let modelDownloadURL = URL(string: "https://huggingface.co/mlboydaisuke/coreml-zoo/resolve/main/rmbg/RMBG_1_4.mlpackage.zip")!

    @Published private(set) var state: RemoveBgModelState = .notInstalled
    @Published var customModelsFolderPath: String = "" {
        didSet {
            lock.lock()
            cachedModel = nil
            lock.unlock()
            refreshState()
        }
    }

    private let ciContext = CIContext(options: [
        .useSoftwareRenderer: false,
        .cacheIntermediates: false
    ])
    private var cachedModel: MLModel?
    private let lock = NSLock()

    /// Décharge le modèle et vide les caches ; le prochain détourage le recharge.
    func releaseModel() {
        lock.lock(); cachedModel = nil; lock.unlock()
        ciContext.clearCaches()
    }

    /// Dossier cible pour l'installation automatique : dossier personnalisé si défini,
    /// sinon `~/Modèles IA` s'il existe déjà sur le Mac, sinon `~/Library/Application Support/mRING/Models`.
    var modelsDirectory: URL {
        let fm = FileManager.default
        if !customModelsFolderPath.isEmpty {
            return URL(fileURLWithPath: (customModelsFolderPath as NSString).expandingTildeInPath, isDirectory: true)
        }
        let home = fm.homeDirectoryForCurrentUser
        for candidate in ["Modèles IA", "Mode\u{0300}les IA", "AI Models"] {
            let dir = home.appendingPathComponent(candidate, isDirectory: true)
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue {
                return dir
            }
        }
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("mRING/Models", isDirectory: true)
    }

    /// Tous les dossiers scannés automatiquement pour détecter un modèle RMBG déjà présent.
    var searchDirectories: [URL] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("mRING/Models", isDirectory: true)
        var dirs: [URL] = []
        if !customModelsFolderPath.isEmpty {
            dirs.append(URL(fileURLWithPath: (customModelsFolderPath as NSString).expandingTildeInPath, isDirectory: true))
        }
        dirs.append(home.appendingPathComponent("Modèles IA", isDirectory: true))
        dirs.append(home.appendingPathComponent("Mode\u{0300}les IA", isDirectory: true))
        dirs.append(appSupport)
        var seen = Set<String>()
        return dirs.filter { seen.insert($0.standardizedFileURL.path).inserted }
    }

    /// Retourne l'URL du modèle CoreML compilé détecté automatiquement (dans le dossier choisi, `~/Modèles IA` ou Application Support).
    var detectedModelURL: URL? {
        let fm = FileManager.default
        for dir in searchDirectories {
            let exact = dir.appendingPathComponent("RMBG_1_4.mlmodelc", isDirectory: true)
            if fm.fileExists(atPath: exact.path) { return exact }
            if let entries = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                for entry in entries {
                    let lower = entry.lastPathComponent.lowercased()
                    if (lower.contains("rmbg") || lower.contains("birefnet")) &&
                       (lower.hasSuffix(".mlmodelc") || lower.hasSuffix(".mlpackage")) {
                        return entry
                    }
                }
            }
        }
        return nil
    }

    var compiledModelURL: URL {
        detectedModelURL ?? modelsDirectory.appendingPathComponent("RMBG_1_4.mlmodelc", isDirectory: true)
    }

    var isInstalled: Bool {
        detectedModelURL != nil
    }

    var activeLocationDisplay: String {
        let p = (detectedModelURL?.deletingLastPathComponent() ?? modelsDirectory).path
        return (p as NSString).abbreviatingWithTildeInPath
    }

    var installedSizeText: String {
        guard isInstalled,
              let enumerator = FileManager.default.enumerator(at: compiledModelURL, includingPropertiesForKeys: [.fileSizeKey]) else {
            return "—"
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let sz = try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                total += Int64(sz)
            }
        }
        return FileTypeDetector.formatBytes(total)
    }

    private override init() {
        super.init()
        state = isInstalled ? .ready : .notInstalled
    }

    func refreshState() {
        DispatchQueue.main.async {
            if case .downloading = self.state { return }
            if case .compiling = self.state { return }
            self.state = self.isInstalled ? .ready : .notInstalled
        }
    }

    func removeInstalledModel() {
        lock.lock()
        cachedModel = nil
        lock.unlock()
        try? FileManager.default.removeItem(at: compiledModelURL)
        DispatchQueue.main.async {
            self.state = .notInstalled
        }
    }

    /// Télécharge et compile le modèle CoreML RMBG-1.4 à la demande.
    func downloadAndCompileModel() async throws {
        if isInstalled {
            await MainActor.run { self.state = .ready }
            return
        }

        try FileManager.default.createDirectory(at: modelsDirectory, withIntermediateDirectories: true)
        await MainActor.run { self.state = .downloading(0.02) }

        let tempZip = modelsDirectory.appendingPathComponent("RMBG_1_4.mlpackage.zip.tmp")
        try? FileManager.default.removeItem(at: tempZip)

        do {
            let (bytes, response) = try await URLSession.shared.bytes(from: Self.modelDownloadURL)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                throw ConversionError.processFailed("HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)")
            }
            let expected = max(1, http.expectedContentLength)
            FileManager.default.createFile(atPath: tempZip.path, contents: nil)
            let handle = try FileHandle(forWritingTo: tempZip)
            defer { try? handle.close() }

            var downloaded: Int64 = 0
            var buffer = Data()
            buffer.reserveCapacity(256 * 1024)
            var lastReport = CFAbsoluteTimeGetCurrent()

            for try await byte in bytes {
                buffer.append(byte)
                downloaded += 1
                if buffer.count >= 256 * 1024 {
                    handle.write(buffer)
                    buffer.removeAll(keepingCapacity: true)
                    let now = CFAbsoluteTimeGetCurrent()
                    if now - lastReport >= 0.08 {
                        lastReport = now
                        let progress = min(0.98, Double(downloaded) / Double(expected))
                        await MainActor.run { self.state = .downloading(progress) }
                    }
                }
            }
            if !buffer.isEmpty {
                handle.write(buffer)
            }

            await MainActor.run { self.state = .compiling }

            let extractDir = modelsDirectory.appendingPathComponent("extract_\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)
            defer {
                try? FileManager.default.removeItem(at: tempZip)
                try? FileManager.default.removeItem(at: extractDir)
            }

            let ditto = Process()
            ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            ditto.arguments = ["-xk", tempZip.path, extractDir.path]
            try ditto.run()
            ditto.waitUntilExit()
            guard ditto.terminationStatus == 0 else {
                throw ConversionError.processFailed("Décompression du modèle CoreML impossible.")
            }

            guard let packageURL = findMLPackage(in: extractDir) else {
                throw ConversionError.processFailed("Archive CoreML invalide (.mlpackage introuvable).")
            }

            let compiledTemp = try await MLModel.compileModel(at: packageURL)
            try? FileManager.default.removeItem(at: compiledModelURL)
            try FileManager.default.moveItem(at: compiledTemp, to: compiledModelURL)

            await MainActor.run { self.state = .ready }
        } catch {
            try? FileManager.default.removeItem(at: tempZip)
            await MainActor.run { self.state = .failed(error.localizedDescription) }
            throw error
        }
    }

    private func findMLPackage(in root: URL) -> URL? {
        guard let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return nil }
        for case let u as URL in en {
            if u.pathExtension.lowercased() == "mlpackage" || u.pathExtension.lowercased() == "mlmodel" {
                return u
            }
        }
        return nil
    }

    private func loadModel() throws -> MLModel {
        lock.lock()
        if let m = cachedModel {
            lock.unlock()
            return m
        }
        lock.unlock()

        guard let found = detectedModelURL else {
            throw ConversionError.processFailed(L.t("rmbg.notInstalled"))
        }

        var loadURL = found
        if found.pathExtension.lowercased() == "mlpackage" {
            let compiled = try MLModel.compileModel(at: found)
            let dest = found.deletingPathExtension().appendingPathExtension("mlmodelc")
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: compiled, to: dest)
            loadURL = dest
        }

        let cfg = MLModelConfiguration()
        cfg.computeUnits = .all
        let model = try MLModel(contentsOf: loadURL, configuration: cfg)

        lock.lock()
        cachedModel = model
        lock.unlock()
        return model
    }

    /// Produit le masque alpha haute précision (CGImage niveaux de gris 8 bits à la résolution native de `source`).
    func generateAlphaMask(for source: CGImage) throws -> CGImage {
        let model = try loadModel()
        let desc = model.modelDescription
        guard let (inputName, inputDesc) = desc.inputDescriptionsByName.first else {
            throw ConversionError.encodingFailed("Modèle CoreML sans entrée valide.")
        }

        let provider: MLFeatureProvider
        if inputDesc.type == .image, let constraint = inputDesc.imageConstraint {
            let w = constraint.pixelsWide
            let h = constraint.pixelsHigh
            guard let pb = makePixelBuffer(from: source, width: w, height: h, pixelFormat: constraint.pixelFormatType) else {
                throw ConversionError.encodingFailed("Impossible de préparer le buffer image CoreML.")
            }
            provider = try MLDictionaryFeatureProvider(dictionary: [inputName: MLFeatureValue(pixelBuffer: pb)])
        } else if inputDesc.type == .multiArray, let constraint = inputDesc.multiArrayConstraint {
            let shape = constraint.shape.map { $0.intValue }
            let h = shape.count >= 4 ? shape[2] : 1024
            let w = shape.count >= 4 ? shape[3] : 1024
            let arr = try makeNormalizedMultiArray(from: source, width: w, height: h)
            provider = try MLDictionaryFeatureProvider(dictionary: [inputName: MLFeatureValue(multiArray: arr)])
        } else {
            throw ConversionError.encodingFailed("Type d'entrée CoreML non pris en charge.")
        }

        let output = try model.prediction(from: provider)
        guard let outputName = desc.outputDescriptionsByName.keys.first,
              let outVal = output.featureValue(for: outputName) else {
            throw ConversionError.encodingFailed("Sortie CoreML vide.")
        }

        let rawMaskCG: CGImage
        if let pb = outVal.imageBufferValue {
            let ci = CIImage(cvPixelBuffer: pb)
            guard let cg = ciContext.createCGImage(ci, from: ci.extent) else {
                throw ConversionError.encodingFailed("Conversion masque CoreML impossible.")
            }
            rawMaskCG = cg
        } else if let arr = outVal.multiArrayValue {
            rawMaskCG = try maskCGImage(from: arr)
        } else {
            throw ConversionError.encodingFailed("Format de sortie CoreML non pris en charge.")
        }

        // Remise à l'échelle haute qualité (Lanczos) vers la résolution exacte de l'image d'origine
        let ciMask = CIImage(cgImage: rawMaskCG)
        let sx = CGFloat(source.width) / max(1, ciMask.extent.width)
        let sy = CGFloat(source.height) / max(1, ciMask.extent.height)
        let scaled = ciMask.transformed(by: CGAffineTransform(scaleX: sx, y: sy))
        guard let fullMask = ciContext.createCGImage(scaled, from: CGRect(x: 0, y: 0, width: source.width, height: source.height)) else {
            throw ConversionError.encodingFailed("Redimensionnement du masque impossible.")
        }
        return fullMask
    }

    /// Détoure `source` avec le masque RMBG-1.4, nettoie les résidus de fond + décontamination couleur (anti-halo / anti-spill) et compose le fond.
    func removeBackground(from source: CGImage, backdrop: RemoveBgBackdrop, edgeFeather: Double = 0.0) throws -> CGImage {
        let rawMask = try generateAlphaMask(for: source)
        return try composite(source: source, mask: rawMask, backdrop: backdrop, edgeFeather: edgeFeather)
    }

    func composite(source: CGImage, mask: CGImage, backdrop: RemoveBgBackdrop, edgeFeather: Double) throws -> CGImage {
        let extent = CGRect(x: 0, y: 0, width: source.width, height: source.height)
        let refined = refineAndDecontaminate(source: source, mask: mask)

        var ciMask = CIImage(cgImage: refined.mask)
        if edgeFeather > 0.05 {
            ciMask = ciMask
                .clampedToExtent()
                .applyingGaussianBlur(sigma: edgeFeather)
                .cropped(to: extent)
        }

        if case .alphaMask = backdrop {
            guard let out = ciContext.createCGImage(ciMask, from: extent) else {
                throw ConversionError.encodingFailed("Rendu du masque alpha impossible.")
            }
            return out
        }

        let ciSource = CIImage(cgImage: refined.foreground)
        let bgCI: CIImage
        switch backdrop {
        case .transparent:
            bgCI = CIImage(color: .clear).cropped(to: extent)
        case .white:
            bgCI = CIImage(color: .white).cropped(to: extent)
        case .black:
            bgCI = CIImage(color: .black).cropped(to: extent)
        case .gradient(let c1, let c2):
            let grad = CIFilter(name: "CILinearGradient")!
            grad.setValue(CIVector(x: 0, y: extent.height), forKey: "inputPoint0")
            grad.setValue(CIVector(x: extent.width, y: 0), forKey: "inputPoint1")
            grad.setValue(CIColor(color: c1) ?? .gray, forKey: "inputColor0")
            grad.setValue(CIColor(color: c2) ?? .black, forKey: "inputColor1")
            bgCI = (grad.outputImage ?? CIImage(color: .clear)).cropped(to: extent)
        case .alphaMask:
            bgCI = CIImage(color: .clear).cropped(to: extent)
        }

        let blend = CIFilter(name: "CIBlendWithMask")!
        blend.setValue(ciSource, forKey: kCIInputImageKey)
        blend.setValue(bgCI, forKey: kCIInputBackgroundImageKey)
        blend.setValue(ciMask, forKey: kCIInputMaskImageKey)

        guard let outCI = blend.outputImage?.cropped(to: extent),
              let outCG = ciContext.createCGImage(outCI, from: extent) else {
            throw ConversionError.encodingFailed("Composition du détourage impossible.")
        }
        return outCG
    }

    /// Affinage professionnel du masque et décontamination couleur des bords :
    /// 1) Échantillonne le fond sur les zones hors sujet (`alpha < 0.06`).
    /// 2) Si le fond est uni / chroma (ex. fond vert/bleu/studio), supprime les poches résiduelles
    ///    près du contour et neutralise le débord coloré (spill suppression).
    /// 3) Décontamine tous les pixels semi-transparents en remplaçant leur RGB par les pixels opaques voisins.
    private func refineAndDecontaminate(source: CGImage, mask: CGImage) -> (foreground: CGImage, mask: CGImage) {
        let w = source.width
        let h = source.height
        let count = w * h
        guard w > 4, h > 4 else { return (source, mask) }

        var rgba = [UInt8](repeating: 0, count: count * 4)
        let rgbCS = CGColorSpaceCreateDeviceRGB()
        guard let srcCtx = CGContext(
            data: &rgba, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: rgbCS, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return (source, mask) }
        srcCtx.draw(source, in: CGRect(x: 0, y: 0, width: w, height: h))

        var alphaU8 = [UInt8](repeating: 0, count: count)
        let grayCS = CGColorSpaceCreateDeviceGray()
        guard let maskCtx = CGContext(
            data: &alphaU8, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
            space: grayCS, bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return (source, mask) }
        maskCtx.draw(mask, in: CGRect(x: 0, y: 0, width: w, height: h))

        // 1) Échantillonnage de la couleur de fond (pixels hors sujet alpha < 16)
        var sumR: Double = 0, sumG: Double = 0, sumB: Double = 0
        var sumR2: Double = 0, sumG2: Double = 0, sumB2: Double = 0
        var bgCount = 0
        let strideStep = max(1, count / 40_000)
        var idx = 0
        while idx < count {
            if alphaU8[idx] < 16 {
                let r = Double(rgba[idx * 4]) / 255.0
                let g = Double(rgba[idx * 4 + 1]) / 255.0
                let b = Double(rgba[idx * 4 + 2]) / 255.0
                sumR += r; sumG += g; sumB += b
                sumR2 += r * r; sumG2 += g * g; sumB2 += b * b
                bgCount += 1
            }
            idx += strideStep
        }

        var isUniformBg = false
        var bgR: Float = 0, bgG: Float = 0, bgB: Float = 0
        var isChromaGreen = false
        var isChromaBlue = false

        if bgCount >= 40 {
            let n = Double(bgCount)
            let mR = sumR / n, mG = sumG / n, mB = sumB / n
            let varR = max(0, sumR2 / n - mR * mR)
            let varG = max(0, sumG2 / n - mG * mG)
            let varB = max(0, sumB2 / n - mB * mB)
            let std = sqrt((varR + varG + varB) / 3.0)
            bgR = Float(mR); bgG = Float(mG); bgB = Float(mB)
            isUniformBg = std < 0.09
            isChromaGreen = isUniformBg && (bgG > max(bgR, bgB) + 0.30)
            isChromaBlue = isUniformBg && (bgB > max(bgR, bgG) + 0.30)
        }

        // 2) Pré-perçage global des trous chroma (fond vert / bleu pur enfermé dans les cheveux, bras, etc.)
        if isChromaGreen || isChromaBlue {
            for i in 0..<count where alphaU8[i] >= 16 {
                let r = Float(rgba[i * 4]) / 255.0
                let g = Float(rgba[i * 4 + 1]) / 255.0
                let b = Float(rgba[i * 4 + 2]) / 255.0
                let dr = r - bgR, dg = g - bgG, db = b - bgB
                let colorDist = sqrt(dr * dr + dg * dg + db * db)
                let excess = isChromaGreen ? (g - max(r, b)) : (b - max(r, g))
                if colorDist < 0.38 || excess > 0.34 {
                    alphaU8[i] = 0
                }
            }
        }

        // 3) Carte de proximité du bord (distance <= bandRadius d'un pixel transparent, trous inclus)
        //    pour ne nettoyer que la zone de contour / cheveux sans toucher l'intérieur du sujet
        var nearBg = [UInt8](repeating: 0, count: count)
        let bandRadius = max(6, min(14, max(w, h) / 96))
        for y in 0..<h {
            let row = y * w
            var dist = 999
            for x in 0..<w {
                if alphaU8[row + x] < 40 { dist = 0 } else { dist += 1 }
                if dist <= bandRadius { nearBg[row + x] = 1 }
            }
            dist = 999
            for x in stride(from: w - 1, through: 0, by: -1) {
                if alphaU8[row + x] < 40 { dist = 0 } else { dist += 1 }
                if dist <= bandRadius { nearBg[row + x] = 1 }
            }
        }
        var nearBg2 = nearBg
        for x in 0..<w {
            var dist = 999
            for y in 0..<h {
                let i = y * w + x
                if nearBg[i] == 1 && alphaU8[i] < 40 { dist = 0 } else if nearBg[i] == 1 { dist = min(dist, bandRadius / 2) } else { dist += 1 }
                if dist <= bandRadius { nearBg2[i] = 1 }
            }
            dist = 999
            for y in stride(from: h - 1, through: 0, by: -1) {
                let i = y * w + x
                if nearBg[i] == 1 && alphaU8[i] < 40 { dist = 0 } else if nearBg[i] == 1 { dist = min(dist, bandRadius / 2) } else { dist += 1 }
                if dist <= bandRadius { nearBg2[i] = 1 }
            }
        }

        // 3) Nettoyage du masque alpha sur fond uni/chroma + courbe alpha nette
        var refinedAlpha = alphaU8
        for i in 0..<count {
            var a = Float(alphaU8[i]) / 255.0
            // Coupe les traces fantômes très faibles
            if a < 0.04 {
                refinedAlpha[i] = 0
                continue
            }

            if isUniformBg && nearBg2[i] == 1 {
                let r = Float(rgba[i * 4]) / 255.0
                let g = Float(rgba[i * 4 + 1]) / 255.0
                let b = Float(rgba[i * 4 + 2]) / 255.0
                let dr = r - bgR, dg = g - bgG, db = b - bgB
                let colorDist = sqrt(dr * dr + dg * dg + db * db)

                // Poche de fond coincée dans les cheveux / contour → alpha = 0
                let lowThresh: Float = (isChromaGreen || isChromaBlue) ? 0.34 : 0.16
                let highThresh: Float = (isChromaGreen || isChromaBlue) ? 0.56 : 0.30
                if colorDist <= lowThresh {
                    a = 0
                } else if colorDist < highThresh {
                    let t = (colorDist - lowThresh) / (highThresh - lowThresh)
                    a *= t * t
                } else if isChromaGreen {
                    // Détection de dominance verte (pixel mélangé vert + cheveu sombre)
                    let greenExcess = g - max(r, b)
                    if greenExcess > 0.18 {
                        let keep = max(0, 1.0 - (greenExcess - 0.18) / 0.28)
                        a *= keep
                    }
                } else if isChromaBlue {
                    let blueExcess = b - max(r, g)
                    if blueExcess > 0.18 {
                        let keep = max(0, 1.0 - (blueExcess - 0.18) / 0.28)
                        a *= keep
                    }
                }
            }

            // Resserrage doux de la rampe alpha pour éliminer les bords baveux
            if a < 0.06 { a = 0 }
            else if a > 0.96 { a = 1 }
            refinedAlpha[i] = UInt8(max(0, min(255, Int(round(a * 255.0)))))
        }

        // 4) Décontamination couleur (defringe + spill suppression) sur le contour
        var outRGBA = rgba
        for y in 0..<h {
            let row = y * w
            for x in 0..<w {
                let i = row + x
                let a = refinedAlpha[i]
                guard a > 0 else { continue }

                let p = i * 4
                var r = Float(rgba[p]) / 255.0
                var g = Float(rgba[p + 1]) / 255.0
                var b = Float(rgba[p + 2]) / 255.0

                // Pour les pixels semi-transparents ou en bordure : remplacer la couleur par les pixels opaques voisins
                if a < 238 || (isUniformBg && nearBg2[i] == 1) {
                    var sumWR: Float = 0, sumWG: Float = 0, sumWB: Float = 0, sumW: Float = 0
                    let rad = 3
                    let y0 = max(0, y - rad), y1 = min(h - 1, y + rad)
                    let x0 = max(0, x - rad), x1 = min(w - 1, x + rad)
                    for ny in y0...y1 {
                        let nrow = ny * w
                        for nx in x0...x1 {
                            let ni = nrow + nx
                            let na = refinedAlpha[ni]
                            guard na >= 242 else { continue }
                            let np = ni * 4
                            let nr = Float(rgba[np]) / 255.0
                            let ng = Float(rgba[np + 1]) / 255.0
                            let nb = Float(rgba[np + 2]) / 255.0
                            // Ne pas échantillonner un voisin lui-même teinté vert/bleu
                            if isChromaGreen && (ng - max(nr, nb)) > 0.12 { continue }
                            if isChromaBlue && (nb - max(nr, ng)) > 0.12 { continue }
                            sumWR += nr; sumWG += ng; sumWB += nb; sumW += 1
                        }
                    }

                    if sumW > 0 {
                        let fgR = sumWR / sumW, fgG = sumWG / sumW, fgB = sumWB / sumW
                        let blendFactor: Float = a < 238 ? (1.0 - Float(a) / 255.0) : 0.0
                        if blendFactor > 0.05 {
                            let k = min(1.0, blendFactor * 1.4)
                            r = r * (1 - k) + fgR * k
                            g = g * (1 - k) + fgG * k
                            b = b * (1 - k) + fgB * k
                        }
                    }

                    // Spill suppression chroma (vert / bleu) sur tout le bord
                    if isChromaGreen {
                        let limit = max(r, b)
                        if g > limit {
                            let spill = g - limit
                            g = limit
                            // Préserve la luminance perçue sans teinte magenta
                            r = min(1, r + spill * 0.12)
                            b = min(1, b + spill * 0.12)
                        }
                    } else if isChromaBlue {
                        let limit = max(r, g)
                        if b > limit {
                            b = limit
                        }
                    }
                }

                outRGBA[p]     = UInt8(max(0, min(255, Int(round(r * 255.0)))))
                outRGBA[p + 1] = UInt8(max(0, min(255, Int(round(g * 255.0)))))
                outRGBA[p + 2] = UInt8(max(0, min(255, Int(round(b * 255.0)))))
                outRGBA[p + 3] = 255
            }
        }

        guard let fgProvider = CGDataProvider(data: Data(outRGBA) as CFData),
              let fgCG = CGImage(
                width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                space: rgbCS, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: fgProvider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
              ),
              let mProvider = CGDataProvider(data: Data(refinedAlpha) as CFData),
              let mCG = CGImage(
                width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: w,
                space: grayCS, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                provider: mProvider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
              ) else {
            return (source, mask)
        }
        return (fgCG, mCG)
    }

    // MARK: - Helpers Buffers CoreML

    private func makePixelBuffer(from cgImage: CGImage, width: Int, height: Int, pixelFormat: OSType) -> CVPixelBuffer? {
        var pb: CVPixelBuffer?
        let attrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true
        ]
        let status = CVPixelBufferCreate(kCFAllocatorDefault, width, height, pixelFormat, attrs as CFDictionary, &pb)
        guard status == kCVReturnSuccess, let buffer = pb else { return nil }

        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        let ci = CIImage(cgImage: cgImage)
        let sx = CGFloat(width) / max(1, ci.extent.width)
        let sy = CGFloat(height) / max(1, ci.extent.height)
        let scaled = ci.transformed(by: CGAffineTransform(scaleX: sx, y: sy))
        ciContext.render(scaled, to: buffer, bounds: CGRect(x: 0, y: 0, width: width, height: height), colorSpace: CGColorSpaceCreateDeviceRGB())
        return buffer
    }

    private func makeNormalizedMultiArray(from cgImage: CGImage, width: Int, height: Int) throws -> MLMultiArray {
        let arr = try MLMultiArray(shape: [1, 3, NSNumber(value: height), NSNumber(value: width)], dataType: .float32)
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &rgba,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw ConversionError.encodingFailed("Préparation CGContext impossible.")
        }
        ctx.interpolationQuality = .high
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        let ptr = arr.dataPointer.bindMemory(to: Float32.self, capacity: 3 * width * height)
        let plane = width * height
        for i in 0..<plane {
            let r = Float32(rgba[i * 4]) / 255.0 - 0.5
            let g = Float32(rgba[i * 4 + 1]) / 255.0 - 0.5
            let b = Float32(rgba[i * 4 + 2]) / 255.0 - 0.5
            ptr[i] = r
            ptr[plane + i] = g
            ptr[2 * plane + i] = b
        }
        return arr
    }

    private func maskCGImage(from arr: MLMultiArray) throws -> CGImage {
        let shape = arr.shape.map { $0.intValue }
        let h: Int
        let w: Int
        if shape.count >= 4 {
            h = shape[2]
            w = shape[3]
        } else if shape.count == 3 {
            h = shape[1]
            w = shape[2]
        } else if shape.count == 2 {
            h = shape[0]
            w = shape[1]
        } else {
            throw ConversionError.encodingFailed("Shape masque CoreML inattendue : \(shape)")
        }

        let count = w * h
        var pixels = [UInt8](repeating: 0, count: count)

        // Normalise dynamiquement min/max (gère sortie [0,1] ou logits)
        var minV: Float = .greatestFiniteMagnitude
        var maxV: Float = -.greatestFiniteMagnitude
        var values = [Float](repeating: 0, count: count)

        if arr.dataType == .float32 {
            let ptr = arr.dataPointer.bindMemory(to: Float32.self, capacity: count)
            for i in 0..<count {
                let v = ptr[i]
                values[i] = v
                if v < minV { minV = v }
                if v > maxV { maxV = v }
            }
        } else {
            for i in 0..<count {
                let v = arr[i].floatValue
                values[i] = v
                if v < minV { minV = v }
                if v > maxV { maxV = v }
            }
        }

        let span = max(1e-5, maxV - minV)
        for i in 0..<count {
            let norm = max(0, min(1, (values[i] - minV) / span))
            pixels[i] = UInt8(round(norm * 255.0))
        }

        let cs = CGColorSpaceCreateDeviceGray()
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let cg = CGImage(
                width: w,
                height: h,
                bitsPerComponent: 8,
                bitsPerPixel: 8,
                bytesPerRow: w,
                space: cs,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
              ) else {
            throw ConversionError.encodingFailed("Création CGImage masque impossible.")
        }
        return cg
    }
}
