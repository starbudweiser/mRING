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

    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private var cachedModel: MLModel?
    private let lock = NSLock()

    var modelsDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("mRING/Models", isDirectory: true)
    }

    var compiledModelURL: URL {
        modelsDirectory.appendingPathComponent("RMBG_1_4.mlmodelc", isDirectory: true)
    }

    var isInstalled: Bool {
        FileManager.default.fileExists(atPath: compiledModelURL.path)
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

        guard isInstalled else {
            throw ConversionError.processFailed(L.t("rmbg.notInstalled"))
        }

        let cfg = MLModelConfiguration()
        cfg.computeUnits = .all
        let model = try MLModel(contentsOf: compiledModelURL, configuration: cfg)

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

    /// Détoure `source` avec le masque RMBG-1.4, applique un adoucissement de bord optionnel (`edgeFeather` 0...3) et compose le fond.
    func removeBackground(from source: CGImage, backdrop: RemoveBgBackdrop, edgeFeather: Double = 0.6) throws -> CGImage {
        let rawMask = try generateAlphaMask(for: source)
        return try composite(source: source, mask: rawMask, backdrop: backdrop, edgeFeather: edgeFeather)
    }

    func composite(source: CGImage, mask: CGImage, backdrop: RemoveBgBackdrop, edgeFeather: Double) throws -> CGImage {
        let extent = CGRect(x: 0, y: 0, width: source.width, height: source.height)
        var ciMask = CIImage(cgImage: mask)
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

        let ciSource = CIImage(cgImage: source)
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
