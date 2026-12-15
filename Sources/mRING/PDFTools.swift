import AppKit
import PDFKit

/// Traitements des fichiers PDF : déprotection, mise à plat en images, export et extraction de texte.
enum PDFTools {
    /// Ouvre un PDF. Les restrictions (impression, copie, modification) n'empêchent pas la lecture ;
    /// seul un mot de passe d'ouverture bloque.
    static func open(_ url: URL) throws -> PDFDocument {
        guard let doc = PDFDocument(url: url), doc.isLocked == false || doc.unlock(withPassword: "") else {
            if PDFDocument(url: url)?.isLocked == true {
                throw ConversionError.encodingFailed(L.t("pdf.err.password", url.lastPathComponent))
            }
            throw ConversionError.unreadableSource(url.lastPathComponent)
        }
        guard doc.pageCount > 0 else { throw ConversionError.unreadableSource(url.lastPathComponent) }
        return doc
    }

    /// Taille de la page telle qu'elle s'affiche (rotation comprise).
    private static func displaySize(_ page: PDFPage) -> CGSize {
        let b = page.bounds(for: .cropBox)
        return page.rotation % 180 == 0 ? b.size : CGSize(width: b.height, height: b.width)
    }

    private static func writePDF(from doc: PDFDocument, to out: URL,
                                 draw: (PDFPage, CGContext, CGSize) throws -> Void) throws {
        guard let ctx = CGContext(out as CFURL, mediaBox: nil, nil) else {
            throw ConversionError.encodingFailed(L.t("pdf.err.write"))
        }
        defer { withExtendedLifetime(doc) {} }
        for i in 0..<doc.pageCount {
            try autoreleasepool {
                guard let page = doc.page(at: i) else { return }
                let size = displaySize(page)
                var box = CGRect(origin: .zero, size: size)
                let info = [kCGPDFContextMediaBox as String: Data(bytes: &box, count: MemoryLayout<CGRect>.size)]
                ctx.beginPDFPage(info as CFDictionary)
                try draw(page, ctx, size)
                ctx.endPDFPage()
            }
        }
        ctx.closePDF()
    }

    /// Recrée un PDF sans chiffrement ni restrictions. Le texte reste du texte.
    static func unlock(_ url: URL) throws -> URL {
        let doc = try open(url)
        let out = ConversionEngine.uniqueOutputURL(near: url, suffix: L.t("pdf.suffix.unlocked"), ext: "pdf")
        try writePDF(from: doc, to: out) { page, ctx, _ in
            page.draw(with: .cropBox, to: ctx)
        }
        return out
    }

    private static func render(_ page: PDFPage, dpi: CGFloat) throws -> CGImage {
        let size = displaySize(page)
        let scale = min(dpi / 72, 8000 / max(size.width, size.height))
        guard let ctx = CGContext(data: nil, width: max(1, Int(size.width * scale)), height: max(1, Int(size.height * scale)),
                                  bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw ConversionError.encodingFailed(L.t("pdf.err.write"))
        }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
        ctx.scaleBy(x: scale, y: scale)
        page.draw(with: .cropBox, to: ctx)
        guard let image = ctx.makeImage() else { throw ConversionError.encodingFailed(L.t("pdf.err.write")) }
        return image
    }

    private static func jpegData(_ image: CGImage, quality: Double) throws -> Data {
        guard let data = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: quality]) else {
            throw ConversionError.encodingFailed(L.t("pdf.err.write"))
        }
        return data
    }

    /// PDF « image » : chaque page devient une image JPEG (formulaires, signatures et calques disparaissent).
    static func rasterize(_ url: URL, dpi: CGFloat, quality: Double, suffix: String) throws -> URL {
        let doc = try open(url)
        let out = ConversionEngine.uniqueOutputURL(near: url, suffix: suffix, ext: "pdf")
        try writePDF(from: doc, to: out) { page, ctx, size in
            let jpeg = try jpegData(render(page, dpi: dpi), quality: quality)
            guard let provider = CGDataProvider(data: jpeg as CFData),
                  let image = CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else {
                throw ConversionError.encodingFailed(L.t("pdf.err.write"))
            }
            ctx.draw(image, in: CGRect(origin: .zero, size: size))
        }
        return out
    }

    /// Une image par page. Retourne les fichiers écrits.
    static func exportImages(_ url: URL, png: Bool, dpi: CGFloat, quality: Double) throws -> [URL] {
        let doc = try open(url)
        var outputs: [URL] = []
        defer { withExtendedLifetime(doc) {} }
        for i in 0..<doc.pageCount {
            try autoreleasepool {
                guard let page = doc.page(at: i) else { return }
                let image = try render(page, dpi: dpi)
                let data: Data
                if png {
                    guard let d = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
                        throw ConversionError.encodingFailed(L.t("pdf.err.write"))
                    }
                    data = d
                } else {
                    data = try jpegData(image, quality: quality)
                }
                let out = ConversionEngine.uniqueOutputURL(near: url, suffix: doc.pageCount > 1 ? "_p\(i + 1)" : "", ext: png ? "png" : "jpg")
                try data.write(to: out)
                outputs.append(out)
            }
        }
        return outputs
    }

    static func text(of urls: [URL]) throws -> String {
        let chunks = try urls.compactMap { url -> String? in
            let s = try open(url).string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return s.isEmpty ? nil : s
        }
        guard !chunks.isEmpty else { throw ConversionError.encodingFailed(L.t("pdf.err.noText")) }
        return chunks.joined(separator: "\n\n")
    }
}
