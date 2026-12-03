import Foundation
import UniformTypeIdentifiers

enum FileTypeDetector {
    static let rawExtensions: Set<String> = [
        "cr2", "cr3", "crw", "nef", "nrw", "arw", "srf", "sr2",
        "raf", "orf", "rw2", "rwl", "pef", "dng", "srw", "3fr",
        "iiq", "erf", "mrw", "kdc", "dcr", "mos", "x3f"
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
