import Foundation
import XCTest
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

    func testVersionCompare() {
        XCTAssertTrue(VersionCompare.isNewer("v1.2.0", than: "1.1.9"))
        XCTAssertFalse(VersionCompare.isNewer("1.0.0", than: "1.0.0"))
        XCTAssertFalse(VersionCompare.isNewer("0.9.9", than: "1.0.0"))
    }
}
