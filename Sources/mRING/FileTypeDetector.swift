import Foundation
import UniformTypeIdentifiers

struct ImageSequenceInfo: Equatable {
    let directory: URL
    let prefix: String
    let suffix: String
    let ext: String
    let padDigits: Int
    let startFrame: Int
    let endFrame: Int
    let presentFrames: [Int]
    let missingFrames: [Int]

    var frameCount: Int { presentFrames.count }
    var expectedCount: Int { max(0, endFrame - startFrame + 1) }

    var ffmpegPatternPath: String {
        let fmt = padDigits > 0 ? "%0\(padDigits)d" : "%d"
        return directory.appendingPathComponent("\(prefix)\(fmt)\(suffix).\(ext)").path
    }

    var displayName: String {
        let range = "[\(startFrame)-\(endFrame)]"
        return "\(prefix)\(range)\(suffix).\(ext)"
    }
}

enum FileTypeDetector {
    static let rawExtensions: Set<String> = [
        "cr2", "cr3", "crw", "nef", "nrw", "arw", "srf", "sr2",
        "raf", "orf", "rw2", "rwl", "pef", "dng", "srw", "3fr",
        "iiq", "erf", "mrw", "kdc", "dcr", "mos", "x3f"
    ]

    static let sequenceExtensions: Set<String> = [
        "exr", "dpx"
    ]

    static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "jpe", "png", "webp", "avif", "heic", "heif",
        "tif", "tiff", "bmp", "gif", "jp2", "jxl", "icns", "ico", "psd"
    ]

    static let videoExtensions: Set<String> = [
        "mov", "mp4", "m4v", "mkv", "webm", "avi", "mts", "m2ts",
        "ts", "flv", "wmv", "mpg", "mpeg", "ogv", "3gp", "mxf"
    ]

    static let audioExtensions: Set<String> = [
        "wav", "aiff", "aif", "aifc", "flac", "mp3", "m4a", "aac",
        "opus", "ogg", "oga", "caf", "wma", "alac", "ac3"
    ]

    /// Classifie un seul fichier. Retourne `nil` si ce n'est pas un média convertissable (ou si c'est un dossier).
    static func mediaKind(for url: URL) -> MediaKind? {
        guard url.isFileURL else { return nil }
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
            return nil
        }
        let ext = url.pathExtension.lowercased()
        if ext == "pdf" { return .pdf }
        if sequenceExtensions.contains(ext) { return .sequence }
        if rawExtensions.contains(ext) { return .raw }
        if imageExtensions.contains(ext) { return .image }
        if videoExtensions.contains(ext) { return .video }
        if audioExtensions.contains(ext) { return .audio }

        if let ut = UTType(filenameExtension: ext) {
            if ut.conforms(to: .rawImage) { return .raw }
            if ut.conforms(to: .image) { return .image }
            if ut.conforms(to: .movie) || ut.conforms(to: .video) { return .video }
            if ut.conforms(to: .audio) { return .audio }
        }
        return nil
    }

    /// Retourne le type média commun si tous les fichiers sont du même type convertissable.
    /// Retourne `nil` dès qu'un fichier n'est pas un média convertissable ou que les types sont incompatibles :
    /// dans ce cas, mRING laisse macOS ouvrir le menu contextuel classique.
    static func convertibleKind(for urls: [URL]) -> MediaKind? {
        guard !urls.isEmpty else { return nil }
        var detected: MediaKind?
        for url in urls {
            guard let kind = mediaKind(for: url) else { return nil }
            if let existing = detected {
                if existing != kind { return nil }
            } else {
                detected = kind
            }
        }
        return detected
    }

    /// Détecte une séquence d'images numérotées (ex. `shot_0001.exr`…`shot_0120.exr`) dans le dossier parent.
    static func detectImageSequence(for url: URL) -> ImageSequenceInfo? {
        let ext = url.pathExtension
        let extLower = ext.lowercased()
        guard sequenceExtensions.contains(extLower) else { return nil }

        let stem = url.deletingPathExtension().lastPathComponent
        guard let regex = try? NSRegularExpression(pattern: "^(.*?)(\\d+)([^\\d]*)$"),
              let match = regex.firstMatch(in: stem, range: NSRange(stem.startIndex..., in: stem)),
              let rPre = Range(match.range(at: 1), in: stem),
              let rNum = Range(match.range(at: 2), in: stem),
              let rSuf = Range(match.range(at: 3), in: stem) else {
            return nil
        }

        let prefix = String(stem[rPre])
        let numStr = String(stem[rNum])
        let suffix = String(stem[rSuf])
        let padDigits = numStr.hasPrefix("0") ? numStr.count : 0
        let dir = url.deletingLastPathComponent()

        guard let entries = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else {
            return nil
        }

        var frames: [Int] = []
        for entry in entries {
            guard entry.pathExtension.lowercased() == extLower else { continue }
            let s = entry.deletingPathExtension().lastPathComponent
            guard s.hasPrefix(prefix), s.hasSuffix(suffix) else { continue }
            let midStart = s.index(s.startIndex, offsetBy: prefix.count)
            let midEnd = s.index(s.endIndex, offsetBy: -suffix.count)
            guard midStart < midEnd else { continue }
            let mid = String(s[midStart..<midEnd])
            if let num = Int(mid), mid.allSatisfy(\.isNumber) {
                frames.append(num)
            }
        }
        frames.sort()
        guard let first = frames.first, let last = frames.last else { return nil }

        let presentSet = Set(frames)
        var missing: [Int] = []
        if last - first <= 50_000 {
            for f in first...last where !presentSet.contains(f) {
                missing.append(f)
            }
        }

        return ImageSequenceInfo(
            directory: dir,
            prefix: prefix,
            suffix: suffix,
            ext: ext,
            padDigits: padDigits,
            startFrame: first,
            endFrame: last,
            presentFrames: frames,
            missingFrames: missing
        )
    }

    static func totalBytes(for urls: [URL]) -> Int64 {
        var total: Int64 = 0
        for url in urls {
            if let attrs = try? url.resourceValues(forKeys: [.fileSizeKey]), let size = attrs.fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    static func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: max(0, bytes))
    }
}
