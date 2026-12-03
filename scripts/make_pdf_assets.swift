import AppKit
import CoreGraphics
import Foundation

/// Génère les illustrations éditoriales 100 % flat (1600×1130) pour les couvertures et intercalaires Socle PDF.
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let imgDir = root.appendingPathComponent("docs/img")
try FileManager.default.createDirectory(at: imgDir, withIntermediateDirectories: true)

func saveJPG(_ name: String, width: Int = 1600, height: Int = 1130, draw: (CGContext, CGRect) -> Void) {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    let nsCtx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = nsCtx
    let ctx = nsCtx.cgContext
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    draw(ctx, CGRect(x: 0, y: 0, width: width, height: height))
    NSGraphicsContext.restoreGraphicsState()
    if let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.92]) {
        try? data.write(to: imgDir.appendingPathComponent(name))
    }
}

func drawRadialArt(ctx: CGContext, rect: CGRect, bg: CGColor, ring: CGColor, active: CGColor, stroke: CGColor, centerOffset: CGPoint, scale: CGFloat, activeIdx: Int) {
    ctx.setFillColor(bg)
    ctx.fill(rect)

    let cx = rect.midX + centerOffset.x
    let cy = rect.midY + centerOffset.y
    let center = CGPoint(x: cx, y: cy)

    // Cercles concentriques fins de grille
    ctx.setStrokeColor(stroke)
    ctx.setLineWidth(1.5)
    for mult: CGFloat in [0.95, 1.38, 1.78] {
        let rr = 220 * scale * mult
        ctx.strokeEllipse(in: CGRect(x: cx - rr, y: cy - rr, width: rr * 2, height: rr * 2))
    }

    let rIn: CGFloat = 115 * scale
    let rOut: CGFloat = 275 * scale
    let sIn: CGFloat = 290 * scale
    let sOut: CGFloat = 385 * scale
    let gap: CGFloat = 12 * scale
    let h = gap / 2

    func cgAngle(_ deg: CGFloat) -> CGFloat { (90 - deg) * .pi / 180 }
    func pt(_ r: CGFloat, _ deg: CGFloat) -> CGPoint {
        let a = cgAngle(deg)
        return CGPoint(x: center.x + r * cos(a), y: center.y + r * sin(a))
    }
    func sector(_ r1: CGFloat, _ r2: CGFloat, _ a1: CGFloat, _ a2: CGFloat) -> CGPath {
        let d1 = asin(min(0.9, h / r1)) * 180 / .pi
        let d2 = asin(min(0.9, h / r2)) * 180 / .pi
        let p = CGMutablePath()
        p.move(to: pt(r2, a1 + d2))
        p.addArc(center: center, radius: r2, startAngle: cgAngle(a1 + d2), endAngle: cgAngle(a2 - d2), clockwise: true)
        p.addLine(to: pt(r1, a2 - d1))
        p.addArc(center: center, radius: r1, startAngle: cgAngle(a2 - d1), endAngle: cgAngle(a1 + d1), clockwise: false)
        p.closeSubpath()
        return p
    }

    for i in 0..<6 {
        let a1 = -30 + CGFloat(i) * 60
        let a2 = a1 + 60
        let p = sector(rIn, rOut, a1, a2)
        ctx.addPath(p)
        ctx.setFillColor(i == activeIdx ? active : ring)
        ctx.fillPath()
        ctx.addPath(p)
        ctx.setStrokeColor(stroke)
        ctx.setLineWidth(1.5)
        ctx.strokePath()
    }

    // 2e anneau sur le pétale actif
    let cDeg = -30 + (CGFloat(activeIdx) + 0.5) * 60
    for j in 0..<3 {
        let sa1 = cDeg - 48 + CGFloat(j) * 32
        let sa2 = sa1 + 32
        let p = sector(sIn, sOut, sa1, sa2)
        ctx.addPath(p)
        ctx.setFillColor(j == 1 ? active : ring)
        ctx.fillPath()
        ctx.addPath(p)
        ctx.setStrokeColor(stroke)
        ctx.setLineWidth(1.5)
        ctx.strokePath()
    }

    let hubR = rIn - gap
    ctx.setFillColor(bg)
    ctx.fillEllipse(in: CGRect(x: cx - hubR, y: cy - hubR, width: hubR * 2, height: hubR * 2))
    ctx.setStrokeColor(stroke)
    ctx.setLineWidth(2)
    ctx.strokeEllipse(in: CGRect(x: cx - hubR, y: cy - hubR, width: hubR * 2, height: hubR * 2))
}

let darkBg     = CGColor(srgbRed: 0.075, green: 0.075, blue: 0.086, alpha: 1) // #131316
let darkRing   = CGColor(srgbRed: 0.137, green: 0.137, blue: 0.153, alpha: 1) // #232327
let darkStroke = CGColor(srgbRed: 0.22,  green: 0.22,  blue: 0.25,  alpha: 1)
let orange     = CGColor(srgbRed: 1.0,   green: 0.42,  blue: 0.21,  alpha: 1) // #ff6b35
let blue       = CGColor(srgbRed: 0.04,  green: 0.52,  blue: 1.0,   alpha: 1) // #0a84ff
let sandBg     = CGColor(srgbRed: 0.925, green: 0.890, blue: 0.816, alpha: 1) // #ece3d0
let sandRing   = CGColor(srgbRed: 0.969, green: 0.945, blue: 0.890, alpha: 1) // #f7f1e3
let sandStroke = CGColor(srgbRed: 0.839, green: 0.788, blue: 0.671, alpha: 1)
let sandAccent = CGColor(srgbRed: 0.761, green: 0.392, blue: 0.102, alpha: 1) // #c2641a

saveJPG("cover-presentation.jpg") { drawRadialArt(ctx: $0, rect: $1, bg: darkBg, ring: darkRing, active: orange, stroke: darkStroke, centerOffset: CGPoint(x: 220, y: 20), scale: 1.35, activeIdx: 0) }
saveJPG("cover-guide.jpg")        { drawRadialArt(ctx: $0, rect: $1, bg: darkBg, ring: darkRing, active: blue,   stroke: darkStroke, centerOffset: CGPoint(x: 210, y: -30), scale: 1.3, activeIdx: 1) }
saveJPG("why.jpg")                { drawRadialArt(ctx: $0, rect: $1, bg: sandBg, ring: sandRing, active: sandAccent, stroke: sandStroke, centerOffset: CGPoint(x: 0, y: 0), scale: 1.15, activeIdx: 0) }
saveJPG("how.jpg")                { drawRadialArt(ctx: $0, rect: $1, bg: darkBg, ring: darkRing, active: orange, stroke: darkStroke, centerOffset: CGPoint(x: -60, y: 0), scale: 1.15, activeIdx: 2) }
saveJPG("brief.jpg")              { drawRadialArt(ctx: $0, rect: $1, bg: sandBg, ring: sandRing, active: sandAccent, stroke: sandStroke, centerOffset: CGPoint(x: 60, y: 20), scale: 1.1, activeIdx: 4) }
saveJPG("wheel.jpg")              { drawRadialArt(ctx: $0, rect: $1, bg: darkBg, ring: darkRing, active: blue,   stroke: darkStroke, centerOffset: CGPoint(x: 0, y: 0), scale: 1.2, activeIdx: 0) }
saveJPG("packs.jpg")              { drawRadialArt(ctx: $0, rect: $1, bg: sandBg, ring: sandRing, active: sandAccent, stroke: sandStroke, centerOffset: CGPoint(x: 0, y: -20), scale: 1.15, activeIdx: 1) }
saveJPG("settings.jpg")           { drawRadialArt(ctx: $0, rect: $1, bg: darkBg, ring: darkRing, active: orange, stroke: darkStroke, centerOffset: CGPoint(x: 40, y: 20), scale: 1.1, activeIdx: 5) }

print("OK: 8 editorial images generated in docs/img/")
