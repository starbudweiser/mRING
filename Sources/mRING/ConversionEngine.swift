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

    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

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
    static func uniqueOutputURL(near source: URL, suffix: String = "", ext: String) -> URL {
        let dir = source.deletingLastPathComponent()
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

        // Conversion par fichier avec parallélisme borné (max 4 workers pour préserver la RAM)
        let total = urls.count
        let maxWorkers = min(4, max(2, ProcessInfo.processInfo.activeProcessorCount / 2))
        var records: [ConversionRecord] = []
        var completed = 0
        var lastError: String?

        onProgress(ConversionJobProgress(
            title: "\(petal.title) · \(L.t("wheel.filesCount", total))",
            subtitle: L.t("wheel.converting"),
            fraction: 0.05,
            isDone: false,
            isError: false
        ))

        // Traitement par vagues bornées
        var idx = 0
        while idx < total {
            let end = min(idx + maxWorkers, total)
            let batch = Array(urls[idx..<end])
            await withTaskGroup(of: Result<ConversionRecord, Error>.self) { group in
                for url in batch {
                    group.addTask {
                        do {
                            let rec = try await self.convertSingle(
                                url: url,
                                operation: op,
                                quality: quality,
                                maxWidth: maxWidth,
                                bitrateKbps: bitrate,
                                extraTag: extraTag
                            )
                            return .success(rec)
                        } catch {
                            return .failure(error)
                        }
                    }
                }
                for await res in group {
                    completed += 1
                    switch res {
                    case .success(let rec):
                        records.append(rec)
                    case .failure(let err):
                        lastError = err.localizedDescription
                    }
                    let frac = Double(completed) / Double(total)
                    onProgress(ConversionJobProgress(
                        title: "\(petal.title) (\(completed)/\(total))",
                        subtitle: lastError ?? (records.last?.sourceName ?? ""),
                        fraction: frac,
                        isDone: completed == total,
                        isError: lastError != nil && records.isEmpty
                    ))
                }
            }
            idx = end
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
        extraTag: String?
    ) async throws -> ConversionRecord {
        let start = Date()
        let inBytes = FileTypeDetector.totalBytes(for: [url])
        let outURL: URL
        let formatLabel: String

        switch operation {
        case .imageJPG:
            outURL = try convertImageNative(url: url, utType: .jpeg, ext: "jpg", quality: quality, maxWidth: maxWidth, stripMeta: false, stripGPSOnly: false, bitDepth16: false, colorSpace: nil)
            formatLabel = "JPG"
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
            outURL = try await convertVideoFFmpeg(url: url, codec: "h264_videotoolbox", ext: "mp4", maxWidth: maxWidth, targetMB: nil)
            formatLabel = "MP4"
        case .videoHEVC:
            outURL = try await convertVideoFFmpeg(url: url, codec: "hevc_videotoolbox", ext: "mp4", maxWidth: maxWidth, targetMB: nil)
            formatLabel = "HEVC"
        case .videoProRes:
            let profile = (extraTag == "lt") ? "1" : "0"
            outURL = try await convertVideoProRes(url: url, profile: profile)
            formatLabel = "ProRes"
        case .videoUnder25MB:
            let mb = Double(extraTag ?? "25") ?? 25.0
            outURL = try await convertVideoFFmpeg(url: url, codec: "hevc_videotoolbox", ext: "mp4", maxWidth: maxWidth ?? 1280, targetMB: mb)
            formatLabel = "< \(Int(mb)) Mo"
        case .videoGIF:
            outURL = try await convertVideoGIF(url: url, maxWidth: maxWidth ?? 720)
            formatLabel = "GIF"
        case .videoExtractAudio:
            let audioExt = (extraTag == "wav") ? "wav" : "m4a"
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
        case .audioNormalizeLUFS:
            let lufs = extraTag ?? "-14"
            outURL = try await convertAudioFFmpeg(url: url, ext: "m4a", codecArgs: ["-af", "loudnorm=I=\(lufs):TP=-1.5:LRA=11", "-c:a", "aac_at", "-b:a", "192k"])
            formatLabel = "\(lufs) LUFS"
        case .audioMono:
            outURL = try await convertAudioFFmpeg(url: url, ext: "m4a", codecArgs: ["-ac", "1", "-c:a", "aac_at", "-b:a", "128k"])
            formatLabel = "Mono"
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
                guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else {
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
                        kCGImageSourceThumbnailMaxPixelSize: mw
                    ]
                    guard let thumb = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else {
                        throw ConversionError.unreadableSource(url.lastPathComponent)
                    }
                    cgImage = thumb
                } else {
                    guard let full = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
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
        // Essai natif ImageIO si le système supporte l'encodeur (macOS 14+ supporte AVIF/WebP selon codecs)
        if let ut = UTType(filenameExtension: ext) {
            if let nativeOut = try? convertImageNative(url: url, utType: ut, ext: ext, quality: quality, maxWidth: maxWidth, stripMeta: false, stripGPSOnly: false, bitDepth16: false, colorSpace: nil) {
                return nativeOut
            }
        }
        guard let ffmpeg = Self.ffmpegURL else { throw ConversionError.missingFFmpeg }
        let outURL = Self.uniqueOutputURL(near: url, ext: ext)
        var args = ["-y", "-i", url.path]
        if let mw = maxWidth {
            args += ["-vf", "scale='min(\(mw),iw)':-2"]
        }
        if ext == "webp" {
            let q = Int((quality * 100).rounded())
            args += ["-c:v", "libwebp", "-quality", "\(q)", outURL.path]
        } else {
            let crf = max(12, min(48, Int(((1.0 - quality) * 50).rounded())))
            args += ["-c:v", "libaom-av1", "-still-picture", "1", "-crf", "\(crf)", outURL.path]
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

    // MARK: - Vidéo / Audio (VideoToolbox & AudioToolbox via FFmpeg)

    private func convertVideoFFmpeg(url: URL, codec: String, ext: String, maxWidth: Int?, targetMB: Double?) async throws -> URL {
        guard let ffmpeg = Self.ffmpegURL else { throw ConversionError.missingFFmpeg }
        let outURL = Self.uniqueOutputURL(near: url, ext: ext)
        var args = ["-y", "-i", url.path]
        if let mw = maxWidth {
            args += ["-vf", "scale='min(\(mw),iw)':-2"]
        }
        args += ["-c:v", codec]

        if let targetMB {
            let asset = AVURLAsset(url: url)
            let dur = (try? await asset.load(.duration).seconds) ?? 30.0
            let safeDur = max(1.0, dur)
            let totalKbps = Int((targetMB * 8192.0 * 0.90) / safeDur)
            let videoKbps = max(350, totalKbps - 128)
            args += ["-b:v", "\(videoKbps)k", "-maxrate", "\(Int(Double(videoKbps) * 1.2))k", "-bufsize", "\(videoKbps * 2)k"]
        } else {
            args += ["-q:v", "65"]
        }
        if codec == "hevc_videotoolbox" {
            args += ["-tag:v", "hvc1"]
        }
        args += ["-c:a", "aac_at", "-b:a", "128k", "-movflags", "+faststart", outURL.path]
        try await runProcess(executable: ffmpeg, arguments: args)
        return outURL
    }

    private func convertVideoProRes(url: URL, profile: String) async throws -> URL {
        guard let ffmpeg = Self.ffmpegURL else { throw ConversionError.missingFFmpeg }
        let outURL = Self.uniqueOutputURL(near: url, suffix: "_prores", ext: "mov")
        let args = ["-y", "-i", url.path, "-c:v", "prores_videotoolbox", "-profile:v", profile, "-c:a", "pcm_s16le", outURL.path]
        try await runProcess(executable: ffmpeg, arguments: args)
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

    private func mergeImagesToPDF(urls: [URL]) throws -> URL {
        guard let first = urls.first else { throw ConversionError.encodingFailed("Aucun fichier.") }
        let doc = PDFDocument()
        var pageIndex = 0
        for url in urls {
            autoreleasepool {
                if let img = NSImage(contentsOf: url), let page = PDFPage(image: img) {
                    doc.insert(page, at: pageIndex)
                    pageIndex += 1
                }
            }
        }
        guard pageIndex > 0 else { throw ConversionError.unreadableSource(first.lastPathComponent) }
        let outURL = Self.uniqueOutputURL(near: first, ext: "pdf")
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

    /// Exécution sécurisée sans shell (zéro injection possible).
    private func runProcess(executable: URL, arguments: [String]) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = executable
                proc.arguments = arguments
                let errPipe = Pipe()
                proc.standardError = errPipe
                proc.standardOutput = FileHandle.nullDevice
                do {
                    try proc.run()
                    proc.waitUntilExit()
                    if proc.terminationStatus == 0 {
                        cont.resume()
                    } else {
                        let data = errPipe.fileHandleForReading.readDataToEndOfFile()
                        let msg = String(data: data, encoding: .utf8)?.split(separator: "\n").last.map(String.init) ?? "Code \(proc.terminationStatus)"
                        cont.resume(throwing: ConversionError.processFailed(msg))
                    }
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }
}
