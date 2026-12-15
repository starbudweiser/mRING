import Foundation
import XCTest
import PDFKit
@testable import mRING

final class MRingTests: XCTestCase {
    func testFileTypeDetectorHomogeneousMedia() {
        let imgs = [URL(fileURLWithPath: "/tmp/a.png"), URL(fileURLWithPath: "/tmp/b.jpg")]
        XCTAssertEqual(FileTypeDetector.convertibleKind(for: imgs), .image)

        let raws = [URL(fileURLWithPath: "/tmp/a.ARW"), URL(fileURLWithPath: "/tmp/b.CR3")]
        XCTAssertEqual(FileTypeDetector.convertibleKind(for: raws), .raw)

        let vids = [URL(fileURLWithPath: "/tmp/a.mov"), URL(fileURLWithPath: "/tmp/b.mp4")]
        XCTAssertEqual(FileTypeDetector.convertibleKind(for: vids), .video)

        let auds = [URL(fileURLWithPath: "/tmp/a.wav"), URL(fileURLWithPath: "/tmp/b.flac")]
        XCTAssertEqual(FileTypeDetector.convertibleKind(for: auds), .audio)
    }

    func testFileTypeDetectorFallsBackToClassicContextMenu() {
        // Non-média → nil (menu contextuel macOS classique)
        XCTAssertNil(FileTypeDetector.convertibleKind(for: [URL(fileURLWithPath: "/tmp/notes.txt")]))
        XCTAssertNil(FileTypeDetector.convertibleKind(for: [URL(fileURLWithPath: "/tmp/archive.zip")]))
        // Types mixtes → nil (menu contextuel macOS classique)
        let mixed = [URL(fileURLWithPath: "/tmp/a.png"), URL(fileURLWithPath: "/tmp/b.mp4")]
        XCTAssertNil(FileTypeDetector.convertibleKind(for: mixed))
        // Vide → nil
        XCTAssertNil(FileTypeDetector.convertibleKind(for: []))
    }

    func testFourLanguagesKeyParity() {
        let frKeys = Set(L.strings[.fr]!.keys)
        XCTAssertFalse(frKeys.isEmpty)
        for lang in [AppLang.en, .es, .it] {
            let keys = Set(L.strings[lang]!.keys)
            XCTAssertEqual(frKeys, keys, "Clés manquantes ou en trop pour \(lang.rawValue)")
        }
        // Vérifie les clés obligatoires Socle about.* et upd.*
        XCTAssertTrue(frKeys.contains("about.support"))
        XCTAssertTrue(frKeys.contains("about.authors"))
        XCTAssertTrue(frKeys.contains("upd.auto"))
    }

    func testExactSectorGeometry() {
        let path = WheelGeometry.exactSectorPath(
            center: .zero,
            rIn: 67,
            rOut: 136,
            a1Deg: -30,
            a2Deg: 30,
            gapPx: 5,
            cornerR: 9
        )
        XCTAssertFalse(path.isEmpty)
        let bbox = path.boundingBox
        XCTAssertGreaterThan(bbox.width, 40)
        XCTAssertGreaterThan(bbox.height, 40)

        let subs = WheelGeometry.subSectorAngles(petalIndex: 0, petalCount: 6, subCount: 3)
        XCTAssertEqual(subs.count, 3)
        XCTAssertEqual(subs[1].mid, 0, accuracy: 0.01)
    }

    func testUniqueOutputURLNeverOverwritesSource() {
        let src = URL(fileURLWithPath: "/tmp/mring_test_photo.jpg")
        let out = ConversionEngine.uniqueOutputURL(near: src, ext: "jpg")
        XCTAssertNotEqual(out.path, src.path)
        XCTAssertTrue(out.lastPathComponent.contains("_mring"))
    }

    func testPDFUnlockRemovesRestrictions() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let src = dir.appendingPathComponent("attestation.pdf")
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        let info = [kCGPDFContextOwnerPassword: "secret", kCGPDFContextAllowsPrinting: false,
                    kCGPDFContextAllowsCopying: false] as CFDictionary
        let ctx = try XCTUnwrap(CGContext(src as CFURL, mediaBox: &box, info))
        for _ in 0..<2 {
            ctx.beginPDFPage(nil)
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            ("Attestation de paiement" as NSString).draw(at: CGPoint(x: 72, y: 700), withAttributes: [.font: NSFont.systemFont(ofSize: 18)])
            ctx.endPDFPage()
        }
        ctx.closePDF()
        XCTAssertEqual(FileTypeDetector.mediaKind(for: src), .pdf)
        XCTAssertTrue(try XCTUnwrap(PDFDocument(url: src)).isEncrypted)

        for out in [try PDFTools.unlock(src), try PDFTools.rasterize(src, dpi: 150, quality: 0.8, suffix: "_image")] {
            let doc = try XCTUnwrap(PDFDocument(url: out))
            XCTAssertFalse(doc.isEncrypted)
            XCTAssertTrue(doc.allowsPrinting && doc.allowsCopying)
            XCTAssertEqual(doc.pageCount, 2)
            XCTAssertEqual(doc.page(at: 0)!.bounds(for: .mediaBox).size, box.size)
        }
        XCTAssertTrue(try PDFTools.text(of: [PDFTools.unlock(src)]).contains("Attestation de paiement"))
        XCTAssertEqual(try PDFTools.exportImages(src, png: false, dpi: 100, quality: 0.8).count, 2)
    }

    func testMergeSeveralPDFsInNameOrder() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let urls = try [("mois 10", 300), ("mois 2", 200)].map { name, width -> URL in
            let url = dir.appendingPathComponent("\(name).pdf")
            var box = CGRect(x: 0, y: 0, width: width, height: 400)
            let info = [kCGPDFContextOwnerPassword: "secret", kCGPDFContextAllowsCopying: false] as CFDictionary
            let ctx = try XCTUnwrap(CGContext(url as CFURL, mediaBox: &box, info))
            ctx.beginPDFPage(nil); ctx.endPDFPage(); ctx.closePDF()
            return url
        }
        let out = try ConversionEngine.shared.mergeImagesToPDF(urls: urls)
        let doc = try XCTUnwrap(PDFDocument(url: out))
        XCTAssertFalse(doc.isEncrypted)
        XCTAssertEqual(doc.pageCount, 2)
        XCTAssertEqual(doc.page(at: 0)!.bounds(for: .mediaBox).width, 200)
        XCTAssertEqual(doc.page(at: 1)!.bounds(for: .mediaBox).width, 300)
    }

    func testVersionCompare() {
        XCTAssertTrue(VersionCompare.isNewer("v1.2.0", than: "1.1.9"))
        XCTAssertFalse(VersionCompare.isNewer("1.0.0", than: "1.0.0"))
        XCTAssertFalse(VersionCompare.isNewer("0.9.9", than: "1.0.0"))
    }
}
