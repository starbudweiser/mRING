import Foundation
import UniformTypeIdentifiers

enum MediaKind: String, Codable, CaseIterable, Identifiable {
    case image, raw, video, audio, pdf, sequence, mixed
    var id: String { rawValue }

    var labelKey: String { "type.\(rawValue)" }
}

enum WheelMode: String, Codable, CaseIterable, Identifiable {
    case convert, tools, actions
    var id: String { rawValue }

    var labelKey: String { "mode.\(rawValue)" }
    var shortBadge: String { L.t("badge.\(rawValue)") }
}

enum WheelSkin: String, Codable, CaseIterable, Identifiable {
    case petales, anneau, orbital, instrument
    var id: String { rawValue }
    var labelKey: String { "skin.\(rawValue)" }
}

enum WheelPalette: String, Codable, CaseIterable, Identifiable {
    case socle, mat, chaud, froid, pastel
    var id: String { rawValue }
    var labelKey: String { "pal.\(rawValue)" }
}

enum LabelLayout: String, Codable, CaseIterable, Identifiable {
    case curved, horizontal
    var id: String { rawValue }
    var labelKey: String { "lbl.\(rawValue)" }
}

enum WheelAnimation: String, Codable, CaseIterable, Identifiable {
    case cascade, bloom, wave, iris, none
    var id: String { rawValue }
    var labelKey: String { "anim.\(rawValue)" }
}

enum RightClickTrigger: String, Codable, CaseIterable, Identifiable {
    case plainRight, combined, ctrlRight, optRight, cmdRight
    var id: String { rawValue }
    var labelKey: String { "settings.triggerMode.\(rawValue)" }

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        if raw == "shiftRight" {
            self = .ctrlRight
        } else {
            self = RightClickTrigger(rawValue: raw) ?? .plainRight
        }
    }
}

enum PresenceMode: String, Codable, CaseIterable, Identifiable {
    case menuBarOnly, dockOnly, both
    var id: String { rawValue }
    var labelKey: String { "settings.presence.\(rawValue)" }
}

enum ProgressDisplayStyle: String, Codable, CaseIterable, Identifiable {
    case topCenter, topRight, bottomCenter, finderIcon
    var id: String { rawValue }
    var labelKey: String { "progress.\(rawValue)" }
}

enum ActionOperation: String, Codable, Equatable {
    // Images & RAW
    case imageJPG, imagePNG, imageWEBP, imageAVIF, imageHEIC, imageTIFF16, imagePDF, imageICO
    case imageHDRtoSDR
    case rawToDNG
    // Outils Image (directs & mini-fenêtres)
    case stripEXIF, stripGPS, resizeImage, ocrImage
    case imageRemoveBg, imageCrop, imageGradientFrame, imageAnnotate, imageLightAdjust, imageMaskFace
    // Vidéo
    case videoMP4, videoHEVC, videoAV1, videoWEBM, videoProRes, videoGIF
    case videoExtractAudio, videoMute, videoFrame, videoUnder25MB, videoTrim
    // Audio
    case audioMP3, audioM4A, audioFLAC, audioOPUS, audioWAV, audioAIFF
    case audioNormalizeLUFS, audioMono, audioDenoise, audioFade
    // PDF
    case pdfUnlock, pdfImage, pdfCompress, pdfPages, pdfText
    // Séquences EXR / DPX
    case seqMP4Rec709, seqProRes4444, seqPNG16, seqContactSheet, seqCheckMissing
    // Actions
    case archiveZIP, airDrop, copyPath, copyFile, moveToFolder, shareLink, mergePDF, openTerminal

    /// Indique si l'opération ouvre une mini-fenêtre interactive sous le curseur.
    var opensQuickPanel: Bool {
        switch self {
        case .imageRemoveBg, .imageCrop, .imageGradientFrame, .imageAnnotate,
             .imageLightAdjust, .imageMaskFace, .videoTrim:
            return true
        default:
            return false
        }
    }
}

struct FormatQualitySettings: Codable, Equatable {
    var jpgQuality: Int = 85       // 40...100
    var webpQuality: Int = 82      // 40...100
    var avifQuality: Int = 70      // 30...95
    var mp4Quality: Int = 72       // 30...95
    var hevcQuality: Int = 68      // 30...95
    var av1Quality: Int = 66       // 30...95
    var webmQuality: Int = 68      // 30...95
    var mp3Bitrate: Int = 192      // 96 / 128 / 192 / 256 / 320
    var m4aBitrate: Int = 256      // 96 / 128 / 192 / 256 / 320
    var opusBitrate: Int = 128     // 64 / 96 / 128 / 192

    init() {}

    func defaultQuality(for op: ActionOperation) -> Double? {
        switch op {
        case .imageJPG:  return Double(jpgQuality) / 100.0
        case .imageWEBP: return Double(webpQuality) / 100.0
        case .imageAVIF: return Double(avifQuality) / 100.0
        case .videoMP4:  return Double(mp4Quality) / 100.0
        case .videoHEVC: return Double(hevcQuality) / 100.0
        case .videoAV1:  return Double(av1Quality) / 100.0
        case .videoWEBM: return Double(webmQuality) / 100.0
        default: return nil
        }
    }

    func defaultBitrate(for op: ActionOperation) -> Int? {
        switch op {
        case .audioMP3:  return mp3Bitrate
        case .audioM4A:  return m4aBitrate
        case .audioOPUS: return opusBitrate
        default: return nil
        }
    }

    func adjustedRatio(base: Double, for op: ActionOperation) -> Double {
        switch op {
        case .imageJPG:  return max(0.04, min(0.95, base * (Double(jpgQuality) / 85.0)))
        case .imageWEBP: return max(0.03, min(0.90, base * (Double(webpQuality) / 82.0)))
        case .imageAVIF: return max(0.02, min(0.85, base * (Double(avifQuality) / 70.0)))
        case .videoMP4:  return max(0.05, min(0.95, base * (Double(mp4Quality) / 72.0)))
        case .videoHEVC: return max(0.04, min(0.90, base * (Double(hevcQuality) / 68.0)))
        case .videoAV1:  return max(0.03, min(0.85, base * (Double(av1Quality) / 66.0)))
        case .videoWEBM: return max(0.04, min(0.88, base * (Double(webmQuality) / 68.0)))
        case .audioMP3:  return max(0.04, min(0.60, base * (Double(mp3Bitrate) / 192.0)))
        case .audioM4A:  return max(0.04, min(0.60, base * (Double(m4aBitrate) / 256.0)))
        case .audioOPUS: return max(0.03, min(0.45, base * (Double(opusBitrate) / 128.0)))
        default: return base
        }
    }
}

struct SubPreset: Identifiable, Codable, Equatable {
    let id: String
    let label: String
    let quality: Double?
    let maxWidth: Int?
    let bitrateKbps: Int?
    let ratioEstimate: Double
    let extraTag: String?

    init(id: String, label: String, quality: Double? = nil, maxWidth: Int? = nil, bitrateKbps: Int? = nil, ratioEstimate: Double = 0.5, extraTag: String? = nil) {
        self.id = id
        self.label = label
        self.quality = quality
        self.maxWidth = maxWidth
        self.bitrateKbps = bitrateKbps
        self.ratioEstimate = ratioEstimate
        self.extraTag = extraTag
    }
}

struct WheelPetal: Identifiable, Codable, Equatable {
    let id: String
    let title: String
    let subtitle: String
    let operation: ActionOperation
    let dotHex: UInt32
    let defaultRatio: Double
    let defaultQuality: Double?
    let defaultMaxWidth: Int?
    let defaultBitrate: Int?
    let subPresets: [SubPreset]
}

struct WheelPack: Identifiable, Codable, Equatable {
    let id: String
    let nameKey: String
    let descKey: String
    let mode: WheelMode
    let mediaKind: MediaKind
    let petals: [WheelPetal]

    var name: String { L.t(nameKey) }
    var desc: String { L.t(descKey) }
}

struct WatchedFolder: Identifiable, Codable, Equatable {
    let id: UUID
    var path: String
    var sourceKind: MediaKind
    var targetOperation: ActionOperation
    var quality: Double
    var enabled: Bool
}

struct ConversionRecord: Identifiable, Codable, Equatable {
    let id: UUID
    let date: Date
    let sourceName: String
    let targetFormat: String
    let inputBytes: Int64
    let outputBytes: Int64
    let outputPath: String
    let durationSec: Double
}

struct AppSettings: Codable, Equatable {
    var themeMode: AppThemeMode = .dark
    var cornerRadius: Double = 14
    var skin: WheelSkin = .petales
    var palette: WheelPalette = .socle
    var labelLayout: LabelLayout = .curved
    var wheelAnimation: WheelAnimation = .cascade
    var activePackID: String = "equilibre"
    var rightClickTrigger: RightClickTrigger = .plainRight
    var excludedBundleIDs: [String] = [
        "com.adobe.AfterEffects",
        "com.adobe.Photoshop",
        "org.blenderfoundation.blender"
    ]
    var watchedFolders: [WatchedFolder] = []
    var presenceMode: PresenceMode = .both
    var isPaused: Bool = false
    var autoUpdate: Bool = true
    var formatQuality: FormatQualitySettings = FormatQualitySettings()
    var hasConfirmedGofileWarning: Bool = false
    var legibleFont: Bool = false
    var interfaceZoom: Double = 1.0
    var progressStyle: ProgressDisplayStyle = .topCenter
    var modelsFolderPath: String = ""

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        themeMode = (try? c.decode(AppThemeMode.self, forKey: .themeMode)) ?? .dark
        cornerRadius = (try? c.decode(Double.self, forKey: .cornerRadius)) ?? 14
        skin = (try? c.decode(WheelSkin.self, forKey: .skin)) ?? .petales
        palette = (try? c.decode(WheelPalette.self, forKey: .palette)) ?? .socle
        labelLayout = (try? c.decode(LabelLayout.self, forKey: .labelLayout)) ?? .curved
        wheelAnimation = (try? c.decode(WheelAnimation.self, forKey: .wheelAnimation)) ?? .cascade
        activePackID = (try? c.decode(String.self, forKey: .activePackID)) ?? "equilibre"
        rightClickTrigger = (try? c.decode(RightClickTrigger.self, forKey: .rightClickTrigger)) ?? .plainRight
        excludedBundleIDs = (try? c.decode([String].self, forKey: .excludedBundleIDs)) ?? [
            "com.adobe.AfterEffects", "com.adobe.Photoshop", "org.blenderfoundation.blender"
        ]
        watchedFolders = (try? c.decode([WatchedFolder].self, forKey: .watchedFolders)) ?? []
        presenceMode = (try? c.decode(PresenceMode.self, forKey: .presenceMode)) ?? .both
        isPaused = (try? c.decode(Bool.self, forKey: .isPaused)) ?? false
        autoUpdate = (try? c.decode(Bool.self, forKey: .autoUpdate)) ?? true
        formatQuality = (try? c.decode(FormatQualitySettings.self, forKey: .formatQuality)) ?? FormatQualitySettings()
        hasConfirmedGofileWarning = (try? c.decode(Bool.self, forKey: .hasConfirmedGofileWarning)) ?? false
        legibleFont = (try? c.decode(Bool.self, forKey: .legibleFont)) ?? false
        interfaceZoom = (try? c.decode(Double.self, forKey: .interfaceZoom)) ?? 1.0
        progressStyle = (try? c.decode(ProgressDisplayStyle.self, forKey: .progressStyle)) ?? .topCenter
        modelsFolderPath = (try? c.decode(String.self, forKey: .modelsFolderPath)) ?? ""
    }
}

enum BuiltinPacks {
    static var all: [WheelPack] { [
        // 1. CONVERTIR — Images (Équilibré)
        WheelPack(
            id: "equilibre",
            nameKey: "pack.equilibre.name",
            descKey: "pack.equilibre.desc",
            mode: .convert,
            mediaKind: .image,
            petals: [
                WheelPetal(id: "jpg", title: "JPG", subtitle: "Q 85", operation: .imageJPG, dotHex: 0xFF6B35, defaultRatio: 0.22, defaultQuality: 0.85, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "q95", label: "Q 95", quality: 0.95, ratioEstimate: 0.36),
                    SubPreset(id: "q80", label: "Q 80", quality: 0.80, ratioEstimate: 0.17),
                    SubPreset(id: "2048", label: "2048 px", quality: 0.85, maxWidth: 2048, ratioEstimate: 0.12),
                    SubPreset(id: "sdr", label: "HDR→SDR", quality: 0.88, ratioEstimate: 0.24, extraTag: "sdr")
                ]),
                WheelPetal(id: "webp", title: "WEBP", subtitle: "Q 82", operation: .imageWEBP, dotHex: 0x30D158, defaultRatio: 0.14, defaultQuality: 0.82, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "q90", label: "Q 90", quality: 0.90, ratioEstimate: 0.20),
                    SubPreset(id: "q75", label: "Q 75", quality: 0.75, ratioEstimate: 0.10),
                    SubPreset(id: "lossless", label: L.t("p.lossless"), quality: 1.0, ratioEstimate: 0.65)
                ]),
                WheelPetal(id: "avif", title: "AVIF", subtitle: "Q 70", operation: .imageAVIF, dotHex: 0x5E5CE6, defaultRatio: 0.09, defaultQuality: 0.70, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "q85", label: "Q 85", quality: 0.85, ratioEstimate: 0.14),
                    SubPreset(id: "q65", label: "Q 65", quality: 0.65, ratioEstimate: 0.07),
                    SubPreset(id: "1080", label: "1080 px", quality: 0.70, maxWidth: 1080, ratioEstimate: 0.04)
                ]),
                WheelPetal(id: "png", title: "PNG", subtitle: L.t("p.optimized"), operation: .imagePNG, dotHex: 0x30B0C7, defaultRatio: 0.65, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "orig", label: L.t("p.original"), ratioEstimate: 0.65),
                    SubPreset(id: "2048", label: "2048 px", maxWidth: 2048, ratioEstimate: 0.35),
                    SubPreset(id: "1080", label: "1080 px", maxWidth: 1080, ratioEstimate: 0.18)
                ]),
                WheelPetal(id: "heic", title: "HEIC", subtitle: "Apple", operation: .imageHEIC, dotHex: 0xBF5AF2, defaultRatio: 0.15, defaultQuality: 0.82, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "q90", label: "Q 90", quality: 0.90, ratioEstimate: 0.22),
                    SubPreset(id: "q75", label: "Q 75", quality: 0.75, ratioEstimate: 0.11)
                ]),
                WheelPetal(id: "pdf", title: "PDF", subtitle: "Page", operation: .imagePDF, dotHex: 0xFF9F0A, defaultRatio: 0.40, defaultQuality: 0.85, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "single", label: L.t("p.fit"), ratioEstimate: 0.40),
                    SubPreset(id: "merge", label: L.t("p.merge"), ratioEstimate: 0.40, extraTag: "merge")
                ])
            ]
        ),
        // 2. CONVERTIR — RAW
        WheelPack(
            id: "photo",
            nameKey: "pack.photo.name",
            descKey: "pack.photo.desc",
            mode: .convert,
            mediaKind: .raw,
            petals: [
                WheelPetal(id: "dng", title: "DNG", subtitle: L.t("p.lossless"), operation: .rawToDNG, dotHex: 0xFF6B35, defaultRatio: 0.58, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "lossless", label: L.t("p.lossless"), ratioEstimate: 0.58, extraTag: "lossless"),
                    SubPreset(id: "fullprev", label: L.t("p.fullPreview"), ratioEstimate: 0.64, extraTag: "full"),
                    SubPreset(id: "fast", label: L.t("p.fast"), ratioEstimate: 0.54, extraTag: "fast")
                ]),
                WheelPetal(id: "tiff16", title: "TIFF 16b", subtitle: L.t("p.edit"), operation: .imageTIFF16, dotHex: 0x30B0C7, defaultRatio: 1.90, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "p3", label: "Display P3", ratioEstimate: 1.85, extraTag: "p3"),
                    SubPreset(id: "srgb", label: "sRGB 16b", ratioEstimate: 1.85, extraTag: "srgb")
                ]),
                WheelPetal(id: "jpg95", title: "JPG 95", subtitle: L.t("p.print"), operation: .imageJPG, dotHex: 0x30D158, defaultRatio: 0.16, defaultQuality: 0.95, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "srgb", label: "sRGB", quality: 0.95, ratioEstimate: 0.16),
                    SubPreset(id: "q85", label: "Q 85", quality: 0.85, ratioEstimate: 0.10)
                ]),
                WheelPetal(id: "client", title: L.t("p.client"), subtitle: "2048 px", operation: .imageJPG, dotHex: 0x5E5CE6, defaultRatio: 0.04, defaultQuality: 0.86, defaultMaxWidth: 2048, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "2048", label: "2048 px", quality: 0.86, maxWidth: 2048, ratioEstimate: 0.04),
                    SubPreset(id: "1600", label: "1600 px", quality: 0.84, maxWidth: 1600, ratioEstimate: 0.03)
                ]),
                WheelPetal(id: "nogps", title: L.t("p.noGPS"), subtitle: L.t("p.private"), operation: .stripGPS, dotHex: 0xBF5AF2, defaultRatio: 0.98, defaultQuality: 0.92, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "gps", label: L.t("p.gpsOnly"), ratioEstimate: 0.98, extraTag: "gps"),
                    SubPreset(id: "all", label: L.t("p.allEXIF"), ratioEstimate: 0.97, extraTag: "all")
                ]),
                WheelPetal(id: "pdf", title: L.t("p.sheet"), subtitle: "PDF", operation: .mergePDF, dotHex: 0xFF9F0A, defaultRatio: 0.25, defaultQuality: 0.85, defaultMaxWidth: 2048, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "a4", label: L.t("p.pdfBatch"), ratioEstimate: 0.25)
                ])
            ]
        ),
        // 3. CONVERTIR — Créateur Web
        WheelPack(
            id: "web",
            nameKey: "pack.web.name",
            descKey: "pack.web.desc",
            mode: .convert,
            mediaKind: .image,
            petals: [
                WheelPetal(id: "webp", title: "WEBP", subtitle: "Web 80 %", operation: .imageWEBP, dotHex: 0x30D158, defaultRatio: 0.12, defaultQuality: 0.80, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "1920", label: "1920 px", quality: 0.80, maxWidth: 1920, ratioEstimate: 0.09),
                    SubPreset(id: "1200", label: "1200 px", quality: 0.80, maxWidth: 1200, ratioEstimate: 0.05),
                    SubPreset(id: "800", label: "800 px", quality: 0.78, maxWidth: 800, ratioEstimate: 0.03)
                ]),
                WheelPetal(id: "avif", title: "AVIF", subtitle: L.t("p.ultraLight"), operation: .imageAVIF, dotHex: 0x5E5CE6, defaultRatio: 0.07, defaultQuality: 0.65, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "q65", label: "Q 65", quality: 0.65, ratioEstimate: 0.07),
                    SubPreset(id: "1200", label: "1200 px", quality: 0.65, maxWidth: 1200, ratioEstimate: 0.04)
                ]),
                WheelPetal(id: "jpg", title: "JPG", subtitle: "Social", operation: .imageJPG, dotHex: 0xFF6B35, defaultRatio: 0.15, defaultQuality: 0.84, defaultMaxWidth: 1920, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "og", label: "1200 px", quality: 0.84, maxWidth: 1200, ratioEstimate: 0.08),
                    SubPreset(id: "q85", label: "Q 85", quality: 0.85, ratioEstimate: 0.18)
                ]),
                WheelPetal(id: "png", title: "PNG", subtitle: "UI", operation: .imagePNG, dotHex: 0x30B0C7, defaultRatio: 0.45, defaultQuality: nil, defaultMaxWidth: 1200, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "2x", label: "1024 px", maxWidth: 1024, ratioEstimate: 0.30),
                    SubPreset(id: "1x", label: "512 px", maxWidth: 512, ratioEstimate: 0.15)
                ]),
                WheelPetal(id: "ico", title: "ICO", subtitle: "Favicon", operation: .imageICO, dotHex: 0xBF5AF2, defaultRatio: 0.02, defaultQuality: nil, defaultMaxWidth: 256, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "64", label: "64 px", maxWidth: 64, ratioEstimate: 0.01),
                    SubPreset(id: "256", label: "256 px", maxWidth: 256, ratioEstimate: 0.02)
                ]),
                WheelPetal(id: "exif", title: "EXIF ✕", subtitle: L.t("p.clean"), operation: .stripEXIF, dotHex: 0xFF9F0A, defaultRatio: 0.96, defaultQuality: 0.90, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "all", label: L.t("p.all"), ratioEstimate: 0.96)
                ])
            ]
        ),
        // 4. CONVERTIR — Vidéo
        WheelPack(
            id: "video",
            nameKey: "pack.video.name",
            descKey: "pack.video.desc",
            mode: .convert,
            mediaKind: .video,
            petals: [
                WheelPetal(id: "hevc", title: "HEVC", subtitle: "H.265 VT", operation: .videoHEVC, dotHex: 0x30D158, defaultRatio: 0.18, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "orig", label: L.t("p.original"), ratioEstimate: 0.18),
                    SubPreset(id: "1080", label: "1080p", maxWidth: 1920, ratioEstimate: 0.10),
                    SubPreset(id: "720", label: "720p", maxWidth: 1280, ratioEstimate: 0.06),
                    SubPreset(id: "trim", label: L.t("p.trim"), ratioEstimate: 0.18, extraTag: "trim")
                ]),
                WheelPetal(id: "mp4", title: "MP4", subtitle: "H.264 VT", operation: .videoMP4, dotHex: 0xFF6B35, defaultRatio: 0.25, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "orig", label: L.t("p.original"), ratioEstimate: 0.25),
                    SubPreset(id: "1080", label: "1080p", maxWidth: 1920, ratioEstimate: 0.14),
                    SubPreset(id: "720", label: "720p", maxWidth: 1280, ratioEstimate: 0.08),
                    SubPreset(id: "trim", label: L.t("p.trim"), ratioEstimate: 0.25, extraTag: "trim")
                ]),
                WheelPetal(id: "av1", title: "AV1", subtitle: "Ultra", operation: .videoAV1, dotHex: 0x5E5CE6, defaultRatio: 0.13, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "orig", label: L.t("p.original"), ratioEstimate: 0.13),
                    SubPreset(id: "1080", label: "1080p", maxWidth: 1920, ratioEstimate: 0.08),
                    SubPreset(id: "trim", label: L.t("p.trim"), ratioEstimate: 0.13, extraTag: "trim")
                ]),
                WheelPetal(id: "webm", title: "WEBM", subtitle: "VP9 Web", operation: .videoWEBM, dotHex: 0x30B0C7, defaultRatio: 0.16, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "orig", label: L.t("p.original"), ratioEstimate: 0.16),
                    SubPreset(id: "1080", label: "1080p", maxWidth: 1920, ratioEstimate: 0.10),
                    SubPreset(id: "720", label: "720p", maxWidth: 1280, ratioEstimate: 0.06)
                ]),
                WheelPetal(id: "gif", title: "GIF", subtitle: "15 fps", operation: .videoGIF, dotHex: 0xBF5AF2, defaultRatio: 0.08, defaultQuality: nil, defaultMaxWidth: 720, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "720", label: "720 px", maxWidth: 720, ratioEstimate: 0.08),
                    SubPreset(id: "480", label: "480 px", maxWidth: 480, ratioEstimate: 0.04)
                ]),
                WheelPetal(id: "audio", title: "Audio", subtitle: "M4A / WAV", operation: .videoExtractAudio, dotHex: 0xFF9F0A, defaultRatio: 0.03, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: 192, subPresets: [
                    SubPreset(id: "m4a", label: "M4A", bitrateKbps: 192, ratioEstimate: 0.03, extraTag: "m4a"),
                    SubPreset(id: "wav", label: "WAV", ratioEstimate: 0.12, extraTag: "wav"),
                    SubPreset(id: "mp3", label: "MP3", bitrateKbps: 192, ratioEstimate: 0.04, extraTag: "mp3")
                ])
            ]
        ),
        // 5. CONVERTIR — Audio
        WheelPack(
            id: "audio",
            nameKey: "pack.audio.name",
            descKey: "pack.audio.desc",
            mode: .convert,
            mediaKind: .audio,
            petals: [
                WheelPetal(id: "mp3", title: "MP3", subtitle: "192 kbps", operation: .audioMP3, dotHex: 0xFF6B35, defaultRatio: 0.12, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: 192, subPresets: [
                    SubPreset(id: "320", label: "320k", bitrateKbps: 320, ratioEstimate: 0.18),
                    SubPreset(id: "192", label: "192k", bitrateKbps: 192, ratioEstimate: 0.12),
                    SubPreset(id: "128", label: "128k", bitrateKbps: 128, ratioEstimate: 0.08)
                ]),
                WheelPetal(id: "m4a", title: "M4A", subtitle: "AAC 256k", operation: .audioM4A, dotHex: 0x30D158, defaultRatio: 0.14, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: 256, subPresets: [
                    SubPreset(id: "256", label: "256k", bitrateKbps: 256, ratioEstimate: 0.14),
                    SubPreset(id: "128", label: "128k", bitrateKbps: 128, ratioEstimate: 0.08)
                ]),
                WheelPetal(id: "flac", title: "FLAC", subtitle: L.t("p.lossless"), operation: .audioFLAC, dotHex: 0x5E5CE6, defaultRatio: 0.55, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "l8", label: "Lv 8", ratioEstimate: 0.52),
                    SubPreset(id: "l5", label: "Lv 5", ratioEstimate: 0.56)
                ]),
                WheelPetal(id: "wav", title: "WAV", subtitle: "PCM 24b", operation: .audioWAV, dotHex: 0x30B0C7, defaultRatio: 1.0, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "24b", label: "24 bits", ratioEstimate: 1.0)
                ]),
                WheelPetal(id: "aiff", title: "AIFF", subtitle: "Apple PCM", operation: .audioAIFF, dotHex: 0xBF5AF2, defaultRatio: 1.0, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "24b", label: "24 bits", ratioEstimate: 1.0)
                ]),
                WheelPetal(id: "opus", title: "OPUS", subtitle: "128 kbps", operation: .audioOPUS, dotHex: 0xFF9F0A, defaultRatio: 0.07, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: 128, subPresets: [
                    SubPreset(id: "128", label: "128k", bitrateKbps: 128, ratioEstimate: 0.07),
                    SubPreset(id: "96", label: "96k", bitrateKbps: 96, ratioEstimate: 0.05)
                ])
            ]
        ),
        // PDF — déprotéger et convertir
        WheelPack(
            id: "pdf",
            nameKey: "pack.pdf.name",
            descKey: "pack.pdf.desc",
            mode: .convert,
            mediaKind: .pdf,
            petals: [
                WheelPetal(id: "unlock", title: L.t("p.unlock"), subtitle: L.t("p.keepText"), operation: .pdfUnlock, dotHex: 0xFF6B35, defaultRatio: 1.0, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "free", label: L.t("p.keepText"), ratioEstimate: 1.0)
                ]),
                WheelPetal(id: "flat", title: L.t("p.pdfImage"), subtitle: "200 dpi", operation: .pdfImage, dotHex: 0x30D158, defaultRatio: 1.5, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "200", label: "200 dpi", ratioEstimate: 1.5, extraTag: "200"),
                    SubPreset(id: "300", label: "300 dpi", ratioEstimate: 2.5, extraTag: "300"),
                    SubPreset(id: "150", label: "150 dpi", ratioEstimate: 1.0, extraTag: "150")
                ]),
                WheelPetal(id: "small", title: L.t("p.compress"), subtitle: "110 dpi", operation: .pdfCompress, dotHex: 0x5E5CE6, defaultRatio: 0.5, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "110", label: "110 dpi", ratioEstimate: 0.5, extraTag: "110"),
                    SubPreset(id: "80", label: "80 dpi", ratioEstimate: 0.3, extraTag: "80")
                ]),
                WheelPetal(id: "pages", title: "JPG", subtitle: L.t("p.perPage"), operation: .pdfPages, dotHex: 0x30B0C7, defaultRatio: 1.2, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "jpg", label: "JPG", ratioEstimate: 1.2, extraTag: "jpg"),
                    SubPreset(id: "png", label: "PNG", ratioEstimate: 3.0, extraTag: "png")
                ]),
                WheelPetal(id: "text", title: L.t("p.text"), subtitle: L.t("p.copy"), operation: .pdfText, dotHex: 0x0A84FF, defaultRatio: 0.01, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "copy", label: L.t("p.copy"), ratioEstimate: 0.01)
                ]),
                WheelPetal(id: "merge", title: L.t("p.merge"), subtitle: "1 PDF", operation: .mergePDF, dotHex: 0xBF5AF2, defaultRatio: 1.0, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "merge", label: "1 PDF", ratioEstimate: 1.0)
                ])
            ]
        ),
        // 6. CONVERTIR — Séquences EXR / DPX
        WheelPack(
            id: "sequence",
            nameKey: "pack.sequence.name",
            descKey: "pack.sequence.desc",
            mode: .convert,
            mediaKind: .sequence,
            petals: [
                WheelPetal(id: "seqmp4", title: "MP4", subtitle: "Rec.709", operation: .seqMP4Rec709, dotHex: 0xFF6B35, defaultRatio: 0.08, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "24", label: "24 ips", ratioEstimate: 0.08, extraTag: "24"),
                    SubPreset(id: "25", label: "25 ips", ratioEstimate: 0.08, extraTag: "25"),
                    SubPreset(id: "30", label: "30 ips", ratioEstimate: 0.08, extraTag: "30")
                ]),
                WheelPetal(id: "seqprores", title: "ProRes", subtitle: "4444", operation: .seqProRes4444, dotHex: 0xBF5AF2, defaultRatio: 0.45, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "24", label: "24 ips", ratioEstimate: 0.45, extraTag: "24"),
                    SubPreset(id: "25", label: "25 ips", ratioEstimate: 0.45, extraTag: "25")
                ]),
                WheelPetal(id: "seqpng", title: "PNG 16b", subtitle: "Frames", operation: .seqPNG16, dotHex: 0x30B0C7, defaultRatio: 0.60, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "sdr", label: "Rec.709", ratioEstimate: 0.60)
                ]),
                WheelPetal(id: "seqsheet", title: L.t("p.contactSheet"), subtitle: "4×4 PNG", operation: .seqContactSheet, dotHex: 0x30D158, defaultRatio: 0.02, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "4x4", label: "4×4", ratioEstimate: 0.02, extraTag: "4x4"),
                    SubPreset(id: "5x4", label: "5×4", ratioEstimate: 0.02, extraTag: "5x4")
                ]),
                WheelPetal(id: "seqmiss", title: L.t("p.missingFrames"), subtitle: L.t("p.check"), operation: .seqCheckMissing, dotHex: 0xFF9F0A, defaultRatio: 1.0, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "scan", label: L.t("p.scan"), ratioEstimate: 1.0)
                ])
            ]
        ),
        // 7. OUTILS (⌃) — Image
        WheelPack(
            id: "tools_image",
            nameKey: "pack.toolsImage.name",
            descKey: "pack.toolsImage.desc",
            mode: .tools,
            mediaKind: .image,
            petals: [
                WheelPetal(id: "rmbg", title: L.t("p.removeBg"), subtitle: "RMBG HD", operation: .imageRemoveBg, dotHex: 0xFF6B35, defaultRatio: 0.80, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "transparent", label: "PNG α", ratioEstimate: 0.80, extraTag: "transparent"),
                    SubPreset(id: "white", label: L.t("p.whiteBg"), ratioEstimate: 0.65, extraTag: "white"),
                    SubPreset(id: "studio", label: L.t("p.openPanel"), ratioEstimate: 0.80, extraTag: "panel")
                ]),
                WheelPetal(id: "crop", title: L.t("p.crop"), subtitle: L.t("p.panel"), operation: .imageCrop, dotHex: 0x30D158, defaultRatio: 0.70, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "free", label: L.t("p.free"), ratioEstimate: 0.70, extraTag: "free"),
                    SubPreset(id: "1x1", label: "1:1", ratioEstimate: 0.65, extraTag: "1:1"),
                    SubPreset(id: "16x9", label: "16:9", ratioEstimate: 0.65, extraTag: "16:9")
                ]),
                WheelPetal(id: "grad", title: L.t("p.gradient"), subtitle: L.t("p.frame"), operation: .imageGradientFrame, dotHex: 0x5E5CE6, defaultRatio: 0.90, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "panel", label: L.t("p.openPanel"), ratioEstimate: 0.90)
                ]),
                WheelPetal(id: "annot", title: L.t("p.annotate"), subtitle: L.t("p.arrows"), operation: .imageAnnotate, dotHex: 0xFF9F0A, defaultRatio: 0.95, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "panel", label: L.t("p.openPanel"), ratioEstimate: 0.95)
                ]),
                WheelPetal(id: "light", title: L.t("p.light"), subtitle: "CoreImage", operation: .imageLightAdjust, dotHex: 0x30B0C7, defaultRatio: 0.95, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "panel", label: L.t("p.openPanel"), ratioEstimate: 0.95)
                ]),
                WheelPetal(id: "face", title: L.t("p.maskFace"), subtitle: "Vision", operation: .imageMaskFace, dotHex: 0xBF5AF2, defaultRatio: 0.95, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "blur", label: L.t("p.blur"), ratioEstimate: 0.95, extraTag: "blur"),
                    SubPreset(id: "pixel", label: L.t("p.pixel"), ratioEstimate: 0.95, extraTag: "pixel")
                ]),
                WheelPetal(id: "ocr", title: "OCR", subtitle: L.t("p.text"), operation: .ocrImage, dotHex: 0x0A84FF, defaultRatio: 1.0, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "vision", label: "Vision OS", ratioEstimate: 1.0)
                ]),
                WheelPetal(id: "nogps", title: L.t("p.noGPS"), subtitle: "EXIF ✕", operation: .stripGPS, dotHex: 0x8E8E93, defaultRatio: 0.96, defaultQuality: 0.92, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "gps", label: L.t("p.gpsOnly"), ratioEstimate: 0.98, extraTag: "gps"),
                    SubPreset(id: "all", label: L.t("p.allEXIF"), ratioEstimate: 0.96, extraTag: "all")
                ])
            ]
        ),
        // 8. OUTILS (⌃) — Vidéo
        WheelPack(
            id: "tools_video",
            nameKey: "pack.toolsVideo.name",
            descKey: "pack.toolsVideo.desc",
            mode: .tools,
            mediaKind: .video,
            petals: [
                WheelPetal(id: "trim", title: L.t("p.trim"), subtitle: L.t("p.panel"), operation: .videoTrim, dotHex: 0xFF6B35, defaultRatio: 0.50, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "panel", label: L.t("p.openPanel"), ratioEstimate: 0.50)
                ]),
                WheelPetal(id: "u25", title: "< 25 MB", subtitle: L.t("p.send"), operation: .videoUnder25MB, dotHex: 0xFF9F0A, defaultRatio: 0.10, defaultQuality: nil, defaultMaxWidth: 1280, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "25m", label: "25 MB", ratioEstimate: 0.10, extraTag: "25"),
                    SubPreset(id: "10m", label: "10 MB", ratioEstimate: 0.05, extraTag: "10")
                ]),
                WheelPetal(id: "1080", title: "1080p", subtitle: "H.265 VT", operation: .videoHEVC, dotHex: 0x30D158, defaultRatio: 0.12, defaultQuality: nil, defaultMaxWidth: 1920, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "1080", label: "1080p", maxWidth: 1920, ratioEstimate: 0.12),
                    SubPreset(id: "720", label: "720p", maxWidth: 1280, ratioEstimate: 0.07)
                ]),
                WheelPetal(id: "prores", title: "ProRes", subtitle: "Proxy", operation: .videoProRes, dotHex: 0xBF5AF2, defaultRatio: 0.70, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "proxy", label: "Proxy", ratioEstimate: 0.70, extraTag: "proxy"),
                    SubPreset(id: "lt", label: "422 LT", ratioEstimate: 1.40, extraTag: "lt")
                ]),
                WheelPetal(id: "mute", title: L.t("p.mute"), subtitle: L.t("p.noAudio"), operation: .videoMute, dotHex: 0x5E5CE6, defaultRatio: 0.95, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "copy", label: L.t("p.instant"), ratioEstimate: 0.95)
                ]),
                WheelPetal(id: "frame", title: L.t("p.frameShot"), subtitle: "PNG", operation: .videoFrame, dotHex: 0x30B0C7, defaultRatio: 0.01, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "png", label: "PNG", ratioEstimate: 0.01)
                ]),
                WheelPetal(id: "audio", title: "Audio", subtitle: "M4A / WAV", operation: .videoExtractAudio, dotHex: 0x0A84FF, defaultRatio: 0.03, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: 192, subPresets: [
                    SubPreset(id: "m4a", label: "M4A", bitrateKbps: 192, ratioEstimate: 0.03, extraTag: "m4a"),
                    SubPreset(id: "wav", label: "WAV", ratioEstimate: 0.12, extraTag: "wav")
                ])
            ]
        ),
        // 9. OUTILS (⌃) — Audio
        WheelPack(
            id: "tools_audio",
            nameKey: "pack.toolsAudio.name",
            descKey: "pack.toolsAudio.desc",
            mode: .tools,
            mediaKind: .audio,
            petals: [
                WheelPetal(id: "lufs", title: "−14 LUFS", subtitle: "Norm.", operation: .audioNormalizeLUFS, dotHex: 0x30B0C7, defaultRatio: 0.15, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: 192, subPresets: [
                    SubPreset(id: "14", label: "−14 LUFS", ratioEstimate: 0.15, extraTag: "-14"),
                    SubPreset(id: "16", label: "−16 LUFS", ratioEstimate: 0.15, extraTag: "-16"),
                    SubPreset(id: "23", label: "−23 LUFS", ratioEstimate: 0.15, extraTag: "-23")
                ]),
                WheelPetal(id: "denoise", title: L.t("p.denoise"), subtitle: "FFT", operation: .audioDenoise, dotHex: 0x30D158, defaultRatio: 0.25, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: 192, subPresets: [
                    SubPreset(id: "soft", label: L.t("p.soft"), ratioEstimate: 0.25, extraTag: "-20"),
                    SubPreset(id: "med", label: L.t("p.medium"), ratioEstimate: 0.25, extraTag: "-28"),
                    SubPreset(id: "strong", label: L.t("p.strong"), ratioEstimate: 0.25, extraTag: "-36")
                ]),
                WheelPetal(id: "fade", title: L.t("p.fade"), subtitle: "In / Out", operation: .audioFade, dotHex: 0xFF6B35, defaultRatio: 0.25, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: 192, subPresets: [
                    SubPreset(id: "0.5", label: "0,5 s", ratioEstimate: 0.25, extraTag: "0.5"),
                    SubPreset(id: "1.5", label: "1,5 s", ratioEstimate: 0.25, extraTag: "1.5"),
                    SubPreset(id: "3.0", label: "3,0 s", ratioEstimate: 0.25, extraTag: "3.0")
                ]),
                WheelPetal(id: "mono", title: "Mono", subtitle: L.t("p.channel1"), operation: .audioMono, dotHex: 0xBF5AF2, defaultRatio: 0.50, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "mono", label: "Mix L+R", ratioEstimate: 0.50)
                ])
            ]
        ),
        // 10. ACTIONS (⌥) — Partage & rangement
        WheelPack(
            id: "partage",
            nameKey: "pack.partage.name",
            descKey: "pack.partage.desc",
            mode: .actions,
            mediaKind: .mixed,
            petals: [
                WheelPetal(id: "zip", title: "ZIP", subtitle: L.t("p.cleanZip"), operation: .archiveZIP, dotHex: 0xFF6B35, defaultRatio: 0.85, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "clean", label: L.t("p.noDS"), ratioEstimate: 0.85)
                ]),
                WheelPetal(id: "airdrop", title: "AirDrop", subtitle: "Apple", operation: .airDrop, dotHex: 0x0A84FF, defaultRatio: 1.0, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "send", label: L.t("p.sendAction"), ratioEstimate: 1.0)
                ]),
                WheelPetal(id: "link", title: L.t("p.link"), subtitle: "Gofile", operation: .shareLink, dotHex: 0x30B0C7, defaultRatio: 1.0, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "gofile", label: "gofile.io", ratioEstimate: 1.0)
                ]),
                WheelPetal(id: "copyfile", title: L.t("p.copyFile"), subtitle: L.t("p.copy"), operation: .copyFile, dotHex: 0x30D158, defaultRatio: 1.0, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "file", label: L.t("p.file"), ratioEstimate: 1.0),
                    SubPreset(id: "path", label: L.t("p.path"), ratioEstimate: 1.0, extraTag: "path")
                ]),
                WheelPetal(id: "folder", title: L.t("p.moveFolder"), subtitle: L.t("p.organize"), operation: .moveToFolder, dotHex: 0x5E5CE6, defaultRatio: 1.0, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "pick", label: L.t("p.choose"), ratioEstimate: 1.0)
                ]),
                WheelPetal(id: "pdf", title: "PDF", subtitle: L.t("p.merge"), operation: .mergePDF, dotHex: 0xBF5AF2, defaultRatio: 0.40, defaultQuality: 0.85, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "merge", label: "1 PDF", ratioEstimate: 0.40)
                ]),
                WheelPetal(id: "term", title: "Terminal", subtitle: L.t("p.open"), operation: .openTerminal, dotHex: 0xFF9F0A, defaultRatio: 1.0, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "zsh", label: "zsh", ratioEstimate: 1.0)
                ])
            ]
        )
    ] }

    static func petals(
        for kind: MediaKind,
        mode: WheelMode,
        preferredPackID: String? = nil,
        qualitySettings: FormatQualitySettings? = nil
    ) -> [WheelPetal] {
        let base: [WheelPetal]
        if mode == .actions {
            base = all.first(where: { $0.id == "partage" })!.petals
        } else if mode == .tools {
            switch kind {
            case .image, .raw: base = all.first(where: { $0.id == "tools_image" })!.petals
            case .video:       base = all.first(where: { $0.id == "tools_video" })!.petals
            case .audio:       base = all.first(where: { $0.id == "tools_audio" })!.petals
            case .pdf:         base = all.first(where: { $0.id == "pdf" })!.petals
            case .sequence:    base = all.first(where: { $0.id == "sequence" })!.petals
            case .mixed:       base = all.first(where: { $0.id == "partage" })!.petals
            }
        } else {
            if let pid = preferredPackID,
               let preferred = all.first(where: { $0.id == pid && $0.mediaKind == kind && $0.mode == .convert }) {
                base = preferred.petals
            } else {
                switch kind {
                case .image:    base = all.first(where: { $0.id == "equilibre" })!.petals
                case .raw:      base = all.first(where: { $0.id == "photo" })!.petals
                case .video:    base = all.first(where: { $0.id == "video" })!.petals
                case .audio:    base = all.first(where: { $0.id == "audio" })!.petals
                case .pdf:      base = all.first(where: { $0.id == "pdf" })!.petals
                case .sequence: base = all.first(where: { $0.id == "sequence" })!.petals
                case .mixed:    base = all.first(where: { $0.id == "partage" })!.petals
                }
            }
        }

        guard let qs = qualitySettings else { return base }
        return base.map { p in
            var subtitle = p.subtitle
            if let q = qs.defaultQuality(for: p.operation) {
                switch p.operation {
                case .imageJPG, .imageWEBP, .imageAVIF:
                    subtitle = "Q \(Int(round(q * 100)))"
                case .videoMP4, .videoHEVC, .videoAV1, .videoWEBM:
                    subtitle = "Q \(Int(round(q * 100)))"
                default: break
                }
            } else if let br = qs.defaultBitrate(for: p.operation) {
                subtitle = "\(br) kbps"
            }
            return WheelPetal(
                id: p.id,
                title: p.title,
                subtitle: subtitle,
                operation: p.operation,
                dotHex: p.dotHex,
                defaultRatio: qs.adjustedRatio(base: p.defaultRatio, for: p.operation),
                defaultQuality: qs.defaultQuality(for: p.operation) ?? p.defaultQuality,
                defaultMaxWidth: p.defaultMaxWidth,
                defaultBitrate: qs.defaultBitrate(for: p.operation) ?? p.defaultBitrate,
                subPresets: p.subPresets
            )
        }
    }
}
