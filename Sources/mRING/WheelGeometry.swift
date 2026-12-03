import AppKit
import CoreGraphics
import Foundation

/// Géométrie euclidienne exacte pour la roue radiale 100 % flat :
/// - Écarts strictement parallèles à distance constante `gapPx`
/// - Congés tangents C1 exacts aux 4 sommets de chaque secteur
/// - Pétale 0 centré à 12 h
/// - Texte courbé le long de l'arc (retournement automatique en bas pour rester lisible à l'endroit)
enum WheelGeometry {
    static let hubRadius: CGFloat = 62
    static let ring1Outer: CGFloat = 136
    static let ring2OuterCurved: CGFloat = 184
    static let ring2OuterHorizontal: CGFloat = 192
    static let orbitalRingRadius: CGFloat = 112
    static let orbitalNodeRadius: CGFloat = 34
    static let orbitalSubRingRadius: CGFloat = 178
    static let orbitalSubNodeRadius: CGFloat = 26

    /// Convertit un angle en degrés (0° = 12 h, sens horaire) vers radians CoreGraphics (axe Y vers le haut).
    static func cgAngle(fromClockDeg deg: CGFloat) -> CGFloat {
        (90.0 - deg) * .pi / 180.0
    }

    static func point(center: CGPoint, radius: CGFloat, clockDeg: CGFloat) -> CGPoint {
        let a = cgAngle(fromClockDeg: clockDeg)
        return CGPoint(x: center.x + radius * cos(a), y: center.y + radius * sin(a))
    }

    /// Point sur une droite parallèle au rayon `clockDeg` à distance perpendiculaire `offset` (+ = sens horaire).
    static func offsetPoint(center: CGPoint, clockDeg: CGFloat, radialDist: CGFloat, clockwiseOffset: CGFloat) -> CGPoint {
        let a = cgAngle(fromClockDeg: clockDeg)
        let ca = cos(a), sa = sin(a)
        // En repère Y vers le haut, le vecteur normal dans le sens horaire est (sa, -ca)
        return CGPoint(
            x: center.x + radialDist * ca + clockwiseOffset * sa,
            y: center.y + radialDist * sa - clockwiseOffset * ca
        )
    }

    /// Construit le CGPath exact d'un secteur annulaire à écarts parallèles constants et congés tangents C1.
    static func exactSectorPath(
        center: CGPoint,
        rIn: CGFloat,
        rOut: CGFloat,
        a1Deg: CGFloat,
        a2Deg: CGFloat,
        gapPx: CGFloat,
        cornerR: CGFloat
    ) -> CGPath {
        let path = CGMutablePath()
        let h = gapPx / 2.0
        let spanRad = abs(a2Deg - a1Deg) * .pi / 180.0
        let maxCr = min(cornerR, (rOut - rIn) * 0.42, max(0, (rIn * spanRad - gapPx) * 0.42))
        let cr = max(0, maxCr)

        if cr < 0.25 {
            let dInDeg = asin(min(0.95, h / max(1, rIn))) * 180.0 / .pi
            let dOutDeg = asin(min(0.95, h / max(1, rOut))) * 180.0 / .pi
            let p1 = point(center: center, radius: rOut, clockDeg: a1Deg + dOutDeg)
            path.move(to: p1)
            path.addArc(center: center, radius: rOut, startAngle: cgAngle(fromClockDeg: a1Deg + dOutDeg), endAngle: cgAngle(fromClockDeg: a2Deg - dOutDeg), clockwise: true)
            let p3 = point(center: center, radius: rIn, clockDeg: a2Deg - dInDeg)
            path.addLine(to: p3)
            path.addArc(center: center, radius: rIn, startAngle: cgAngle(fromClockDeg: a2Deg - dInDeg), endAngle: cgAngle(fromClockDeg: a1Deg + dInDeg), clockwise: false)
            path.closeSubpath()
            return path
        }

        let phiOutDeg = asin(min(0.95, (h + cr) / max(1, rOut - cr))) * 180.0 / .pi
        let phiInDeg  = asin(min(0.95, (h + cr) / max(1, rIn + cr))) * 180.0 / .pi
        let distOut = (rOut - cr) * cos(phiOutDeg * .pi / 180.0)
        let distIn  = (rIn + cr) * cos(phiInDeg * .pi / 180.0)

        let o1Edge = offsetPoint(center: center, clockDeg: a1Deg, radialDist: distOut, clockwiseOffset: h)
        let o1Arc  = point(center: center, radius: rOut, clockDeg: a1Deg + phiOutDeg)
        let o1Ctrl = offsetPoint(center: center, clockDeg: a1Deg, radialDist: rOut, clockwiseOffset: h)

        let o2Edge = offsetPoint(center: center, clockDeg: a2Deg, radialDist: distOut, clockwiseOffset: -h)
        let o2Ctrl = offsetPoint(center: center, clockDeg: a2Deg, radialDist: rOut, clockwiseOffset: -h)

        let i2Edge = offsetPoint(center: center, clockDeg: a2Deg, radialDist: distIn, clockwiseOffset: -h)
        let i2Arc  = point(center: center, radius: rIn, clockDeg: a2Deg - phiInDeg)
        let i2Ctrl = offsetPoint(center: center, clockDeg: a2Deg, radialDist: rIn, clockwiseOffset: -h)

        let i1Edge = offsetPoint(center: center, clockDeg: a1Deg, radialDist: distIn, clockwiseOffset: h)
        let i1Ctrl = offsetPoint(center: center, clockDeg: a1Deg, radialDist: rIn, clockwiseOffset: h)

        path.move(to: o1Edge)
        path.addQuadCurve(to: o1Arc, control: o1Ctrl)
        path.addArc(center: center, radius: rOut, startAngle: cgAngle(fromClockDeg: a1Deg + phiOutDeg), endAngle: cgAngle(fromClockDeg: a2Deg - phiOutDeg), clockwise: true)
        path.addQuadCurve(to: o2Edge, control: o2Ctrl)
        path.addLine(to: i2Edge)
        path.addQuadCurve(to: i2Arc, control: i2Ctrl)
        path.addArc(center: center, radius: rIn, startAngle: cgAngle(fromClockDeg: a2Deg - phiInDeg), endAngle: cgAngle(fromClockDeg: a1Deg + phiInDeg), clockwise: false)
        path.addQuadCurve(to: i1Edge, control: i1Ctrl)
        path.closeSubpath()
        return path
    }

    static func normalizedDeg(_ deg: CGFloat) -> CGFloat {
        let m = deg.truncatingRemainder(dividingBy: 360)
        return m < 0 ? m + 360 : m
    }

    /// Calcule les bornes angulaires des sous-pétales autour du pétale actif.
    static func subSectorAngles(petalIndex: Int, petalCount: Int, subCount: Int) -> [(a1: CGFloat, a2: CGFloat, mid: CGFloat)] {
        guard petalCount > 0, subCount > 0 else { return [] }
        let step = 360.0 / CGFloat(petalCount)
        let startOffset = -step / 2.0
        let centerDeg = startOffset + (CGFloat(petalIndex) + 0.5) * step
        let totalSpan = subCount <= 2 ? max(step, 68) : min(118, CGFloat(subCount) * 32)
        let subSpan = totalSpan / CGFloat(subCount)
        let startDeg = centerDeg - totalSpan / 2.0
        return (0..<subCount).map { j in
            let a1 = startDeg + CGFloat(j) * subSpan
            let a2 = startDeg + CGFloat(j + 1) * subSpan
            return (a1, a2, (a1 + a2) / 2.0)
        }
    }

    /// Dessine un texte courbé le long d'un arc de cercle exact (toujours à l'endroit, centré sur `midDeg`).
    static func drawCurvedText(
        in ctx: CGContext,
        text: String,
        center: CGPoint,
        radius: CGFloat,
        midDeg: CGFloat,
        font: NSFont,
        color: NSColor
    ) {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let chars = Array(text)
        guard !chars.isEmpty else { return }

        let widths: [CGFloat] = chars.map { ch in
            let s = String(ch) as NSString
            return max(3.5, s.size(withAttributes: attrs).width + 0.4)
        }
        let totalWidth = widths.reduce(0, +)
        let totalAngleDeg = (totalWidth / max(1, radius)) * 180.0 / .pi

        let normMid = normalizedDeg(midDeg)
        let isBottom = normMid > 90 && normMid < 270

        var cursorDeg = isBottom ? (midDeg + totalAngleDeg / 2.0) : (midDeg - totalAngleDeg / 2.0)

        for (i, ch) in chars.enumerated() {
            let w = widths[i]
            let halfDeg = (w / 2.0 / max(1, radius)) * 180.0 / .pi
            let charDeg = isBottom ? (cursorDeg - halfDeg) : (cursorDeg + halfDeg)
            cursorDeg = isBottom ? (cursorDeg - halfDeg * 2.0) : (cursorDeg + halfDeg * 2.0)

            let p = point(center: center, radius: radius, clockDeg: charDeg)
            let rotRad = (isBottom ? (180.0 - charDeg) : -charDeg) * .pi / 180.0

            ctx.saveGState()
            ctx.translateBy(x: p.x, y: p.y)
            ctx.rotate(by: rotRad)
            let s = String(ch) as NSString
            let sz = s.size(withAttributes: attrs)
            s.draw(at: CGPoint(x: -sz.width / 2.0, y: -sz.height / 2.0), withAttributes: attrs)
            ctx.restoreGState()
        }
    }

    /// Dessine un texte horizontal avec retour sur 2 lignes automatique s'il dépasse la largeur disponible.
    static func drawWrappedHorizontalText(
        text: String,
        center: CGPoint,
        font: NSFont,
        color: NSColor,
        maxCharsSingleLine: Int = 7
    ) {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        if text.count <= maxCharsSingleLine || !text.contains(" ") {
            let usedFont = text.count > 8 ? NSFont.systemFont(ofSize: max(9, font.pointSize - 1), weight: .semibold) : font
            let usedAttrs: [NSAttributedString.Key: Any] = [.font: usedFont, .foregroundColor: color]
            let s = text as NSString
            let sz = s.size(withAttributes: usedAttrs)
            s.draw(at: CGPoint(x: center.x - sz.width / 2.0, y: center.y - sz.height / 2.0), withAttributes: usedAttrs)
            return
        }

        let parts = text.split(separator: " ", maxSplits: 1).map(String.init)
        let l1 = parts[0] as NSString
        let l2 = (parts.count > 1 ? parts[1] : "") as NSString
        let s1 = l1.size(withAttributes: attrs)
        let s2 = l2.size(withAttributes: attrs)
        l1.draw(at: CGPoint(x: center.x - s1.width / 2.0, y: center.y + 0.5), withAttributes: attrs)
        l2.draw(at: CGPoint(x: center.x - s2.width / 2.0, y: center.y - s2.height - 0.5), withAttributes: attrs)
    }
}
