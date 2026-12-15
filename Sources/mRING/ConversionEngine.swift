import AppKit
import AVFoundation
import CoreImage
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision

enum ConversionError: LocalizedError {
    case unreadableSource(String)
    case encodingFailed(String)
    case missingFFmpeg
    case missingDNGConverter
    case processFailed(String)

    var errorDescription: String? {
        switch self {
        case .unreadableSource(let name): return "Impossible de lire \(name)."
        case .encodingFailed(let msg):    return msg
        case .missingFFmpeg:              return L.t("wheel.ffmpegMissing")
        case .missingDNGConverter:        return L.t("wheel.dngMissing")
        case .processFailed(let msg):     return msg
        }
    }
}

struct ConversionJobProgress: Sendable {
    let title: String
    let subtitle: String
    let fraction: Double
    let isDone: Bool
    let isError: Bool
}

final class ConversionEngine {
    static let shared = ConversionEngine()

    private let ciContext = CIContext(options: [
        .useSoftwareRenderer: false,
        .cacheIntermediates: false
    ])

    /// Vide les caches du contexte CoreImage (appelé par MemoryRelief quand plus rien ne tourne).
    func releaseCaches() { ciContext.clearCaches() }

    /// Cache statique des UTType encodables nativement par ImageIO (évite le double décodage WebP/AVIF).
    private static let supportedImageDestinations: Set<String> = {
        let list = (CGImageDestinationCopyTypeIdentifiers() as? [String]) ?? []
        return Set(list)
    }()

    static var ffmpegURL: URL? {
        let candidates = [
            "/opt/homebrew/bin/ffmpeg",
            "/usr/local/bin/ffmpeg",
            "/usr/bin/ffmpeg"
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }

    static var dngConverterURL: URL? {
        let path = "/Applications/Adobe DNG Converter.app/Contents/MacOS/Adobe DNG Converter"
        return FileManager.default.isExecutableFile(atPath: path) ? URL(fileURLWithPath: path) : nil
    }

    /// Génère un chemin de sortie unique sans jamais écraser le fichier d'origine ni un fichier existant.
    /// Si le dossier d'origine est protégé en écriture, enregistre dans ~/Downloads.
    static func uniqueOutputURL(near source: URL, suffix: String = "", ext: String) -> URL {
        var dir = source.deletingLastPathComponent()
        if !FileManager.default.isWritableFile(atPath: dir.path),
           let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first {
            dir = downloads
        }
        let stem = source.deletingPathExtension().lastPathComponent
        let cleanExt = ext.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let baseName = suffix.isEmpty ? stem : "\(stem)\(suffix)"

        var candidate = dir.appendingPathComponent("\(baseName).\(cleanExt)")
        var index = 1
        while candidate.standardizedFileURL == source.standardizedFileURL ||
              FileManager.default.fileExists(atPath: candidate.path) {
            let tag = index == 1 && suffix.isEmpty ? "_mring" : "_\(index)"
            candidate = dir.appendingPathComponent("\(baseName)\(tag).\(cleanExt)")
            index += 1
        }
        return candidate
    }

    /// Enregistre une CGImage à côté du fichier source (sans jamais écraser) et retourne le ConversionRecord.
    func saveCGImage(
        _ cgImage: CGImage,
        near source: URL,
        suffix: String,
        ext: String,
        utType: UTType,
        quality: Double = 0.92,
        formatLabel: String
    ) throws -> ConversionRecord {
        let start = Date()
        let inBytes = FileTypeDetector.totalBytes(for: [source])
        let outURL = Self.uniqueOutputURL(near: source, suffix: suffix, ext: ext)
        guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, utType.identifier as CFString, 1, nil) else {
            throw ConversionError.encodingFailed("Destination image invalide.")
        }
        var opts: [CFString: Any] = [:]
        if utType == .jpeg || utType == .heic {
            opts[kCGImageDestinationLossyCompressionQuality] = quality
        }
        CGImageDestinationAddImage(dest, cgImage, opts as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw ConversionError.encodingFailed("Écriture image échouée.")
        }
        let outBytes = FileTypeDetector.totalBytes(for: [outURL])
        return ConversionRecord(
            id: UUID(),
            date: Date(),
            sourceName: source.lastPathComponent,
            targetFormat: formatLabel,
            inputBytes: inBytes,
            outputBytes: outBytes,
            outputPath: outURL.path,
            durationSec: Date().timeIntervalSince(start)
        )
    }

    /// Exécute une opération sur 1 ou N fichiers avec parallélisme borné (économie RAM/CPU).
    func execute(
        urls: [URL],
        petal: WheelPetal,
        subPreset: SubPreset?,
        onProgress: @escaping @Sendable (ConversionJobProgress) -> Void
    ) async -> [ConversionRecord] {
        guard !urls.isEmpty else { return [] }

        let op = petal.operation
        let quality = subPreset?.quality ?? petal.defaultQuality ?? 0.85
        let maxWidth = subPreset?.maxWidth ?? petal.defaultMaxWidth
        let bitrate = subPreset?.bitrateKbps ?? petal.defaultBitrate ?? 192
        let extraTag = subPreset?.extraTag

        // Actions globales sur tout le lot
        switch op {
        case .copyFile:
            await MainActor.run {
                NSPasteboard.general.clearContents()
                if extraTag == "path" {
                    NSPasteboard.general.setString(urls.map { $0.path }.joined(separator: "\n"), forType: .string)
                } else {
                    NSPasteboard.general.writeObjects(urls as [NSURL])
                }
            }
            onProgress(ConversionJobProgress(
                title: extraTag == "path" ? L.t("wheel.copiedPath") : L.t("wheel.copiedFile"),
                subtitle: urls.count == 1 ? urls[0].lastPathComponent : L.t("wheel.filesCount", urls.count),
                fraction: 1.0, isDone: true, isError: false
            ))
            return []

        case .moveToFolder:
            let destFolder: URL? = await MainActor.run {
                let panel = NSOpenPanel()
                panel.canChooseFiles = false
                panel.canChooseDirectories = true
                panel.allowsMultipleSelection = false
                panel.canCreateDirectories = true
                panel.prompt = L.t("p.moveFolder")
                return panel.runModal() == .OK ? panel.url : nil
            }
            guard let folder = destFolder else { return [] }
            var moved = 0
            for u in urls {
                let target = folder.appendingPathComponent(u.lastPathComponent)
                if !FileManager.default.fileExists(atPath: target.path) {
                    try? FileManager.default.moveItem(at: u, to: target)
                    moved += 1
                }
            }
            onProgress(ConversionJobProgress(title: L.t("p.moveFolder"), subtitle: "\(moved) → \(folder.lastPathComponent)", fraction: 1.0, isDone: true, isError: false))
            return []

        case .shareLink:
            let allowed: Bool = await MainActor.run {
                if AppStore.shared.settings.hasConfirmedGofileWarning { return true }
                let alert = NSAlert()
                alert.messageText = L.t("gofile.warnTitle")
                alert.informativeText = L.t("gofile.warnBody")
                alert.alertStyle = .informational
                alert.addButton(withTitle: L.t("gofile.send"))
                alert.addButton(withTitle: L.t("common.cancel"))
                let ok = alert.runModal() == .alertFirstButtonReturn
                if ok {
                    AppStore.shared.settings.hasConfirmedGofileWarning = true
                    AppStore.shared.save()
                }
                return ok
            }
            guard allowed else { return [] }
            do {
                onProgress(ConversionJobProgress(title: "Gofile", subtitle: L.t("gofile.uploading"), fraction: 0.35, isDone: false, isError: false))
                let fileToUpload: URL
                var tempZip: URL? = nil
                if urls.count == 1 {
                    fileToUpload = urls[0]
                } else {
                    let z = try await makeCleanZip(urls: urls)
                    fileToUpload = z
                    tempZip = z
                }
                let link = try await uploadToGofile(fileURL: fileToUpload)
                if let tempZip { try? FileManager.default.removeItem(at: tempZip) }
                await MainActor.run {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(link, forType: .string)
                }
                onProgress(ConversionJobProgress(title: L.t("gofile.copied"), subtitle: link, fraction: 1.0, isDone: true, isError: false))
            } catch {
                onProgress(ConversionJobProgress(title: L.t("wheel.error"), subtitle: error.localizedDescription, fraction: 1.0, isDone: true, isError: true))
            }
            return []

        case .seqCheckMissing:
            if let first = urls.first, let seq = FileTypeDetector.detectImageSequence(for: first) {
                let msg = seq.missingFrames.isEmpty
                    ? L.t("seq.noMissing", seq.frameCount)
                    : L.t("seq.missingFound", seq.missingFrames.count, seq.missingFrames.prefix(8).map(String.init).joined(separator: ", "))
                onProgress(ConversionJobProgress(title: seq.displayName, subtitle: msg, fraction: 1.0, isDone: true, isError: !seq.missingFrames.isEmpty))
            } else {
                onProgress(ConversionJobProgress(title: L.t("wheel.error"), subtitle: L.t("seq.notFound"), fraction: 1.0, isDone: true, isError: true))
            }
            return []

        case .seqMP4Rec709, .seqProRes4444, .seqPNG16, .seqContactSheet:
            do {
                guard let first = urls.first else { return [] }
                let start = Date()
                onProgress(ConversionJobProgress(title: petal.title, subtitle: L.t("wheel.converting"), fraction: 0.3, isDone: false, isError: false))
                let out = try await convertSequence(firstURL: first, operation: op, extraTag: extraTag)
                let inBytes = FileTypeDetector.totalBytes(for: urls)
                let outBytes = FileTypeDetector.totalBytes(for: [out])
                let rec = ConversionRecord(id: UUID(), date: Date(), sourceName: first.lastPathComponent, targetFormat: petal.title, inputBytes: inBytes, outputBytes: outBytes, outputPath: out.path, durationSec: Date().timeIntervalSince(start))
                onProgress(ConversionJobProgress(title: out.lastPathComponent, subtitle: FileTypeDetector.formatBytes(outBytes), fraction: 1.0, isDone: true, isError: false))
                return [rec]
            } catch {
                onProgress(ConversionJobProgress(title: L.t("wheel.error"), subtitle: error.localizedDescription, fraction: 1.0, isDone: true, isError: true))
                return []
            }

        case .copyPath:
            await MainActor.run {
                let text: String
                if extraTag == "name" {
                    text = urls.map { $0.lastPathComponent }.joined(separator: "\n")
                } else {
                    text = urls.map { $0.path }.joined(separator: "\n")
                }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
            onProgress(ConversionJobProgress(title: L.t("wheel.copiedPath"), subtitle: urls.first?.lastPathComponent ?? "", fraction: 1.0, isDone: true, isError: false))
            return []

        case .airDrop:
            await MainActor.run {
                if let service = NSSharingService(named: .sendViaAirDrop) {
                    service.perform(withItems: urls)
                }
            }
            onProgress(ConversionJobProgress(title: "AirDrop", subtitle: L.t("wheel.filesCount", urls.count), fraction: 1.0, isDone: true, isError: false))
            return []

        case .openTerminal:
            if let dir = urls.first?.deletingLastPathComponent() {
                await MainActor.run {
                    let termURL = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
                    NSWorkspace.shared.open([dir], withApplicationAt: termURL, configuration: NSWorkspace.OpenConfiguration())
                }
            }
            return []

        case .archiveZIP:
            do {
                let start = Date()
                onProgress(ConversionJobProgress(title: "ZIP", subtitle: L.t("wheel.converting"), fraction: 0.25, isDone: false, isError: false))
                let out = try await makeCleanZip(urls: urls)
                let inBytes = FileTypeDetector.totalBytes(for: urls)
                let outBytes = FileTypeDetector.totalBytes(for: [out])
                let rec = ConversionRecord(id: UUID(), date: Date(), sourceName: urls.count == 1 ? urls[0].lastPathComponent : L.t("wheel.filesCount", urls.count), targetFormat: "ZIP", inputBytes: inBytes, outputBytes: outBytes, outputPath: out.path, durationSec: Date().timeIntervalSince(start))
                onProgress(ConversionJobProgress(title: "\(out.lastPathComponent)", subtitle: "\(FileTypeDetector.formatBytes(outBytes))", fraction: 1.0, isDone: true, isError: false))
                return [rec]
            } catch {
                onProgress(ConversionJobProgress(title: L.t("wheel.error"), subtitle: error.localizedDescription, fraction: 1.0, isDone: true, isError: true))
                return []
            }

        case .mergePDF:
            do {
                let start = Date()
                onProgress(ConversionJobProgress(title: "PDF", subtitle: L.t("wheel.converting"), fraction: 0.3, isDone: false, isError: false))
                let out = try mergeImagesToPDF(urls: urls)
                let inBytes = FileTypeDetector.totalBytes(for: urls)
                let outBytes = FileTypeDetector.totalBytes(for: [out])
                let rec = ConversionRecord(id: UUID(), date: Date(), sourceName: urls.count == 1 ? urls[0].lastPathComponent : L.t("wheel.filesCount", urls.count), targetFormat: "PDF", inputBytes: inBytes, outputBytes: outBytes, outputPath: out.path, durationSec: Date().timeIntervalSince(start))
                onProgress(ConversionJobProgress(title: out.lastPathComponent, subtitle: FileTypeDetector.formatBytes(outBytes), fraction: 1.0, isDone: true, isError: false))
                return [rec]
            } catch {
                onProgress(ConversionJobProgress(title: L.t("wheel.error"), subtitle: error.localizedDescription, fraction: 1.0, isDone: true, isError: true))
                return []
            }

        case .pdfText:
            do {
                let text = try PDFTools.text(of: urls)
                await MainActor.run {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
                onProgress(ConversionJobProgress(title: L.t("pdf.textCopied"), subtitle: urls.first?.lastPathComponent ?? "", fraction: 1.0, isDone: true, isError: false))
            } catch {
                onProgress(ConversionJobProgress(title: L.t("wheel.error"), subtitle: error.localizedDescription, fraction: 1.0, isDone: true, isError: true))
            }
            return []

        case .ocrImage:
            do {
                onProgress(ConversionJobProgress(title: "OCR", subtitle: L.t("wheel.converting"), fraction: 0.4, isDone: false, isError: false))
                let recognized = try performOCR(urls: urls)
                await MainActor.run {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(recognized, forType: .string)
                }
                onProgress(ConversionJobProgress(title: "OCR · \(L.t("wheel.convertDone"))", subtitle: "\(recognized.count) car. copiés", fraction: 1.0, isDone: true, isError: false))
            } catch {
                onProgress(ConversionJobProgress(title: L.t("wheel.error"), subtitle: error.localizedDescription, fraction: 1.0, isDone: true, isError: true))
            }
            return []

        default:
            break
        }

        // Parallélisme adaptatif avec file glissante (aucun cœur inactif) :
        // - Images/Audio : jusqu'à 8 workers (multi-cœur CPU)
        // - Vidéo : max 2 workers (Media Engine VideoToolbox partagé, zéro pic RAM)
        let total = urls.count
        let isHeavyVideo = (op == .videoMP4 || op == .videoHEVC || op == .videoAV1 || op == .videoWEBM || op == .videoProRes || op == .videoUnder25MB || op == .videoGIF)
        let cores = ProcessInfo.processInfo.activeProcessorCount
        let maxWorkers = max(1, isHeavyVideo ? min(2, total) : min(8, max(2, cores - 2), total))
        var records: [ConversionRecord] = []
        var completed = 0
        var lastError: String?

        let batchLabel = total == 1 ? urls[0].lastPathComponent : L.t("wheel.filesCount", total)
        onProgress(ConversionJobProgress(
            title: "\(petal.title) · \(batchLabel)",
            subtitle: L.t("wheel.converting"),
            fraction: 0.05,
            isDone: false,
            isError: false
        ))

        let singleProgress: (@Sendable (Double) -> Void)?
        if total == 1 {
            let petalTitle = petal.title
            let convertingText = L.t("wheel.converting")
            singleProgress = { frac in
                onProgress(ConversionJobProgress(
                    title: "\(petalTitle) · \(batchLabel)",
                    subtitle: convertingText,
                    fraction: max(0.05, min(0.98, frac)),
                    isDone: false,
                    isError: false
                ))
            }
        } else {
            singleProgress = nil
        }

        await withTaskGroup(of: Result<ConversionRecord, Error>.self) { group in
            var nextIdx = 0
            func enqueueNext() {
                guard nextIdx < total else { return }
                let fileURL = urls[nextIdx]
                nextIdx += 1
                group.addTask {
                    do {
                        let rec = try await self.convertSingle(
                            url: fileURL,
                            operation: op,
                            quality: quality,
                            maxWidth: maxWidth,
                            bitrateKbps: bitrate,
                            extraTag: extraTag,
                            onFraction: singleProgress
                        )
                        return .success(rec)
                    } catch {
                        return .failure(error)
                    }
                }
            }

            for _ in 0..<maxWorkers { enqueueNext() }
            for await res in group {
                completed += 1
                switch res {
                case .success(let rec):
                    records.append(rec)
                case .failure(let err):
                    lastError = err.localizedDescription
                }
                if total > 1 {
                    let frac = Double(completed) / Double(total)
                    onProgress(ConversionJobProgress(
                        title: "\(petal.title) (\(completed)/\(total))",
                        subtitle: lastError ?? (records.last?.sourceName ?? ""),
                        fraction: frac,
                        isDone: completed == total,
                        isError: lastError != nil && records.isEmpty
                    ))
                }
                enqueueNext()
            }
        }

        if let err = lastError, records.isEmpty {
            onProgress(ConversionJobProgress(title: L.t("wheel.error"), subtitle: err, fraction: 1.0, isDone: true, isError: true))
        } else if let first = records.first {
            let inTotal = records.reduce(Int64(0)) { $0 + $1.inputBytes }
            let outTotal = records.reduce(Int64(0)) { $0 + $1.outputBytes }
            onProgress(ConversionJobProgress(
                title: "\(petal.title) · \(L.t("wheel.convertDone"))",
                subtitle: "\(FileTypeDetector.formatBytes(inTotal)) → \(FileTypeDetector.formatBytes(outTotal)) · \(first.targetFormat)",
                fraction: 1.0,
                isDone: true,
                isError: false
            ))
        }

        return records
    }

    private func convertSingle(
        url: URL,
        operation: ActionOperation,
        quality: Double,
        maxWidth: Int?,
        bitrateKbps: Int,
        extraTag: String?,
        onFraction: (@Sendable (Double) -> Void)? = nil
    ) async throws -> ConversionRecord {
        let start = Date()
        let inBytes = FileTypeDetector.totalBytes(for: [url])
        let outURL: URL
        let formatLabel: String

        switch operation {
        case .imageJPG:
            if extraTag == "sdr" {
                outURL = try convertImageHDRtoSDR(url: url, quality: quality)
                formatLabel = "JPG SDR"
            } else {
                outURL = try convertImageNative(url: url, utType: .jpeg, ext: "jpg", quality: quality, maxWidth: maxWidth, stripMeta: false, stripGPSOnly: false, bitDepth16: false, colorSpace: nil)
                formatLabel = "JPG"
            }
        case .imageHDRtoSDR:
            outURL = try convertImageHDRtoSDR(url: url, quality: quality)
            formatLabel = "SDR"
        case .imageRemoveBg:
            guard let cgSrc = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let cgImg = CGImageSourceCreateImageAtIndex(cgSrc, 0, nil) else {
                throw ConversionError.unreadableSource(url.lastPathComponent)
            }
            let backdrop: RemoveBgBackdrop = (extraTag == "white") ? .white : .transparent
            let result = try BackgroundRemover.shared.removeBackground(from: cgImg, backdrop: backdrop, edgeFeather: 0.0)
            let rec = try saveCGImage(result, near: url, suffix: "_detoure", ext: "png", utType: .png, formatLabel: "PNG α")
            return rec
        case .imagePNG:
            outURL = try convertImageNative(url: url, utType: .png, ext: "png", quality: 1.0, maxWidth: maxWidth, stripMeta: false, stripGPSOnly: false, bitDepth16: false, colorSpace: nil)
            formatLabel = "PNG"
        case .imageHEIC:
            outURL = try convertImageNative(url: url, utType: .heic, ext: "heic", quality: quality, maxWidth: maxWidth, stripMeta: false, stripGPSOnly: false, bitDepth16: false, colorSpace: nil)
            formatLabel = "HEIC"
        case .imageTIFF16:
            let cs: CGColorSpace? = (extraTag == "p3") ? CGColorSpace(name: CGColorSpace.displayP3) : CGColorSpace(name: CGColorSpace.sRGB)
            outURL = try convertImageNative(url: url, utType: .tiff, ext: "tiff", quality: 1.0, maxWidth: maxWidth, stripMeta: false, stripGPSOnly: false, bitDepth16: true, colorSpace: cs)
            formatLabel = "TIFF 16b"
        case .imageWEBP:
            outURL = try await convertImageWebPOrAVIF(url: url, ext: "webp", quality: quality, maxWidth: maxWidth)
            formatLabel = "WEBP"
        case .imageAVIF:
            outURL = try await convertImageWebPOrAVIF(url: url, ext: "avif", quality: quality, maxWidth: maxWidth)
            formatLabel = "AVIF"
        case .imagePDF:
            outURL = try mergeImagesToPDF(urls: [url])
            formatLabel = "PDF"
        case .pdfUnlock:
            outURL = try PDFTools.unlock(url)
            formatLabel = "PDF"
        case .pdfImage:
            outURL = try PDFTools.rasterize(url, dpi: CGFloat(Double(extraTag ?? "") ?? 200), quality: 0.85, suffix: L.t("pdf.suffix.image"))
            formatLabel = "PDF"
        case .pdfCompress:
            outURL = try PDFTools.rasterize(url, dpi: CGFloat(Double(extraTag ?? "") ?? 110), quality: 0.6, suffix: L.t("pdf.suffix.small"))
            formatLabel = "PDF"
        case .pdfPages:
            let png = extraTag == "png"
            outURL = try PDFTools.exportImages(url, png: png, dpi: 200, quality: 0.9)[0]
            formatLabel = png ? "PNG" : "JPG"
        case .imageICO:
            outURL = try convertImageNative(url: url, utType: .ico, ext: "ico", quality: 1.0, maxWidth: maxWidth ?? 256, stripMeta: true, stripGPSOnly: false, bitDepth16: false, colorSpace: nil)
            formatLabel = "ICO"
        case .stripEXIF:
            let ext = url.pathExtension.isEmpty ? "jpg" : url.pathExtension.lowercased()
            let ut = UTType(filenameExtension: ext) ?? .jpeg
            outURL = try convertImageNative(url: url, utType: ut, ext: ext, quality: quality, maxWidth: nil, stripMeta: true, stripGPSOnly: false, bitDepth16: false, colorSpace: nil)
            formatLabel = "Sans EXIF"
        case .stripGPS:
            let ext = url.pathExtension.isEmpty ? "jpg" : url.pathExtension.lowercased()
            let ut = UTType(filenameExtension: ext) ?? .jpeg
            outURL = try convertImageNative(url: url, utType: ut, ext: ext, quality: quality, maxWidth: nil, stripMeta: extraTag == "all", stripGPSOnly: extraTag != "all", bitDepth16: false, colorSpace: nil)
            formatLabel = "Sans GPS"
        case .resizeImage:
            let ext = url.pathExtension.isEmpty ? "jpg" : url.pathExtension.lowercased()
            let ut = UTType(filenameExtension: ext) ?? .jpeg
            outURL = try convertImageNative(url: url, utType: ut, ext: ext, quality: quality, maxWidth: maxWidth ?? 1920, stripMeta: false, stripGPSOnly: false, bitDepth16: false, colorSpace: nil)
            formatLabel = "\(maxWidth ?? 1920)px"
        case .rawToDNG:
            outURL = try await convertRawToDNG(url: url, mode: extraTag ?? "lossless")
            formatLabel = "DNG"
        case .videoMP4:
            outURL = try await convertVideoFFmpeg(url: url, codec: "h264_videotoolbox", ext: "mp4", maxWidth: maxWidth, targetMB: nil, qualityPercent: Int(round(quality * 100)), onFraction: onFraction)
            formatLabel = "MP4"
        case .videoHEVC:
            outURL = try await convertVideoFFmpeg(url: url, codec: "hevc_videotoolbox", ext: "mp4", maxWidth: maxWidth, targetMB: nil, qualityPercent: Int(round(quality * 100)), onFraction: onFraction)
            formatLabel = "HEVC"
        case .videoAV1:
            outURL = try await convertVideoAV1OrWebM(url: url, isAV1: true, maxWidth: maxWidth, qualityPercent: Int(round(quality * 100)), onFraction: onFraction)
            formatLabel = "AV1"
        case .videoWEBM:
            outURL = try await convertVideoAV1OrWebM(url: url, isAV1: false, maxWidth: maxWidth, qualityPercent: Int(round(quality * 100)), onFraction: onFraction)
            formatLabel = "WEBM"
        case .videoProRes:
            let profile = (extraTag == "lt") ? "1" : "0"
            outURL = try await convertVideoProRes(url: url, profile: profile, onFraction: onFraction)
            formatLabel = "ProRes"
        case .videoUnder25MB:
            let mb = Double(extraTag ?? "25") ?? 25.0
            outURL = try await convertVideoFFmpeg(url: url, codec: "hevc_videotoolbox", ext: "mp4", maxWidth: maxWidth ?? 1280, targetMB: mb, qualityPercent: 65, onFraction: onFraction)
            formatLabel = "< \(Int(mb)) Mo"
        case .videoGIF:
            outURL = try await convertVideoGIF(url: url, maxWidth: maxWidth ?? 720)
            formatLabel = "GIF"
        case .videoExtractAudio:
            let audioExt = (extraTag == "wav") ? "wav" : ((extraTag == "mp3") ? "mp3" : "m4a")
            outURL = try await extractAudioFFmpeg(url: url, ext: audioExt, bitrateKbps: bitrateKbps)
            formatLabel = audioExt.uppercased()
        case .videoMute:
            outURL = try await muteVideoFFmpeg(url: url)
            formatLabel = "Muet"
        case .videoFrame:
            outURL = try extractVideoFrame(url: url)
            formatLabel = "PNG"
        case .audioMP3:
            outURL = try await convertAudioFFmpeg(url: url, ext: "mp3", codecArgs: ["-c:a", "libmp3lame", "-b:a", "\(bitrateKbps)k"])
            formatLabel = "MP3"
        case .audioM4A:
            outURL = try await convertAudioFFmpeg(url: url, ext: "m4a", codecArgs: ["-c:a", "aac_at", "-b:a", "\(bitrateKbps)k"])
            formatLabel = "M4A"
        case .audioFLAC:
            outURL = try await convertAudioFFmpeg(url: url, ext: "flac", codecArgs: ["-c:a", "flac", "-compression_level", "8"])
            formatLabel = "FLAC"
        case .audioOPUS:
            outURL = try await convertAudioFFmpeg(url: url, ext: "opus", codecArgs: ["-c:a", "libopus", "-b:a", "\(bitrateKbps)k"])
            formatLabel = "OPUS"
        case .audioWAV:
            outURL = try await convertAudioFFmpeg(url: url, ext: "wav", codecArgs: ["-c:a", "pcm_s24le"])
            formatLabel = "WAV"
        case .audioAIFF:
            outURL = try await convertAudioFFmpeg(url: url, ext: "aiff", codecArgs: ["-c:a", "pcm_s24be"])
            formatLabel = "AIFF"
        case .audioNormalizeLUFS:
            let lufs = extraTag ?? "-14"
            outURL = try await convertAudioFFmpeg(url: url, ext: "m4a", codecArgs: ["-af", "loudnorm=I=\(lufs):TP=-1.5:LRA=11", "-c:a", "aac_at", "-b:a", "192k"])
            formatLabel = "\(lufs) LUFS"
        case .audioMono:
            outURL = try await convertAudioFFmpeg(url: url, ext: "m4a", codecArgs: ["-ac", "1", "-c:a", "aac_at", "-b:a", "128k"])
            formatLabel = "Mono"
        case .audioDenoise:
            let nf = extraTag ?? "-28"
            outURL = try await convertAudioFFmpeg(url: url, ext: "m4a", codecArgs: ["-af", "afftdn=nf=\(nf)", "-c:a", "aac_at", "-b:a", "192k"])
            formatLabel = L.t("p.denoise")
        case .audioFade:
            let fadeDur = Double(extraTag ?? "1.5") ?? 1.5
            outURL = try await applyAudioFadeFFmpeg(url: url, fadeSeconds: fadeDur)
            formatLabel = L.t("p.fade")
        default:
            throw ConversionError.encodingFailed("Opération non prise en charge.")
        }

        let outBytes = FileTypeDetector.totalBytes(for: [outURL])
        return ConversionRecord(
            id: UUID(),
            date: Date(),
            sourceName: url.lastPathComponent,
            targetFormat: formatLabel,
            inputBytes: inBytes,
            outputBytes: outBytes,
            outputPath: outURL.path,
            durationSec: Date().timeIntervalSince(start)
        )
    }

    // MARK: - Images natives (ImageIO + CIRAWFilter + autoreleasepool)

    private func convertImageNative(
        url: URL,
        utType: UTType,
        ext: String,
        quality: Double,
        maxWidth: Int?,
        stripMeta: Bool,
        stripGPSOnly: Bool,
        bitDepth16: Bool,
        colorSpace: CGColorSpace?
    ) throws -> URL {
        return try autoreleasepool {
            let isRaw = FileTypeDetector.mediaKind(for: url) == .raw
            let cgImage: CGImage
            var sourceMeta: [CFString: Any] = [:]

            if isRaw, let rawFilter = CIRAWFilter(imageURL: url), let outputCI = rawFilter.outputImage {
                var img = outputCI
                if let mw = maxWidth, outputCI.extent.width > CGFloat(mw) {
                    let scale = CGFloat(mw) / outputCI.extent.width
                    img = outputCI.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                }
                let cs = colorSpace ?? CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
                let format: CIFormat = bitDepth16 ? .RGBA16 : .RGBA8
                guard let rendered = ciContext.createCGImage(img, from: img.extent, format: format, colorSpace: cs) else {
                    throw ConversionError.unreadableSource(url.lastPathComponent)
                }
                cgImage = rendered
            } else {
                let srcOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
                guard let src = CGImageSourceCreateWithURL(url as CFURL, srcOpts as CFDictionary) else {
                    throw ConversionError.unreadableSource(url.lastPathComponent)
                }
                if !stripMeta, let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
                    sourceMeta = props
                    if stripGPSOnly {
                        sourceMeta.removeValue(forKey: kCGImagePropertyGPSDictionary)
                    }
                }
                if let mw = maxWidth {
                    let opts: [CFString: Any] = [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: mw,
                        kCGImageSourceShouldCacheImmediately: false
                    ]
                    guard let thumb = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else {
                        throw ConversionError.unreadableSource(url.lastPathComponent)
                    }
                    cgImage = thumb
                } else {
                    let decodeOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
                    guard let full = CGImageSourceCreateImageAtIndex(src, 0, decodeOpts as CFDictionary) else {
                        throw ConversionError.unreadableSource(url.lastPathComponent)
                    }
                    cgImage = full
                }
            }

            let outURL = Self.uniqueOutputURL(near: url, ext: ext)
            guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, utType.identifier as CFString, 1, nil) else {
                throw ConversionError.encodingFailed("Destination \(ext.uppercased()) non supportée.")
            }

            var props: [CFString: Any] = stripMeta ? [:] : sourceMeta
            props[kCGImageDestinationLossyCompressionQuality] = quality
            CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
            guard CGImageDestinationFinalize(dest) else {
                throw ConversionError.encodingFailed("Écriture \(ext.uppercased()) échouée.")
            }
            return outURL
        }
    }

    private func convertImageWebPOrAVIF(url: URL, ext: String, quality: Double, maxWidth: Int?) async throws -> URL {
        // Fast-path : évite tout double décodage si ImageIO ne sait pas encoder ce format (ex. WebP sur macOS)
        if let ut = UTType(filenameExtension: ext),
           Self.supportedImageDestinations.contains(ut.identifier) {
            if let nativeOut = try? convertImageNative(url: url, utType: ut, ext: ext, quality: quality, maxWidth: maxWidth, stripMeta: false, stripGPSOnly: false, bitDepth16: false, colorSpace: nil) {
                return nativeOut
            }
        }
        guard let ffmpeg = Self.ffmpegURL else { throw ConversionError.missingFFmpeg }
        let outURL = Self.uniqueOutputURL(near: url, ext: ext)
        var args = ["-y", "-threads", "0", "-i", url.path]
        if let mw = maxWidth {
            args += ["-vf", "scale='min(\(mw),iw)':-2:flags=lanczos"]
        }
        if ext == "webp" {
            let q = Int((quality * 100).rounded())
            args += ["-c:v", "libwebp", "-quality", "\(q)", "-compression_level", "4", "-method", "4", outURL.path]
        } else {
            let crf = max(12, min(48, Int(((1.0 - quality) * 50).rounded())))
            args += ["-c:v", "libaom-av1", "-still-picture", "1", "-cpu-used", "6", "-crf", "\(crf)", "-row-mt", "1", outURL.path]
        }
        try await runProcess(executable: ffmpeg, arguments: args)
        return outURL
    }

    // MARK: - RAW → DNG (Adobe DNG Converter CLI)

    private func convertRawToDNG(url: URL, mode: String) async throws -> URL {
        guard let dngCLI = Self.dngConverterURL else {
            throw ConversionError.missingDNGConverter
        }
        let outURL = Self.uniqueOutputURL(near: url, ext: "dng")
        let previewFlag: String
        switch mode {
        case "full": previewFlag = "-p2"
        case "fast": previewFlag = "-p0"
        default:     previewFlag = "-p1"
        }
        let args = [
            "-c",           // DNG compressé sans perte
            previewFlag,    // Aperçu JPEG intégré
            "-d", outURL.deletingLastPathComponent().path,
            "-o", outURL.lastPathComponent,
            url.path
        ]
        try await runProcess(executable: dngCLI, arguments: args)
        guard FileManager.default.fileExists(atPath: outURL.path) else {
            throw ConversionError.encodingFailed("Conversion DNG non générée.")
        }
        return outURL
    }

    // MARK: - HDR → SDR, Vidéo / Audio / Séquences / Coupe / Gofile

    private func convertImageHDRtoSDR(url: URL, quality: Double) throws -> URL {
        guard let ciImg = CIImage(contentsOf: url) else {
            throw ConversionError.unreadableSource(url.lastPathComponent)
        }
        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
        let extent = ciImg.extent
        let toned: CIImage
        if let f = CIFilter(name: "CIToneMapHeadroom") {
            f.setValue(ciImg, forKey: kCIInputImageKey)
            f.setValue(1.0, forKey: "inputTargetHeadroom")
            toned = f.outputImage ?? ciImg
        } else {
            toned = ciImg
        }
        guard let cg = ciContext.createCGImage(toned, from: extent, format: .RGBA8, colorSpace: srgb) else {
            throw ConversionError.encodingFailed("Conversion HDR → SDR échouée.")
        }
        let outURL = Self.uniqueOutputURL(near: url, suffix: "_sdr", ext: "jpg")
        guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw ConversionError.encodingFailed("Destination JPG invalide.")
        }
        CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw ConversionError.encodingFailed("Écriture JPG SDR échouée.")
        }
        return outURL
    }

    private func convertVideoFFmpeg(
        url: URL,
        codec: String,
        ext: String,
        maxWidth: Int?,
        targetMB: Double?,
        qualityPercent: Int = 68,
        onFraction: (@Sendable (Double) -> Void)? = nil
    ) async throws -> URL {
        guard let ffmpeg = Self.ffmpegURL else { throw ConversionError.missingFFmpeg }
        let outURL = Self.uniqueOutputURL(near: url, ext: ext)
        let asset = AVURLAsset(url: url)
        let durationSec = max(0.5, (try? await asset.load(.duration).seconds) ?? 30.0)

        var args = ["-y", "-hwaccel", "videotoolbox", "-i", url.path]
        if let mw = maxWidth {
            args += ["-vf", "scale='min(\(mw),iw)':-2"]
        }
        args += ["-c:v", codec, "-allow_sw", "1", "-realtime", "false"]

        if let targetMB {
            let safeDur = max(1.0, durationSec)
            let totalKbps = Int((targetMB * 8192.0 * 0.90) / safeDur)
            let videoKbps = max(350, totalKbps - 128)
            args += ["-b:v", "\(videoKbps)k", "-maxrate", "\(Int(Double(videoKbps) * 1.2))k", "-bufsize", "\(videoKbps * 2)k"]
        } else {
            let qv = max(30, min(95, qualityPercent))
            args += ["-q:v", "\(qv)"]
        }
        if codec == "hevc_videotoolbox" {
            args += ["-tag:v", "hvc1"]
        }
        args += ["-c:a", "aac_at", "-b:a", "128k", "-movflags", "+faststart", outURL.path]
        try await runFFmpegWithProgress(ffmpeg: ffmpeg, arguments: args, durationSec: durationSec, onFraction: onFraction)
        return outURL
    }

    private func convertVideoAV1OrWebM(
        url: URL,
        isAV1: Bool,
        maxWidth: Int?,
        qualityPercent: Int,
        onFraction: (@Sendable (Double) -> Void)? = nil
    ) async throws -> URL {
        guard let ffmpeg = Self.ffmpegURL else { throw ConversionError.missingFFmpeg }
        let ext = isAV1 ? "mp4" : "webm"
        let outURL = Self.uniqueOutputURL(near: url, suffix: isAV1 ? "_av1" : "", ext: ext)
        let asset = AVURLAsset(url: url)
        let durationSec = max(0.5, (try? await asset.load(.duration).seconds) ?? 30.0)

        var args = ["-y", "-hwaccel", "videotoolbox", "-threads", "0", "-i", url.path]
        if let mw = maxWidth {
            args += ["-vf", "scale='min(\(mw),iw)':-2"]
        }
        let crf = max(18, min(46, Int(round(52.0 - (Double(qualityPercent) / 100.0) * 32.0))))
        if isAV1 {
            args += ["-c:v", "libsvtav1", "-crf", "\(crf)", "-preset", "8", "-c:a", "aac_at", "-b:a", "128k", "-movflags", "+faststart", outURL.path]
        } else {
            args += ["-c:v", "libvpx-vp9", "-crf", "\(crf)", "-b:v", "0", "-deadline", "good", "-cpu-used", "4", "-row-mt", "1", "-c:a", "libopus", "-b:a", "128k", outURL.path]
        }
        try await runFFmpegWithProgress(ffmpeg: ffmpeg, arguments: args, durationSec: durationSec, onFraction: onFraction)
        return outURL
    }

    private func applyAudioFadeFFmpeg(url: URL, fadeSeconds: Double) async throws -> URL {
        guard let ffmpeg = Self.ffmpegURL else { throw ConversionError.missingFFmpeg }
        let asset = AVURLAsset(url: url)
        let dur = (try? await asset.load(.duration).seconds) ?? 10.0
        let d = min(fadeSeconds, max(0.2, dur * 0.45))
        let outStart = max(0, dur - d)
        let filter = String(format: "afade=t=in:st=0:d=%.2f,afade=t=out:st=%.2f:d=%.2f", d, outStart, d)
        let outURL = Self.uniqueOutputURL(near: url, suffix: "_fade", ext: "m4a")
        let args = ["-y", "-i", url.path, "-vn", "-af", filter, "-c:a", "aac_at", "-b:a", "192k", outURL.path]
        try await runProcess(executable: ffmpeg, arguments: args)
        return outURL
    }

    private func convertSequence(firstURL: URL, operation: ActionOperation, extraTag: String?) async throws -> URL {
        guard let ffmpeg = Self.ffmpegURL else { throw ConversionError.missingFFmpeg }
        guard let seq = FileTypeDetector.detectImageSequence(for: firstURL) else {
            throw ConversionError.unreadableSource(firstURL.lastPathComponent)
        }
        let fps = extraTag ?? "24"
        let baseOut = seq.directory.appendingPathComponent("\(seq.prefix.trimmingCharacters(in: CharacterSet(charactersIn: "._-")))")

        switch operation {
        case .seqMP4Rec709:
            let outURL = Self.uniqueOutputURL(near: baseOut, suffix: "_rec709", ext: "mp4")
            let args = [
                "-y", "-framerate", fps, "-start_number", "\(seq.startFrame)",
                "-i", seq.ffmpegPatternPath,
                "-vf", "zscale=t=linear:npl=100,format=gbrpf32le,tonemap=hable:desat=0,zscale=t=bt709:m=bt709:r=tv,format=yuv420p",
                "-c:v", "h264_videotoolbox", "-q:v", "72", "-movflags", "+faststart", outURL.path
            ]
            try await runProcess(executable: ffmpeg, arguments: args)
            return outURL

        case .seqProRes4444:
            let outURL = Self.uniqueOutputURL(near: baseOut, suffix: "_prores4444", ext: "mov")
            let args = [
                "-y", "-framerate", fps, "-start_number", "\(seq.startFrame)",
                "-i", seq.ffmpegPatternPath,
                "-c:v", "prores_videotoolbox", "-profile:v", "4", outURL.path
            ]
            try await runProcess(executable: ffmpeg, arguments: args)
            return outURL

        case .seqPNG16:
            let outURL = Self.uniqueOutputURL(near: firstURL, suffix: "_16b", ext: "png")
            let args = ["-y", "-i", firstURL.path, "-pix_fmt", "rgb48be", outURL.path]
            try await runProcess(executable: ffmpeg, arguments: args)
            return outURL

        case .seqContactSheet:
            let grid = (extraTag == "5x4") ? "5x4" : "4x4"
            let tiles = (extraTag == "5x4") ? 20 : 16
            let step = max(1, seq.frameCount / tiles)
            let outURL = Self.uniqueOutputURL(near: baseOut, suffix: "_planche", ext: "png")
            let args = [
                "-y", "-start_number", "\(seq.startFrame)",
                "-i", seq.ffmpegPatternPath,
                "-vf", "select='not(mod(n\\,\(step)))',scale=480:-1,tile=\(grid)",
                "-frames:v", "1", outURL.path
            ]
            try await runProcess(executable: ffmpeg, arguments: args)
            return outURL

        default:
            throw ConversionError.encodingFailed("Opération séquence non prise en charge.")
        }
    }

    /// Coupe vidéo (sans réencodage `-c copy` ou encodée MP4/HEVC/GIF, Origine / 1080p / 720p).
    func trimVideo(url: URL, startSec: Double, endSec: Double, mode: String, maxWidth: Int?) async throws -> ConversionRecord {
        guard let ffmpeg = Self.ffmpegURL else { throw ConversionError.missingFFmpeg }
        let start = Date()
        let inBytes = FileTypeDetector.totalBytes(for: [url])
        let s = max(0, startSec)
        let dur = max(0.1, endSec - s)

        let ext: String
        var args: [String] = ["-y", "-ss", String(format: "%.3f", s), "-i", url.path, "-t", String(format: "%.3f", dur)]

        if mode == "copy" {
            ext = url.pathExtension.isEmpty ? "mp4" : url.pathExtension.lowercased()
            let outURL = Self.uniqueOutputURL(near: url, suffix: "_coupe", ext: ext)
            args += ["-c", "copy", "-avoid_negative_ts", "make_zero", outURL.path]
            try await runProcess(executable: ffmpeg, arguments: args)
            let outBytes = FileTypeDetector.totalBytes(for: [outURL])
            return ConversionRecord(id: UUID(), date: Date(), sourceName: url.lastPathComponent, targetFormat: "Trim (copy)", inputBytes: inBytes, outputBytes: outBytes, outputPath: outURL.path, durationSec: Date().timeIntervalSince(start))
        } else if mode == "gif" {
            let mw = maxWidth ?? 720
            let outURL = Self.uniqueOutputURL(near: url, suffix: "_coupe", ext: "gif")
            let filter = "fps=15,scale='min(\(mw),iw)':-1:flags=lanczos,split[s0][s1];[s0]palettegen[p];[s1][p]paletteuse"
            args += ["-vf", filter, outURL.path]
            try await runProcess(executable: ffmpeg, arguments: args)
            let outBytes = FileTypeDetector.totalBytes(for: [outURL])
            return ConversionRecord(id: UUID(), date: Date(), sourceName: url.lastPathComponent, targetFormat: "Trim GIF", inputBytes: inBytes, outputBytes: outBytes, outputPath: outURL.path, durationSec: Date().timeIntervalSince(start))
        } else {
            let codec = (mode == "hevc") ? "hevc_videotoolbox" : "h264_videotoolbox"
            let outURL = Self.uniqueOutputURL(near: url, suffix: "_coupe", ext: "mp4")
            if let mw = maxWidth {
                args += ["-vf", "scale='min(\(mw),iw)':-2"]
            }
            args += ["-c:v", codec, "-q:v", "70"]
            if codec == "hevc_videotoolbox" { args += ["-tag:v", "hvc1"] }
            args += ["-c:a", "aac_at", "-b:a", "128k", "-movflags", "+faststart", outURL.path]
            try await runProcess(executable: ffmpeg, arguments: args)
            let outBytes = FileTypeDetector.totalBytes(for: [outURL])
            return ConversionRecord(id: UUID(), date: Date(), sourceName: url.lastPathComponent, targetFormat: mode == "hevc" ? "Trim HEVC" : "Trim MP4", inputBytes: inBytes, outputBytes: outBytes, outputPath: outURL.path, durationSec: Date().timeIntervalSince(start))
        }
    }

    /// Détecte les coupes de plans d'une vidéo (timestamps en secondes) via FFmpeg `select=gt(scene,0.32)`.
    func detectVideoSceneCuts(url: URL) async -> [Double] {
        guard let ffmpeg = Self.ffmpegURL else { return [] }
        return await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .utility).async {
                let proc = Process()
                proc.executableURL = ffmpeg
                proc.arguments = [
                    "-i", url.path,
                    "-vf", "select='gt(scene,0.32)',showinfo",
                    "-f", "null", "-"
                ]
                let errPipe = Pipe()
                proc.standardError = errPipe
                proc.standardOutput = FileHandle.nullDevice
                do {
                    try proc.run()
                    let data = errPipe.fileHandleForReading.readDataToEndOfFile()
                    proc.waitUntilExit()
                    let text = String(data: data, encoding: .utf8) ?? ""
                    var cuts: [Double] = []
                    if let regex = try? NSRegularExpression(pattern: "pts_time:([0-9]+\\.?[0-9]*)") {
                        let ns = text as NSString
                        for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                            if let t = Double(ns.substring(with: m.range(at: 1))), t > 0.25 {
                                cuts.append(t)
                            }
                        }
                    }
                    cont.resume(returning: cuts)
                } catch {
                    cont.resume(returning: [])
                }
            }
        }
    }

    /// Upload anonyme en streaming disque sur gofile.io (RAM constante < 4 Mo, nom nettoyé contre injection MIME).
    private func uploadToGofile(fileURL: URL) async throws -> String {
        let endpoint = URL(string: "https://upload.gofile.io/uploadfile")!
        let boundary = "Boundary-\(UUID().uuidString)"
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 300

        let safeName = fileURL.lastPathComponent
            .replacingOccurrences(of: "\"", with: "_")
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")

        let tmpBody = FileManager.default.temporaryDirectory.appendingPathComponent("mring_gofile_\(UUID().uuidString).tmp")
        defer { try? FileManager.default.removeItem(at: tmpBody) }

        FileManager.default.createFile(atPath: tmpBody.path, contents: nil)
        let writer = try FileHandle(forWritingTo: tmpBody)
        let reader = try FileHandle(forReadingFrom: fileURL)
        defer {
            try? writer.close()
            try? reader.close()
        }

        writer.write("--\(boundary)\r\n".data(using: .utf8)!)
        writer.write("Content-Disposition: form-data; name=\"file\"; filename=\"\(safeName)\"\r\n".data(using: .utf8)!)
        writer.write("Content-Type: application/octet-stream\r\n\r\n".data(using: .utf8)!)
        while true {
            let chunk = reader.readData(ofLength: 512 * 1024)
            if chunk.isEmpty { break }
            writer.write(chunk)
        }
        writer.write("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        try writer.close()

        let (data, response) = try await URLSession.shared.upload(for: req, fromFile: tmpBody)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw ConversionError.processFailed("Envoi Gofile refusé.")
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let d = json["data"] as? [String: Any],
              let page = d["downloadPage"] as? String else {
            throw ConversionError.processFailed("Réponse Gofile inattendue.")
        }
        return page
    }

    private func convertVideoProRes(url: URL, profile: String, onFraction: (@Sendable (Double) -> Void)? = nil) async throws -> URL {
        guard let ffmpeg = Self.ffmpegURL else { throw ConversionError.missingFFmpeg }
        let outURL = Self.uniqueOutputURL(near: url, suffix: "_prores", ext: "mov")
        let asset = AVURLAsset(url: url)
        let durationSec = max(0.5, (try? await asset.load(.duration).seconds) ?? 30.0)
        let args = ["-y", "-hwaccel", "videotoolbox", "-i", url.path, "-c:v", "prores_videotoolbox", "-profile:v", profile, "-c:a", "pcm_s16le", outURL.path]
        try await runFFmpegWithProgress(ffmpeg: ffmpeg, arguments: args, durationSec: durationSec, onFraction: onFraction)
        return outURL
    }

    private func convertVideoGIF(url: URL, maxWidth: Int) async throws -> URL {
        guard let ffmpeg = Self.ffmpegURL else { throw ConversionError.missingFFmpeg }
        let outURL = Self.uniqueOutputURL(near: url, ext: "gif")
        let filter = "fps=15,scale='min(\(maxWidth),iw)':-1:flags=lanczos,split[s0][s1];[s0]palettegen[p];[s1][p]paletteuse"
        let args = ["-y", "-i", url.path, "-vf", filter, outURL.path]
        try await runProcess(executable: ffmpeg, arguments: args)
        return outURL
    }

    private func extractAudioFFmpeg(url: URL, ext: String, bitrateKbps: Int) async throws -> URL {
        guard let ffmpeg = Self.ffmpegURL else { throw ConversionError.missingFFmpeg }
        let outURL = Self.uniqueOutputURL(near: url, ext: ext)
        let args: [String]
        if ext == "wav" {
            args = ["-y", "-i", url.path, "-vn", "-c:a", "pcm_s24le", outURL.path]
        } else if ext == "mp3" {
            args = ["-y", "-i", url.path, "-vn", "-c:a", "libmp3lame", "-b:a", "\(bitrateKbps)k", outURL.path]
        } else {
            args = ["-y", "-i", url.path, "-vn", "-c:a", "aac_at", "-b:a", "\(bitrateKbps)k", outURL.path]
        }
        try await runProcess(executable: ffmpeg, arguments: args)
        return outURL
    }

    private func muteVideoFFmpeg(url: URL) async throws -> URL {
        guard let ffmpeg = Self.ffmpegURL else { throw ConversionError.missingFFmpeg }
        let ext = url.pathExtension.isEmpty ? "mp4" : url.pathExtension.lowercased()
        let outURL = Self.uniqueOutputURL(near: url, suffix: "_muet", ext: ext)
        let args = ["-y", "-i", url.path, "-c:v", "copy", "-an", outURL.path]
        try await runProcess(executable: ffmpeg, arguments: args)
        return outURL
    }

    private func extractVideoFrame(url: URL) throws -> URL {
        let asset = AVURLAsset(url: url)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        let cg = try gen.copyCGImage(at: CMTime(seconds: 0.5, preferredTimescale: 600), actualTime: nil)
        let outURL = Self.uniqueOutputURL(near: url, suffix: "_frame", ext: "png")
        guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw ConversionError.encodingFailed("Impossible de créer le PNG.")
        }
        CGImageDestinationAddImage(dest, cg, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw ConversionError.encodingFailed("Écriture PNG échouée.")
        }
        return outURL
    }

    private func convertAudioFFmpeg(url: URL, ext: String, codecArgs: [String]) async throws -> URL {
        guard let ffmpeg = Self.ffmpegURL else { throw ConversionError.missingFFmpeg }
        let outURL = Self.uniqueOutputURL(near: url, ext: ext)
        let args = ["-y", "-i", url.path, "-vn"] + codecArgs + [outURL.path]
        try await runProcess(executable: ffmpeg, arguments: args)
        return outURL
    }

    // MARK: - PDF, OCR, ZIP

    func mergeImagesToPDF(urls: [URL]) throws -> URL {
        // Ordre du Finder (par nom, « 2 » avant « 10 »), quel que soit l'ordre de la sélection.
        let urls = urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        guard let first = urls.first else { throw ConversionError.encodingFailed("Aucun fichier.") }
        let doc = PDFDocument()
        var pageIndex = 0
        for url in urls {
            autoreleasepool {
                if url.pathExtension.lowercased() == "pdf" {
                    guard let source = try? PDFTools.open(url) else { return }
                    for i in 0..<source.pageCount {
                        guard let page = source.page(at: i)?.copy() as? PDFPage else { continue }
                        doc.insert(page, at: pageIndex)
                        pageIndex += 1
                    }
                } else if let img = NSImage(contentsOf: url), let page = PDFPage(image: img) {
                    doc.insert(page, at: pageIndex)
                    pageIndex += 1
                }
            }
        }
        guard pageIndex > 0 else { throw ConversionError.unreadableSource(first.lastPathComponent) }
        let outURL = Self.uniqueOutputURL(near: first, suffix: urls.count > 1 ? L.t("pdf.suffix.merged") : "", ext: "pdf")
        guard doc.write(to: outURL) else { throw ConversionError.encodingFailed("Écriture PDF échouée.") }
        return outURL
    }

    private func performOCR(urls: [URL]) throws -> String {
        var chunks: [String] = []
        for url in urls {
            try autoreleasepool {
                let req = VNRecognizeTextRequest()
                req.recognitionLevel = .accurate
                req.recognitionLanguages = ["fr-FR", "en-US", "es-ES", "it-IT"]
                let handler = VNImageRequestHandler(url: url, options: [:])
                try handler.perform([req])
                let lines = (req.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                if !lines.isEmpty {
                    chunks.append(lines.joined(separator: "\n"))
                }
            }
        }
        return chunks.joined(separator: "\n\n")
    }

    private func makeCleanZip(urls: [URL]) async throws -> URL {
        guard let first = urls.first else { throw ConversionError.encodingFailed("Aucun fichier.") }
        let outURL = Self.uniqueOutputURL(near: first, ext: "zip")
        let zipExe = URL(fileURLWithPath: "/usr/bin/zip")
        var args = ["-r", "-X", "-j", outURL.path]
        args += urls.map { $0.path }
        args += ["-x", "*.DS_Store", "*__MACOSX*"]
        try await runProcess(executable: zipExe, arguments: args)
        return outURL
    }

    /// Exécution FFmpeg avec suivi temps réel (`-progress pipe:1`, 0 deadlock sur stderr).
    private func runFFmpegWithProgress(
        ffmpeg: URL,
        arguments: [String],
        durationSec: Double,
        onFraction: (@Sendable (Double) -> Void)?
    ) async throws {
        guard let onFraction else {
            try await runProcess(executable: ffmpeg, arguments: arguments)
            return
        }
        let fullArgs = ["-nostats", "-progress", "pipe:1"] + arguments
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = ffmpeg
                proc.arguments = fullArgs
                let outPipe = Pipe()
                let errPipe = Pipe()
                proc.standardOutput = outPipe
                proc.standardError = errPipe

                // Drain stderr en parallèle (empêche tout deadlock si stderr > 64 Ko)
                var errData = Data()
                let errLock = NSLock()
                errPipe.fileHandleForReading.readabilityHandler = { h in
                    let chunk = h.availableData
                    if chunk.isEmpty {
                        h.readabilityHandler = nil
                        return
                    }
                    errLock.lock()
                    if errData.count < 64 * 1024 { errData.append(chunk) }
                    errLock.unlock()
                }

                // Parse `out_time_us=` en streaming pour mettre à jour la barre de progression en temps réel
                var outBuf = ""
                let totalUs = max(1.0, durationSec * 1_000_000.0)
                var lastReport = CFAbsoluteTimeGetCurrent()
                outPipe.fileHandleForReading.readabilityHandler = { h in
                    let chunk = h.availableData
                    if chunk.isEmpty {
                        h.readabilityHandler = nil
                        return
                    }
                    guard let s = String(data: chunk, encoding: .utf8) else { return }
                    outBuf.append(s)
                    while let nl = outBuf.firstIndex(of: "\n") {
                        let line = String(outBuf[..<nl])
                        outBuf.removeSubrange(...nl)
                        if line.hasPrefix("out_time_us="),
                           let us = Double(line.dropFirst("out_time_us=".count)), us > 0 {
                            let now = CFAbsoluteTimeGetCurrent()
                            if now - lastReport >= 0.12 {
                                lastReport = now
                                onFraction(min(0.98, max(0.05, us / totalUs)))
                            }
                        }
                    }
                }

                do {
                    try proc.run()
                    proc.waitUntilExit()
                    outPipe.fileHandleForReading.readabilityHandler = nil
                    errPipe.fileHandleForReading.readabilityHandler = nil
                    if proc.terminationStatus == 0 {
                        cont.resume()
                    } else {
                        errLock.lock()
                        let msg = String(data: errData, encoding: .utf8)?.split(separator: "\n").last.map(String.init) ?? "Code \(proc.terminationStatus)"
                        errLock.unlock()
                        cont.resume(throwing: ConversionError.processFailed(msg))
                    }
                } catch {
                    outPipe.fileHandleForReading.readabilityHandler = nil
                    errPipe.fileHandleForReading.readabilityHandler = nil
                    cont.resume(throwing: error)
                }
            }
        }
    }

    /// Exécution sécurisée sans shell (zéro injection possible, drain asynchrone sans deadlock sur stderr).
    private func runProcess(executable: URL, arguments: [String]) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = executable
                proc.arguments = arguments
                let errPipe = Pipe()
                proc.standardError = errPipe
                proc.standardOutput = FileHandle.nullDevice

                var errData = Data()
                let errLock = NSLock()
                errPipe.fileHandleForReading.readabilityHandler = { h in
                    let chunk = h.availableData
                    if chunk.isEmpty {
                        h.readabilityHandler = nil
                        return
                    }
                    errLock.lock()
                    if errData.count < 64 * 1024 { errData.append(chunk) }
                    errLock.unlock()
                }

                do {
                    try proc.run()
                    proc.waitUntilExit()
                    errPipe.fileHandleForReading.readabilityHandler = nil
                    if proc.terminationStatus == 0 {
                        cont.resume()
                    } else {
                        errLock.lock()
                        let msg = String(data: errData, encoding: .utf8)?.split(separator: "\n").last.map(String.init) ?? "Code \(proc.terminationStatus)"
                        errLock.unlock()
                        cont.resume(throwing: ConversionError.processFailed(msg))
                    }
                } catch {
                    errPipe.fileHandleForReading.readabilityHandler = nil
                    cont.resume(throwing: error)
                }
            }
        }
    }
}
