import AppKit
import CoreGraphics
import Foundation

// Génère assets/AppIcon-1024.png (squircle 824 px sur canevas 1024 px, 100 % plat, sans ombre ni contour)
let size: CGFloat = 1024
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(size),
    pixelsHigh: Int(size),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!

NSGraphicsContext.saveGraphicsState()
let nsCtx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = nsCtx
let ctx = nsCtx.cgContext
ctx.setAllowsAntialiasing(true)
ctx.setShouldAntialias(true)

// Fond squircle plat 824×824 centré (rayon continu ~186 px)
let inset: CGFloat = 100
let sqRect = CGRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
let sqPath = CGPath(roundedRect: sqRect, cornerWidth: 186, cornerHeight: 186, transform: nil)
ctx.addPath(sqPath)
ctx.setFillColor(CGColor(srgbRed: 0.11, green: 0.11, blue: 0.125, alpha: 1.0)) // #1c1c1f
ctx.fillPath()

// Roue radiale 6 pétales géométriques plats centrés
let center = CGPoint(x: size / 2, y: size / 2)
let rIn: CGFloat = 115
let rOut: CGFloat = 290
let gapPx: CGFloat = 26
let h = gapPx / 2.0
let step: CGFloat = 60.0

for i in 0..<6 {
    let a1Deg = -30.0 + CGFloat(i) * step
    let a2Deg = a1Deg + step
    let dInDeg = asin(h / rIn) * 180.0 / .pi
    let dOutDeg = asin(h / rOut) * 180.0 / .pi

    func cgAngle(_ deg: CGFloat) -> CGFloat { (90.0 - deg) * .pi / 180.0 }
    func pt(_ r: CGFloat, _ deg: CGFloat) -> CGPoint {
        let a = cgAngle(deg)
        return CGPoint(x: center.x + r * cos(a), y: center.y + r * sin(a))
    }

    let p = CGMutablePath()
    p.move(to: pt(rOut, a1Deg + dOutDeg))
    p.addArc(center: center, radius: rOut, startAngle: cgAngle(a1Deg + dOutDeg), endAngle: cgAngle(a2Deg - dOutDeg), clockwise: true)
    p.addLine(to: pt(rIn, a2Deg - dInDeg))
    p.addArc(center: center, radius: rIn, startAngle: cgAngle(a2Deg - dInDeg), endAngle: cgAngle(a1Deg + dInDeg), clockwise: false)
    p.closeSubpath()

    ctx.addPath(p)
    if i == 0 {
        // Pétale actif en orange marque mRING (#ff6b35)
        ctx.setFillColor(CGColor(srgbRed: 1.0, green: 0.42, blue: 0.21, alpha: 1.0))
    } else {
        ctx.setFillColor(CGColor(srgbRed: 0.96, green: 0.96, blue: 0.97, alpha: 1.0))
    }
    ctx.fillPath()
}

// Moyeu central
ctx.setFillColor(CGColor(srgbRed: 0.11, green: 0.11, blue: 0.125, alpha: 1.0))
ctx.fillEllipse(in: CGRect(x: center.x - 86, y: center.y - 86, width: 172, height: 172))
ctx.setFillColor(CGColor(srgbRed: 1.0, green: 0.42, blue: 0.21, alpha: 1.0))
ctx.fillEllipse(in: CGRect(x: center.x - 42, y: center.y - 42, width: 84, height: 84))

NSGraphicsContext.restoreGraphicsState()

let outDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("assets")
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
let pngData = rep.representation(using: .png, properties: [:])!
try pngData.write(to: outDir.appendingPathComponent("AppIcon-1024.png"))
print("OK: assets/AppIcon-1024.png")
