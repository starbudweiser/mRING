import Foundation
import UniformTypeIdentifiers

enum MediaKind: String, Codable, CaseIterable, Identifiable {
    case image, raw, video, audio, mixed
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
    case plainRight, shiftRight, optRight, ctrlRight
    var id: String { rawValue }
    var labelKey: String { "settings.triggerMode.\(rawValue)" }
}

enum PresenceMode: String, Codable, CaseIterable, Identifiable {
    case menuBarOnly, dockOnly, both
    var id: String { rawValue }
    var labelKey: String { "settings.presence.\(rawValue)" }
}

enum ActionOperation: String, Codable, Equatable {
    // Images & RAW
    case imageJPG, imagePNG, imageWEBP, imageAVIF, imageHEIC, imageTIFF16, imagePDF, imageICO
    case rawToDNG
    // Tools Image
    case stripEXIF, stripGPS, resizeImage, ocrImage
    // Video
    case videoMP4, videoHEVC, videoProRes, videoGIF, videoExtractAudio, videoMute, videoFrame, videoUnder25MB
    // Audio
    case audioMP3, audioM4A, audioFLAC, audioOPUS, audioWAV, audioNormalizeLUFS, audioMono
    // Actions
    case archiveZIP, airDrop, copyPath, mergePDF, openTerminal
}

struct SubPreset: Identifiable, Codable, Equatable {
    let id: String
    let label: String
    let quality: Double?
    let maxWidth: Int?
    let bitrateKbps: Int?
    let ratioEstimate: Double // multiplicateur estimé de poids (ex. 0.18 = −82 %)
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
    }
}

enum BuiltinPacks {
    static var all: [WheelPack] { [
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
                    SubPreset(id: "1080", label: "1080 px", quality: 0.82, maxWidth: 1080, ratioEstimate: 0.06)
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
                    SubPreset(id: "720", label: "720p", maxWidth: 1280, ratioEstimate: 0.06)
                ]),
                WheelPetal(id: "mp4", title: "MP4", subtitle: "H.264 VT", operation: .videoMP4, dotHex: 0xFF6B35, defaultRatio: 0.25, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "orig", label: L.t("p.original"), ratioEstimate: 0.25),
                    SubPreset(id: "1080", label: "1080p", maxWidth: 1920, ratioEstimate: 0.14),
                    SubPreset(id: "720", label: "720p", maxWidth: 1280, ratioEstimate: 0.08)
                ]),
                WheelPetal(id: "prores", title: "ProRes", subtitle: "Proxy", operation: .videoProRes, dotHex: 0xBF5AF2, defaultRatio: 0.70, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "proxy", label: "Proxy", ratioEstimate: 0.70, extraTag: "proxy"),
                    SubPreset(id: "lt", label: "422 LT", ratioEstimate: 1.40, extraTag: "lt")
                ]),
                WheelPetal(id: "u25", title: "< 25 MB", subtitle: L.t("p.send"), operation: .videoUnder25MB, dotHex: 0xFF9F0A, defaultRatio: 0.10, defaultQuality: nil, defaultMaxWidth: 1280, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "25m", label: "25 MB", ratioEstimate: 0.10, extraTag: "25"),
                    SubPreset(id: "10m", label: "10 MB", ratioEstimate: 0.05, extraTag: "10")
                ]),
                WheelPetal(id: "audio", title: "Audio", subtitle: "M4A / WAV", operation: .videoExtractAudio, dotHex: 0x30B0C7, defaultRatio: 0.03, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: 192, subPresets: [
                    SubPreset(id: "m4a", label: "M4A", bitrateKbps: 192, ratioEstimate: 0.03, extraTag: "m4a"),
                    SubPreset(id: "wav", label: "WAV", ratioEstimate: 0.12, extraTag: "wav")
                ]),
                WheelPetal(id: "gif", title: "GIF", subtitle: "15 fps", operation: .videoGIF, dotHex: 0x5E5CE6, defaultRatio: 0.08, defaultQuality: nil, defaultMaxWidth: 720, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "720", label: "720 px", maxWidth: 720, ratioEstimate: 0.08),
                    SubPreset(id: "480", label: "480 px", maxWidth: 480, ratioEstimate: 0.04)
                ])
            ]
        ),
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
                WheelPetal(id: "lufs", title: "−14 LUFS", subtitle: "Web", operation: .audioNormalizeLUFS, dotHex: 0x30B0C7, defaultRatio: 0.15, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: 192, subPresets: [
                    SubPreset(id: "14", label: "−14 LUFS", ratioEstimate: 0.15, extraTag: "-14"),
                    SubPreset(id: "16", label: "−16 LUFS", ratioEstimate: 0.15, extraTag: "-16")
                ]),
                WheelPetal(id: "mono", title: "Mono", subtitle: L.t("p.channel1"), operation: .audioMono, dotHex: 0xBF5AF2, defaultRatio: 0.50, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "mono", label: "Mix L+R", ratioEstimate: 0.50)
                ]),
                WheelPetal(id: "opus", title: "OPUS", subtitle: "128 kbps", operation: .audioOPUS, dotHex: 0xFF9F0A, defaultRatio: 0.07, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: 128, subPresets: [
                    SubPreset(id: "128", label: "128k", bitrateKbps: 128, ratioEstimate: 0.07),
                    SubPreset(id: "96", label: "96k", bitrateKbps: 96, ratioEstimate: 0.05)
                ])
            ]
        ),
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
                WheelPetal(id: "path", title: L.t("p.path"), subtitle: L.t("p.copy"), operation: .copyPath, dotHex: 0x30D158, defaultRatio: 1.0, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "posix", label: "POSIX", ratioEstimate: 1.0, extraTag: "posix"),
                    SubPreset(id: "name", label: L.t("p.nameOnly"), ratioEstimate: 1.0, extraTag: "name")
                ]),
                WheelPetal(id: "pdf", title: "PDF", subtitle: L.t("p.merge"), operation: .mergePDF, dotHex: 0x5E5CE6, defaultRatio: 0.40, defaultQuality: 0.85, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "merge", label: "1 PDF", ratioEstimate: 0.40)
                ]),
                WheelPetal(id: "ocr", title: "OCR", subtitle: L.t("p.text"), operation: .ocrImage, dotHex: 0xBF5AF2, defaultRatio: 1.0, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "vision", label: "Vision OS", ratioEstimate: 1.0)
                ]),
                WheelPetal(id: "term", title: "Terminal", subtitle: L.t("p.open"), operation: .openTerminal, dotHex: 0xFF9F0A, defaultRatio: 1.0, defaultQuality: nil, defaultMaxWidth: nil, defaultBitrate: nil, subPresets: [
                    SubPreset(id: "zsh", label: "zsh", ratioEstimate: 1.0)
                ])
            ]
        )
    ] }

    static func petals(for kind: MediaKind, mode: WheelMode, preferredPackID: String? = nil) -> [WheelPetal] {
        if mode == .actions {
            return all.first(where: { $0.id == "partage" })!.petals
        }
        if let pid = preferredPackID,
           let preferred = all.first(where: { $0.id == pid && $0.mediaKind == kind }) {
            return preferred.petals
        }
        switch kind {
        case .image: return all.first(where: { $0.id == "equilibre" })!.petals
        case .raw:   return all.first(where: { $0.id == "photo" })!.petals
        case .video: return all.first(where: { $0.id == "video" })!.petals
        case .audio: return all.first(where: { $0.id == "audio" })!.petals
        case .mixed: return all.first(where: { $0.id == "partage" })!.petals
        }
    }
}
