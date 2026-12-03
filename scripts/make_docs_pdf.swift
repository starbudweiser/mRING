import AppKit
import CoreGraphics
import Foundation

/// Générateur PDF vectoriel pur CoreGraphics (in-process, sans WebKit ni navigateur).
struct PDFWriter {
    let pageRect = CGRect(x: 0, y: 0, width: 595, height: 842) // A4 points
    let marginX: CGFloat = 44
    let contentWidth: CGFloat = 507

    func write(to url: URL, draw: (CGContext, CGRect) -> Void) {
        var box = pageRect
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
        ctx.beginPDFPage(nil)
        // Repère Y vers le bas pour une mise en page lisible de haut en bas
        ctx.translateBy(x: 0, y: pageRect.height)
        ctx.scaleBy(x: 1, y: -1)
        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx
        draw(ctx, pageRect)
        NSGraphicsContext.restoreGraphicsState()
        ctx.endPDFPage()
        ctx.closePDF()
        print("PDF OK:", url.lastPathComponent)
    }

    @discardableResult
    func drawText(
        _ text: String,
        x: CGFloat,
        y: CGFloat,
        width: CGFloat,
        font: NSFont,
        color: NSColor = NSColor(srgbRed: 0.17, green: 0.15, blue: 0.10, alpha: 1),
        lineSpacing: CGFloat = 3
    ) -> CGFloat {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = lineSpacing
        let attr = NSAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: p
        ])
        let rect = attr.boundingRect(with: NSSize(width: width, height: 2000), options: [.usesLineFragmentOrigin, .usesFontLeading])
        attr.draw(in: NSRect(x: x, y: y, width: width, height: ceil(rect.height) + 4))
        return y + ceil(rect.height) + 4
    }

    func drawHeader(ctx: CGContext, subtitle: String) -> CGFloat {
        let brand = NSMutableAttributedString(string: "mRING", attributes: [
            .font: NSFont.systemFont(ofSize: 20, weight: .heavy),
            .foregroundColor: NSColor(srgbRed: 0.11, green: 0.09, blue: 0.05, alpha: 1)
        ])
        brand.addAttribute(.foregroundColor, value: NSColor(srgbRed: 0.76, green: 0.39, blue: 0.10, alpha: 1), range: NSRange(location: 0, length: 1))
        brand.draw(at: NSPoint(x: marginX, y: 36))

        let meta = NSAttributedString(string: subtitle, attributes: [
            .font: NSFont.systemFont(ofSize: 9.5, weight: .medium),
            .foregroundColor: NSColor(srgbRed: 0.36, green: 0.33, blue: 0.24, alpha: 1)
        ])
        let sz = meta.size()
        meta.draw(at: NSPoint(x: pageRect.width - marginX - sz.width, y: 44))

        ctx.setStrokeColor(CGColor(srgbRed: 0.84, green: 0.79, blue: 0.67, alpha: 1))
        ctx.setLineWidth(1.2)
        ctx.move(to: CGPoint(x: marginX, y: 66))
        ctx.addLine(to: CGPoint(x: pageRect.width - marginX, y: 66))
        ctx.strokePath()
        return 80
    }

    func drawFooter(ctx: CGContext, rightText: String) {
        let y = pageRect.height - 42
        ctx.setStrokeColor(CGColor(srgbRed: 0.89, green: 0.85, blue: 0.76, alpha: 1))
        ctx.setLineWidth(0.8)
        ctx.move(to: CGPoint(x: marginX, y: y - 8))
        ctx.addLine(to: CGPoint(x: pageRect.width - marginX, y: y - 8))
        ctx.strokePath()

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 8.5, weight: .regular),
            .foregroundColor: NSColor(srgbRed: 0.36, green: 0.33, blue: 0.24, alpha: 1)
        ]
        ("Starbudweiser & Gemini · Licence MIT · © 2026" as NSString).draw(at: NSPoint(x: marginX, y: y), withAttributes: attrs)
        let rSize = (rightText as NSString).size(withAttributes: attrs)
        (rightText as NSString).draw(at: NSPoint(x: pageRect.width - marginX - rSize.width, y: y), withAttributes: attrs)
    }

    func drawImage(_ url: URL, in rect: CGRect, ctx: CGContext) {
        guard let img = NSImage(contentsOf: url) else { return }
        ctx.saveGState()
        let clip = CGPath(roundedRect: rect, cornerWidth: 6, cornerHeight: 6, transform: nil)
        ctx.addPath(clip)
        ctx.clip()
        img.draw(in: rect)
        ctx.restoreGState()

        ctx.addPath(clip)
        ctx.setStrokeColor(CGColor(srgbRed: 0.84, green: 0.79, blue: 0.67, alpha: 1))
        ctx.setLineWidth(0.8)
        ctx.strokePath()
    }
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let docs = root.appendingPathComponent("docs")
let writer = PDFWriter()
let accent = NSColor(srgbRed: 0.62, green: 0.31, blue: 0.06, alpha: 1)
let muted = NSColor(srgbRed: 0.36, green: 0.33, blue: 0.24, alpha: 1)

// 1. PDF Maquettage FR / EN
writer.write(to: docs.appendingPathComponent("mRING-maquettage-FR-EN.pdf")) { ctx, _ in
    var y = writer.drawHeader(ctx: ctx, subtitle: "Maquettage et ergonomie · FR / EN · v1.0.0 · DESKTOP MAC TOOLKIT")

    y = writer.drawText("Conception de l'interface et géométrie de la roue", x: writer.marginX, y: y, width: writer.contentWidth, font: .systemFont(ofSize: 14, weight: .bold))
    y = writer.drawText(
        "mRING reprend le principe d'une roue de conversion sous le curseur, adapté à macOS. Un clic droit sur un fichier média (ou un lot homogène d'images, de RAW, de vidéos ou de sons) dans le Finder ou sur le Bureau ouvre la roue correspondante. Sur tout autre fichier, sur un dossier ou sur une zone vide, macOS affiche son menu contextuel habituel.",
        x: writer.marginX, y: y + 4, width: writer.contentWidth, font: .systemFont(ofSize: 10)
    )

    // 2 captures réelles côte à côte
    let shotW: CGFloat = (writer.contentWidth - 12) / 2
    let shotH: CGFloat = shotW * (700.0 / 1120.0)
    let shotY = y + 10
    writer.drawImage(docs.appendingPathComponent("screenshot.png"), in: CGRect(x: writer.marginX, y: shotY, width: shotW, height: shotH), ctx: ctx)
    writer.drawImage(docs.appendingPathComponent("screenshot-light.png"), in: CGRect(x: writer.marginX + shotW + 12, y: shotY, width: shotW, height: shotH), ctx: ctx)

    _ = writer.drawText("Thème sombre (#131316)", x: writer.marginX, y: shotY + shotH + 4, width: shotW, font: .systemFont(ofSize: 8.5), color: muted)
    y = writer.drawText("Thème clair sable (#ece3d0, accent #c2641a)", x: writer.marginX + shotW + 12, y: shotY + shotH + 4, width: shotW, font: .systemFont(ofSize: 8.5), color: muted)

    // 2 colonnes FR / EN
    let colW = (writer.contentWidth - 18) / 2
    let col2X = writer.marginX + colW + 18
    var yL = y + 14
    var yR = y + 14

    yL = writer.drawText("FRANÇAIS : CHOIX RETENUS", x: writer.marginX, y: yL, width: colW, font: .systemFont(ofSize: 10, weight: .bold), color: accent)
    let frItems = [
        "• Design Socle Flat Round : surfaces mates et opaques, filets de 0,5 px, sans flou ni transparence. Mode sombre (#131316) et clair sable (#ece3d0) avec accent orange sable (#c2641a).",
        "• Géométrie exacte : écarts parallèles constants entre pétales calculés par asin(h / r), congés tangents continus aux sommets, pétale 0 centré à 12 h, 2e anneau symétrique sur l'axe du pétale actif.",
        "• 4 skins 100 % flat : Pétales mats, Anneau continu, Pastilles orbitales et Instrument.",
        "• 5 palettes couleur : Socle, Mat mono, Chaud, Froid et Pastel.",
        "• 2 modes de texte : courbé dans la longueur du pétale (retourné automatiquement sur la moitié inférieure) ou horizontal adaptatif sur deux lignes.",
        "• 6 packs de recettes : Équilibré, Photographe (RAW vers DNG), Créateur Web, Monteur Vidéo, Audio / Podcast et Partage rapide.",
        "• Zones de clic pleines : tuiles de navigation de 40 px et icônes de 26 px, cliquables sur toute leur largeur."
    ]
    for item in frItems {
        yL = writer.drawText(item, x: writer.marginX, y: yL + 4, width: colW, font: .systemFont(ofSize: 9.5), lineSpacing: 2.5)
    }

    yR = writer.drawText("ENGLISH: INTERFACE CHOICES", x: col2X, y: yR, width: colW, font: .systemFont(ofSize: 10, weight: .bold), color: accent)
    let enItems = [
        "• Socle Flat Round: opaque matte surfaces, 0.5 px dividers, no glass or blur. Shared dark mode (#131316) and sand light mode (#ece3d0) with a sand-orange accent (#c2641a).",
        "• Exact geometry: constant parallel gaps between petals via asin(h / r), tangent-continuous fillets, top petal centered at 12 o'clock, second ring aligned with the active petal axis.",
        "• 4 flat skins: Matte petals, Continuous ring, Orbital dots and Instrument.",
        "• 5 wheel palettes: Socle, Matte mono, Warm, Cool and Pastel.",
        "• 2 label layouts: curved along the petal arc (flipped on the lower half so text stays upright) or adaptive two-line horizontal labels.",
        "• 6 preset packs: Balanced, Photographer (RAW to DNG), Web Creator, Video Editor, Audio / Podcast and Quick Share.",
        "• Full-tile hit targets: 40 px sidebar rows with 26 px icons, clickable across the full row width."
    ]
    for item in enItems {
        yR = writer.drawText(item, x: col2X, y: yR + 4, width: colW, font: .systemFont(ofSize: 9.5), lineSpacing: 2.5)
    }

    writer.drawFooter(ctx: ctx, rightText: "mRING 1.0.0 · Maquettage")
}

// 2. PDF Développement FR / EN
writer.write(to: docs.appendingPathComponent("mRING-developpement-FR-EN.pdf")) { ctx, _ in
    var y = writer.drawHeader(ctx: ctx, subtitle: "Architecture et développement · FR / EN · v1.0.0 · macOS 14+ Apple Silicon")

    y = writer.drawText("Architecture native Swift, performances et sécurité", x: writer.marginX, y: y, width: writer.contentWidth, font: .systemFont(ofSize: 14, weight: .bold))
    y = writer.drawText(
        "mRING est développé en Swift natif (AppKit, SwiftUI, CoreGraphics, ImageIO, CoreImage, Vision, AVFoundation). L'application consomme 0 % de CPU au repos et exécute toutes les conversions sur le Mac.",
        x: writer.marginX, y: y + 4, width: writer.contentWidth, font: .systemFont(ofSize: 10)
    )

    y = writer.drawText("MODULES PRINCIPAUX", x: writer.marginX, y: y + 12, width: writer.contentWidth, font: .systemFont(ofSize: 10, weight: .bold), color: accent)

    let modules: [(String, String)] = [
        ("EventMonitor.swift", "Écoute globale par CGEventTap (clic droit Finder et Bureau, glisser + touche, double-tap). ⌘ + clic droit force le menu macOS."),
        ("FinderSelection.swift", "Résolution sous le pointeur en moins de 1 ms via AXUIElementCopyElementAtPosition (Icônes, Liste, Colonnes, Galerie, Bureau) et multi-sélection."),
        ("FileTypeDetector.swift", "Classification homogène (Images, RAW, Vidéo, Audio). Renvoie nil pour tout fichier non média ou lot mixte afin de laisser le menu macOS s'ouvrir."),
        ("ConversionEngine.swift", "ImageIO, CoreImage, CIRAWFilter et Vision OCR, RAW vers DNG via Adobe DNG Converter CLI, vidéo VideoToolbox et audio via FFmpeg."),
        ("WheelGeometry.swift", "Calcul vectoriel CoreGraphics des secteurs parallèles, congés tangents, texte courbé et détection de survol."),
        ("WheelOverlayController.swift", "Panneau flottant NSPanel non-activant (sans vol de focus) et carte de progression discrète."),
        ("WatchedFolderManager.swift", "Surveillance de dossiers par kqueue (événementiel, sans scrutation périodique)."),
        ("Updater.swift", "Vérification quotidienne des releases GitHub et contrôle strict de la signature Developer ID (équipe 35KLMK53PN).")
    ]

    for (mod, desc) in modules {
        y = writer.drawText("\(mod) : \(desc)", x: writer.marginX, y: y + 3, width: writer.contentWidth, font: .systemFont(ofSize: 9.2), lineSpacing: 2)
    }

    let colW = (writer.contentWidth - 18) / 2
    let col2X = writer.marginX + colW + 18
    var yL = y + 16
    var yR = y + 16

    yL = writer.drawText("SÉCURITÉ ET RESSOURCES (FR)", x: writer.marginX, y: yL, width: colW, font: .systemFont(ofSize: 10, weight: .bold), color: accent)
    let frSec = [
        "• Zéro shell : les binaires externes (FFmpeg, Adobe DNG Converter, zip) reçoivent un tableau d'arguments strict, sans passer par sh -c.",
        "• Originaux intacts : chaque fichier produit reçoit un nom unique et n'écrase jamais la source.",
        "• Mémoire maîtrisée : parallélisme borné (2 à 4 tâches simultanées) et autoreleasepool autour de chaque image et fichier RAW.",
        "• Quatre langues : français, anglais, espagnol, italien, vérifiées par test unitaire de parité des clés.",
        "• Distribution : tests swift test, édition isolée mRING.dev.app, signature Developer ID et notarisation Apple via release.sh."
    ]
    for s in frSec {
        yL = writer.drawText(s, x: writer.marginX, y: yL + 4, width: colW, font: .systemFont(ofSize: 9.5), lineSpacing: 2.5)
    }

    yR = writer.drawText("SECURITY AND EFFICIENCY (EN)", x: col2X, y: yR, width: colW, font: .systemFont(ofSize: 10, weight: .bold), color: accent)
    let enSec = [
        "• No shell invocation: external binaries (FFmpeg, Adobe DNG Converter, zip) receive a strict argument array, never sh -c.",
        "• Originals untouched: every output file gets a unique name and never overwrites the source.",
        "• Bounded memory: capped concurrency (2 to 4 workers) with an autoreleasepool around every image and RAW decode.",
        "• Four languages: French, English, Spanish and Italian, checked by unit test for full key parity.",
        "• Distribution: swift test suite, isolated mRING.dev.app build, Developer ID signing and Apple notarization via release.sh."
    ]
    for s in enSec {
        yR = writer.drawText(s, x: col2X, y: yR + 4, width: colW, font: .systemFont(ofSize: 9.5), lineSpacing: 2.5)
    }

    writer.drawFooter(ctx: ctx, rightText: "github.com/starbudweiser/mRING")
}
