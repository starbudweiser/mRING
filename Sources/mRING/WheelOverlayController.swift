import AppKit
import QuartzCore
import SwiftUI

enum WheelHit: Equatable {
    case outside
    case hub
    case petal(Int)
    case subPetal(Int, Int)
}

/// Vue native CoreGraphics haute précision pour la roue radiale.
/// Par défaut aucun pétale n'est déplié (`activePetalIndex = -1`) : le 2e anneau s'ouvre uniquement au survol.
/// Animations d'apparition chorégraphiées pétale par pétale à 120 ips, timer coupé dès la fin (0 % CPU au repos).
final class WheelCanvasView: NSView {
    var petals: [WheelPetal] = [] { didSet { needsDisplay = true } }
    var mode: WheelMode = .convert { didSet { needsDisplay = true } }
    var skin: WheelSkin = .petales { didSet { needsDisplay = true } }
    var palette: WheelPalette = .socle { didSet { needsDisplay = true } }
    var labelLayout: LabelLayout = .curved { didSet { needsDisplay = true } }
    var isDark: Bool = true { didSet { needsDisplay = true } }
    var sourceBytes: Int64 = 4_800_000 { didSet { needsDisplay = true } }
    var fileCount: Int = 1 { didSet { needsDisplay = true } }

    /// `-1` = roue fermée (aucun format pré-sélectionné, 2e anneau masqué).
    var activePetalIndex: Int = -1 {
        didSet {
            if activePetalIndex != oldValue {
                if activePetalIndex >= 0 {
                    startSubRingAnimation()
                } else {
                    stopSubRingAnimation()
                }
                needsDisplay = true
            }
        }
    }
    var activeSubIndex: Int = -1 { didSet { needsDisplay = true } }

    var onSelect: ((WheelPetal, SubPreset?) -> Void)?
    var onHoverChange: ((Int, Int) -> Void)?
    var onCancel: (() -> Void)?

    private var trackingArea: NSTrackingArea?

    // État d'animation chorégraphiée pétale par pétale (anneau 1 + anneau 2)
    var appearStyle: WheelAnimation = .cascade
    private var appearStartTime: CFTimeInterval = 0
    private var appearActive: Bool = false
    private var appearTimer: Timer?

    // État d'animation d'ouverture du 2e anneau au survol
    private var subStartTime: CFTimeInterval = 0
    private var subActive: Bool = false
    private var subTimer: Timer?
    private var pendingPetalSwitch: DispatchWorkItem?
    private var lastHoverDist: CGFloat = 0

    override var isFlipped: Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
    }

    deinit {
        appearTimer?.invalidate()
        subTimer?.invalidate()
        pendingPetalSwitch?.cancel()
    }

    /// Lance l'animation d'apparition chorégraphiée pétale par pétale (respecte « Réduire les animations »).
    func playAppearAnimation(_ style: WheelAnimation) {
        stopAppearAnimation()
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if style == .none {
            appearActive = false
            needsDisplay = true
            return
        }

        appearStyle = style
        appearStartTime = CACurrentMediaTime()
        appearActive = true
        needsDisplay = true

        let totalDuration: CFTimeInterval = reduce ? 0.14 : (style == .cascade ? 0.30 : (style == .wave ? 0.28 : 0.24))
        appearTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            let dt = CACurrentMediaTime() - self.appearStartTime
            if dt >= totalDuration {
                self.stopAppearAnimation()
            }
            self.needsDisplay = true
        }
        if let t = appearTimer {
            RunLoop.main.add(t, forMode: .common)
        }
    }

    private func stopAppearAnimation() {
        appearTimer?.invalidate()
        appearTimer = nil
        appearActive = false
    }

    private func startSubRingAnimation() {
        stopSubRingAnimation()
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || appearStyle == .none {
            subActive = false
            return
        }
        subStartTime = CACurrentMediaTime()
        subActive = true
        let subDuration: CFTimeInterval
        switch appearStyle {
        case .cascade: subDuration = 0.28
        case .bloom:   subDuration = 0.24
        case .wave:    subDuration = 0.26
        case .iris:    subDuration = 0.26
        case .none:    subDuration = 0.0
        }
        subTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            let dt = CACurrentMediaTime() - self.subStartTime
            if dt >= subDuration {
                self.stopSubRingAnimation()
            }
            self.needsDisplay = true
        }
        if let t = subTimer {
            RunLoop.main.add(t, forMode: .common)
        }
    }

    private func stopSubRingAnimation() {
        subTimer?.invalidate()
        subTimer = nil
        subActive = false
    }

    // MARK: - Courbes d'accélération

    private func clamp01(_ x: CGFloat) -> CGFloat { max(0, min(1, x)) }

    private func easeOutCubic(_ x: CGFloat) -> CGFloat {
        let t = clamp01(x)
        let inv = 1 - t
        return 1 - inv * inv * inv
    }

    private func easeOutBack(_ x: CGFloat, overshoot: CGFloat = 1.15) -> CGFloat {
        let t = clamp01(x) - 1
        return 1 + (overshoot + 1) * t * t * t + overshoot * t * t
    }

    private struct PetalPose {
        let alpha: CGFloat
        let radialOffset: CGFloat
        let scale: CGFloat
        let rotationDeg: CGFloat
    }

    private func petalPose(index i: Int, count n: Int) -> PetalPose {
        guard appearActive else {
            return PetalPose(alpha: 1, radialOffset: 0, scale: 1, rotationDeg: 0)
        }
        let dt = CGFloat(CACurrentMediaTime() - appearStartTime)
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let e = easeOutCubic(dt / 0.13)
            return PetalPose(alpha: e, radialOffset: 0, scale: 1, rotationDeg: 0)
        }

        switch appearStyle {
        case .cascade:
            // Pétale par pétale en cascade horaire (décalage 26 ms chacun)
            let delay = 0.025 + CGFloat(i) * 0.026
            let raw = clamp01((dt - delay) / 0.145)
            let e = easeOutBack(raw, overshoot: 0.9)
            let a = easeOutCubic(raw * 1.25)
            return PetalPose(alpha: a, radialOffset: (1 - e) * -22, scale: 0.88 + 0.12 * e, rotationDeg: 0)

        case .bloom:
            // Éclosion simultanée façon rosace (jaillissement radial + rotation individuelle)
            let raw = clamp01(dt / 0.21)
            let e = easeOutBack(raw, overshoot: 1.0)
            let a = easeOutCubic(raw * 1.3)
            return PetalPose(alpha: a, radialOffset: (1 - e) * -28, scale: 0.82 + 0.18 * e, rotationDeg: (1 - easeOutCubic(raw)) * -18)

        case .wave:
            // Onde symétrique de 12 h vers 6 h (0 -> 1 & 5 -> 2 & 4 -> 3)
            let distFromTop = min(i, n - i)
            let delay = 0.02 + CGFloat(distFromTop) * 0.042
            let raw = clamp01((dt - delay) / 0.15)
            let e = easeOutBack(raw, overshoot: 0.95)
            let a = easeOutCubic(raw * 1.3)
            return PetalPose(alpha: a, radialOffset: (1 - e) * -24, scale: 0.86 + 0.14 * e, rotationDeg: 0)

        case .iris:
            // Diaphragme photo : rotation d'ensemble des lamelles + ouverture
            let raw = clamp01(dt / 0.22)
            let e = easeOutCubic(raw)
            let b = easeOutBack(raw, overshoot: 0.6)
            return PetalPose(alpha: easeOutCubic(raw * 1.4), radialOffset: (1 - b) * -18, scale: 0.85 + 0.15 * b, rotationDeg: (1 - e) * 28)

        case .none:
            return PetalPose(alpha: 1, radialOffset: 0, scale: 1, rotationDeg: 0)
        }
    }

    private func hubPose() -> (alpha: CGFloat, scale: CGFloat) {
        guard appearActive else { return (1, 1) }
        let dt = CGFloat(CACurrentMediaTime() - appearStartTime)
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            return (easeOutCubic(dt / 0.12), 1)
        }
        let raw = clamp01(dt / 0.15)
        let e = easeOutBack(raw, overshoot: 0.8)
        return (easeOutCubic(raw * 1.4), 0.72 + 0.28 * e)
    }

    /// Chorégraphie dédiée du 2e anneau (options de format) : chaque style d'animation a sa propre dynamique.
    private func subPetalPose(subIndex j: Int, count: Int) -> PetalPose {
        guard subActive else { return PetalPose(alpha: 1, radialOffset: 0, scale: 1, rotationDeg: 0) }
        let dt = CGFloat(CACurrentMediaTime() - subStartTime)
        let midIdx = CGFloat(max(0, count - 1)) / 2.0

        switch appearStyle {
        case .cascade:
            // Déploiement séquentiel bloc par bloc de gauche à droite
            let delay = CGFloat(j) * 0.036
            let raw = clamp01((dt - delay) / 0.14)
            let e = easeOutBack(raw, overshoot: 0.9)
            return PetalPose(
                alpha: easeOutCubic(raw * 1.4),
                radialOffset: (1 - e) * -22,
                scale: 0.86 + 0.14 * e,
                rotationDeg: (1 - easeOutCubic(raw)) * -6
            )

        case .bloom:
            // Ouverture en éventail depuis l'axe central du pétale parent
            let raw = clamp01(dt / 0.19)
            let e = easeOutBack(raw, overshoot: 1.15)
            let fanOffset = (CGFloat(j) - midIdx) * -10.0 * (1 - easeOutCubic(raw))
            return PetalPose(
                alpha: easeOutCubic(raw * 1.35),
                radialOffset: (1 - e) * -28,
                scale: 0.78 + 0.22 * e,
                rotationDeg: fanOffset
            )

        case .wave:
            // Onde symétrique depuis le sous-pétale central vers les extrémités
            let dist = abs(CGFloat(j) - midIdx)
            let delay = dist * 0.042
            let raw = clamp01((dt - delay) / 0.15)
            let e = easeOutBack(raw, overshoot: 1.05)
            return PetalPose(
                alpha: easeOutCubic(raw * 1.35),
                radialOffset: (1 - e) * -26,
                scale: 0.84 + 0.16 * e,
                rotationDeg: 0
            )

        case .iris:
            // Ouverture en lamelles d'objectif : rotation tangentielle + glissement radial
            let delay = CGFloat(j) * 0.022
            let raw = clamp01((dt - delay) / 0.16)
            let e = easeOutCubic(raw)
            return PetalPose(
                alpha: easeOutCubic(raw * 1.3),
                radialOffset: (1 - e) * -18,
                scale: 0.90 + 0.10 * e,
                rotationDeg: (1 - e) * 16
            )

        case .none:
            return PetalPose(alpha: 1, radialOffset: 0, scale: 1, rotationDeg: 0)
        }
    }

    // MARK: - Souris & survol

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseExited(with event: NSEvent) {
        pendingPetalSwitch?.cancel()
        pendingPetalSwitch = nil
        if activePetalIndex != -1 || activeSubIndex != -1 {
            activePetalIndex = -1
            activeSubIndex = -1
            onHoverChange?(-1, -1)
        }
    }

    override func mouseMoved(with event: NSEvent) {
        updateHover(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseDragged(with event: NSEvent) {
        updateHover(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        triggerSelection(at: convert(event.locationInWindow, from: nil))
    }

    override func rightMouseUp(with event: NSEvent) {
        triggerSelection(at: convert(event.locationInWindow, from: nil))
    }

    /// Distance angulaire signée la plus courte entre deux angles (en degrés, résultat dans [-180, 180]).
    private func shortestAngleDelta(_ a: CGFloat, _ b: CGFloat) -> CGFloat {
        var d = (a - b).truncatingRemainder(dividingBy: 360.0)
        if d > 180 { d -= 360 }
        if d < -180 { d += 360 }
        return d
    }

    /// Indique si `clockDeg` se trouve dans l'éventail angulaire du 2e anneau du pétale `petalIdx`.
    private func isAngleInSubSpan(_ clockDeg: CGFloat, petalIdx: Int) -> Bool {
        guard petalIdx >= 0 && petalIdx < petals.count else { return false }
        let subs = petals[petalIdx].subPresets
        guard !subs.isEmpty else { return false }
        let n = petals.count
        let step = 360.0 / CGFloat(n)
        let centerDeg = WheelGeometry.normalizedDeg(CGFloat(petalIdx) * step)
        let halfSpan: CGFloat
        if skin == .orbital {
            halfSpan = CGFloat(subs.count) * 11.5 + 10.0
        } else {
            let sectors = WheelGeometry.subSectorAngles(petalIndex: petalIdx, petalCount: n, subCount: subs.count)
            if let first = sectors.first, let last = sectors.last {
                halfSpan = abs(last.a2 - first.a1) / 2.0 + 4.0
            } else {
                halfSpan = step * 0.75
            }
        }
        return abs(shortestAngleDelta(clockDeg, centerDeg)) <= halfSpan
    }

    private func updateHover(at point: CGPoint) {
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let scale = min(bounds.width, bounds.height) / 428.0
        let dx = (point.x - center.x) / max(0.01, scale)
        let dy = (point.y - center.y) / max(0.01, scale)
        let dist = hypot(dx, dy)
        let movingOutward = dist >= lastHoverDist - 0.5
        lastHoverDist = dist
        let rawClock = WheelGeometry.normalizedDeg(90.0 - atan2(dy, dx) * 180.0 / .pi)

        let hit = hitTestWheel(at: point)
        switch hit {
        case .petal(let idx):
            if activePetalIndex >= 0 && idx != activePetalIndex {
                // Couloir de visée vers le 2e anneau : si le pointeur glisse en diagonale vers
                // un sous-pétale gauche/droite en effleurant un pétale voisin, on garde le 2e anneau
                // ouvert pendant 160 ms au lieu de le faire disparaître brutalement.
                let outerRim = (skin == .orbital) ? (WheelGeometry.orbitalRingRadius - 12) : (WheelGeometry.ring1Outer - 32)
                if (movingOutward || dist > outerRim) && isAngleInSubSpan(rawClock, petalIdx: activePetalIndex) {
                    pendingPetalSwitch?.cancel()
                    let work = DispatchWorkItem { [weak self] in
                        guard let self else { return }
                        self.activePetalIndex = idx
                        self.activeSubIndex = -1
                        self.onHoverChange?(idx, -1)
                    }
                    pendingPetalSwitch = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.16, execute: work)
                    return
                }
            }
            pendingPetalSwitch?.cancel()
            pendingPetalSwitch = nil
            if activePetalIndex != idx || activeSubIndex != -1 {
                activePetalIndex = idx
                activeSubIndex = -1
                onHoverChange?(idx, -1)
            }

        case .subPetal(let pIdx, let sIdx):
            pendingPetalSwitch?.cancel()
            pendingPetalSwitch = nil
            if activePetalIndex != pIdx || activeSubIndex != sIdx {
                activePetalIndex = pIdx
                activeSubIndex = sIdx
                onHoverChange?(pIdx, sIdx)
            }

        case .hub:
            pendingPetalSwitch?.cancel()
            pendingPetalSwitch = nil
            if activePetalIndex != -1 || activeSubIndex != -1 {
                activePetalIndex = -1
                activeSubIndex = -1
                onHoverChange?(-1, -1)
            }

        case .outside:
            // Ne jamais refermer le 2e anneau lors de la traversée d'un interstice vers une sous-option
            let sOut = (skin == .orbital)
                ? (WheelGeometry.orbitalSubRingRadius + WheelGeometry.orbitalSubNodeRadius)
                : (labelLayout == .curved ? WheelGeometry.ring2OuterCurved : WheelGeometry.ring2OuterHorizontal)
            if activePetalIndex >= 0 && dist <= sOut + 14 && isAngleInSubSpan(rawClock, petalIdx: activePetalIndex) {
                return
            }
            pendingPetalSwitch?.cancel()
            pendingPetalSwitch = nil
            if activePetalIndex != -1 || activeSubIndex != -1 {
                activePetalIndex = -1
                activeSubIndex = -1
                onHoverChange?(-1, -1)
            }
        }
    }

    private func triggerSelection(at point: CGPoint) {
        let hit = hitTestWheel(at: point)
        switch hit {
        case .petal(let idx) where idx >= 0 && idx < petals.count:
            onSelect?(petals[idx], nil)
        case .subPetal(let pIdx, let sIdx) where pIdx >= 0 && pIdx < petals.count && sIdx >= 0 && sIdx < petals[pIdx].subPresets.count:
            onSelect?(petals[pIdx], petals[pIdx].subPresets[sIdx])
        case .outside, .hub:
            onCancel?()
        default:
            break
        }
    }

    func hitTestWheel(at pt: CGPoint) -> WheelHit {
        guard !petals.isEmpty else { return .outside }
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let scale = min(bounds.width, bounds.height) / 428.0
        let dx = (pt.x - center.x) / max(0.01, scale)
        let dy = (pt.y - center.y) / max(0.01, scale)
        let dist = hypot(dx, dy)

        if skin == .orbital {
            if dist <= WheelGeometry.hubRadius { return .hub }
            let n = petals.count
            let step = 360.0 / CGFloat(n)
            let startOffset = -step / 2.0

            if activePetalIndex >= 0 && activePetalIndex < n {
                let subs = petals[activePetalIndex].subPresets
                let centerDeg = startOffset + (CGFloat(activePetalIndex) + 0.5) * step
                let subStep: CGFloat = 21.0
                let startDeg = centerDeg - (CGFloat(subs.count - 1) * subStep) / 2.0
                for j in 0..<subs.count {
                    let deg = startDeg + CGFloat(j) * subStep
                    let sp = WheelGeometry.point(center: .zero, radius: WheelGeometry.orbitalSubRingRadius, clockDeg: deg)
                    if hypot(dx - sp.x, dy - sp.y) <= WheelGeometry.orbitalSubNodeRadius + 6 {
                        return .subPetal(activePetalIndex, j)
                    }
                }
            }

            for i in 0..<n {
                let deg = startOffset + (CGFloat(i) + 0.5) * step
                let np = WheelGeometry.point(center: .zero, radius: WheelGeometry.orbitalRingRadius, clockDeg: deg)
                if hypot(dx - np.x, dy - np.y) <= WheelGeometry.orbitalNodeRadius + 5 {
                    return .petal(i)
                }
            }
            return .outside
        }

        let hubR = WheelGeometry.hubRadius
        if dist <= hubR { return .hub }

        let rOut = WheelGeometry.ring1Outer
        let sOut = labelLayout == .curved ? WheelGeometry.ring2OuterCurved : WheelGeometry.ring2OuterHorizontal

        let rawClock = WheelGeometry.normalizedDeg(90.0 - atan2(dy, dx) * 180.0 / .pi)
        let n = petals.count
        let step = 360.0 / CGFloat(n)

        // Aucun trou mort entre hubR et rOut
        if dist > hubR && dist <= rOut {
            let shifted = WheelGeometry.normalizedDeg(rawClock + step / 2.0)
            let idx = Int(shifted / step) % n
            return .petal(idx)
        }

        // Pont continu entre rOut et sOut + 8 px : la traversée de l'interstice vers le 2e anneau ne perd jamais le survol
        if dist > rOut && dist <= sOut + 8, activePetalIndex >= 0 && activePetalIndex < n {
            let subs = petals[activePetalIndex].subPresets
            let sectors = WheelGeometry.subSectorAngles(petalIndex: activePetalIndex, petalCount: n, subCount: subs.count)
            for (j, sec) in sectors.enumerated() {
                let a1 = WheelGeometry.normalizedDeg(sec.a1)
                let a2 = WheelGeometry.normalizedDeg(sec.a2)
                if a1 < a2 {
                    if rawClock >= a1 && rawClock <= a2 { return .subPetal(activePetalIndex, j) }
                } else {
                    if rawClock >= a1 || rawClock <= a2 { return .subPetal(activePetalIndex, j) }
                }
            }
        }

        return .outside
    }

    // MARK: - Rendu CoreGraphics

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, !petals.isEmpty else { return }
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        let scale = min(bounds.width, bounds.height) / 428.0
        ctx.saveGState()
        ctx.translateBy(x: bounds.midX, y: bounds.midY)
        ctx.scaleBy(x: scale, y: scale)

        let colors = WheelColors.resolve(palette: palette, isDark: isDark)
        let isMono = skin == .instrument
        let fontTitle = isMono ? NSFont.monospacedSystemFont(ofSize: 12, weight: .bold) : Fonts.ns(12, .bold)
        let fontSub = isMono ? NSFont.monospacedSystemFont(ofSize: 9.5, weight: .medium) : Fonts.ns(9.5, .medium)
        let fontSubRing = isMono ? NSFont.monospacedSystemFont(ofSize: 10.5, weight: .semibold) : Fonts.ns(10.5, .semibold)

        let n = petals.count
        let step = 360.0 / CGFloat(n)
        let startOffset = -step / 2.0
        let activeIdx = (activePetalIndex >= 0 && activePetalIndex < n) ? activePetalIndex : -1

        if skin == .orbital {
            drawOrbital(ctx: ctx, colors: colors, fontTitle: fontTitle, fontSub: fontSub, step: step, startOffset: startOffset, activeIdx: activeIdx)
        } else {
            drawSectored(ctx: ctx, colors: colors, fontTitle: fontTitle, fontSub: fontSub, fontSubRing: fontSubRing, step: step, startOffset: startOffset, activeIdx: activeIdx)
        }

        drawHub(ctx: ctx, colors: colors, activeIdx: activeIdx, isMono: isMono)
        ctx.restoreGState()
    }

    private func drawOrbital(
        ctx: CGContext,
        colors: WheelColors,
        fontTitle: NSFont,
        fontSub: NSFont,
        step: CGFloat,
        startOffset: CGFloat,
        activeIdx: Int
    ) {
        let orbitR = WheelGeometry.orbitalRingRadius
        let nodeR = WheelGeometry.orbitalNodeRadius
        let subOrbitR = WheelGeometry.orbitalSubRingRadius
        let subR = WheelGeometry.orbitalSubNodeRadius
        let n = petals.count

        let hp = hubPose()
        ctx.saveGState()
        ctx.setAlpha(hp.alpha)
        ctx.setStrokeColor(colors.stroke.cgColor)
        ctx.setLineWidth(1)
        ctx.strokeEllipse(in: CGRect(x: -orbitR, y: -orbitR, width: orbitR * 2, height: orbitR * 2))
        ctx.restoreGState()

        // Sous-pastilles uniquement quand un pétale est survolé
        if activeIdx >= 0 {
            let subs = petals[activeIdx].subPresets
            if !subs.isEmpty {
                let centerDeg = startOffset + (CGFloat(activeIdx) + 0.5) * step
                let subStep: CGFloat = 21.0
                let startDeg = centerDeg - (CGFloat(subs.count - 1) * subStep) / 2.0

                let p1 = WheelGeometry.point(center: .zero, radius: orbitR + nodeR, clockDeg: centerDeg)
                let p2 = WheelGeometry.point(center: .zero, radius: subOrbitR - subR, clockDeg: centerDeg)
                ctx.setStrokeColor(colors.accent.cgColor)
                ctx.setLineWidth(1.5)
                ctx.move(to: p1)
                ctx.addLine(to: p2)
                ctx.strokePath()

                for (j, s) in subs.enumerated() {
                    let spose = subPetalPose(subIndex: j, count: subs.count)
                    guard spose.alpha > 0.01 else { continue }
                    let deg = startDeg + CGFloat(j) * subStep + spose.rotationDeg
                    let c = WheelGeometry.point(center: .zero, radius: subOrbitR + spose.radialOffset, clockDeg: deg)
                    let isSub = j == activeSubIndex
                    let sr = subR * spose.scale
                    let rect = CGRect(x: c.x - sr, y: c.y - sr, width: sr * 2, height: sr * 2)

                    ctx.saveGState()
                    ctx.setAlpha(spose.alpha)
                    ctx.setFillColor((isSub ? colors.accent : colors.subBg).cgColor)
                    ctx.fillEllipse(in: rect)
                    ctx.setStrokeColor((isSub ? colors.accent : colors.stroke).cgColor)
                    ctx.setLineWidth(1)
                    ctx.strokeEllipse(in: rect)

                    WheelGeometry.drawWrappedHorizontalText(
                        text: s.label,
                        center: c,
                        font: NSFont.systemFont(ofSize: 9.5, weight: .semibold),
                        color: isSub ? colors.onAccent : colors.text
                    )
                    ctx.restoreGState()
                }
            }
        }

        for (i, petal) in petals.enumerated() {
            let pose = petalPose(index: i, count: n)
            guard pose.alpha > 0.01 else { continue }
            let deg = startOffset + (CGFloat(i) + 0.5) * step + pose.rotationDeg
            let c = WheelGeometry.point(center: .zero, radius: orbitR + pose.radialOffset, clockDeg: deg)
            let isAct = i == activeIdx
            let r = nodeR * pose.scale
            let rect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)

            ctx.saveGState()
            ctx.setAlpha(pose.alpha)
            ctx.setFillColor((isAct ? colors.accent : colors.petalBg).cgColor)
            ctx.fillEllipse(in: rect)
            ctx.setStrokeColor((isAct ? colors.accent : colors.stroke).cgColor)
            ctx.setLineWidth(1)
            ctx.strokeEllipse(in: rect)

            let tColor = isAct ? colors.onAccent : colors.text
            let sColor = isAct ? colors.onAccent.withAlphaComponent(0.85) : colors.textMuted
            drawCenteredText(petal.title, at: CGPoint(x: c.x, y: c.y + 6), font: fontTitle, color: tColor)
            drawCenteredText(petal.subtitle, at: CGPoint(x: c.x, y: c.y - 8), font: fontSub, color: sColor)
            ctx.restoreGState()
        }
    }

    private func drawSectored(
        ctx: CGContext,
        colors: WheelColors,
        fontTitle: NSFont,
        fontSub: NSFont,
        fontSubRing: NSFont,
        step: CGFloat,
        startOffset: CGFloat,
        activeIdx: Int
    ) {
        let isCont = skin == .anneau
        let isInst = skin == .instrument
        let hubR = WheelGeometry.hubRadius
        let gapRing: CGFloat = isCont ? 0 : (isInst ? 3 : 5)
        let gapSec: CGFloat  = isCont ? 0 : (isInst ? 3 : 5)
        let cornerR: CGFloat = isCont ? 0 : (isInst ? 0 : 9)
        let subCornerR: CGFloat = isCont ? 0 : (isInst ? 0 : 7)

        let rIn = hubR + (isCont ? 0 : gapRing)
        let rOut = WheelGeometry.ring1Outer
        let sIn = rOut + (isCont ? 1 : gapRing)
        let sOut = labelLayout == .curved ? WheelGeometry.ring2OuterCurved : WheelGeometry.ring2OuterHorizontal
        let n = petals.count

        if isInst {
            let hp = hubPose()
            ctx.saveGState()
            ctx.setAlpha(hp.alpha)
            ctx.setStrokeColor(colors.stroke.cgColor)
            ctx.setLineWidth(1)
            ctx.setLineDash(phase: 0, lengths: [2, 6])
            let rr = rOut + 12
            ctx.strokeEllipse(in: CGRect(x: -rr, y: -rr, width: rr * 2, height: rr * 2))
            ctx.setLineDash(phase: 0, lengths: [])
            for k in 0..<12 {
                let deg = CGFloat(k) * 30.0
                let p1 = WheelGeometry.point(center: .zero, radius: rOut + 8, clockDeg: deg)
                let p2 = WheelGeometry.point(center: .zero, radius: rOut + 15, clockDeg: deg)
                ctx.move(to: p1)
                ctx.addLine(to: p2)
            }
            ctx.strokePath()
            ctx.restoreGState()
        }

        // Anneau 1 : pétales principaux (animés individuellement pétale par pétale)
        for (i, petal) in petals.enumerated() {
            let pose = petalPose(index: i, count: n)
            guard pose.alpha > 0.01 else { continue }

            let a1 = startOffset + CGFloat(i) * step
            let a2 = startOffset + CGFloat(i + 1) * step
            let mid = (a1 + a2) / 2.0
            let isAct = i == activeIdx

            ctx.saveGState()
            ctx.setAlpha(pose.alpha)
            if pose.rotationDeg != 0 {
                ctx.rotate(by: -pose.rotationDeg * .pi / 180.0)
            }
            if pose.radialOffset != 0 {
                let shift = WheelGeometry.point(center: .zero, radius: pose.radialOffset, clockDeg: mid)
                ctx.translateBy(x: shift.x, y: shift.y)
            }
            if pose.scale != 1.0 {
                ctx.scaleBy(x: pose.scale, y: pose.scale)
            }

            let path = WheelGeometry.exactSectorPath(center: .zero, rIn: rIn, rOut: rOut, a1Deg: a1, a2Deg: a2, gapPx: gapSec, cornerR: cornerR)
            ctx.addPath(path)
            ctx.setFillColor((isAct ? colors.accent : colors.petalBg).cgColor)
            ctx.fillPath()

            ctx.addPath(path)
            ctx.setStrokeColor((isAct ? colors.accent : colors.stroke).cgColor)
            ctx.setLineWidth(1)
            ctx.strokePath()

            let tColor = isAct ? colors.onAccent : colors.text
            let sColor = isAct ? colors.onAccent.withAlphaComponent(0.85) : colors.textMuted
            let rMid = (rIn + rOut) / 2.0

            if labelLayout == .curved {
                let normMid = WheelGeometry.normalizedDeg(mid)
                let isBottom = normMid > 90 && normMid < 270
                let rTitle = isBottom ? (rMid - 8) : (rMid + 8)
                let rSub = isBottom ? (rMid + 8) : (rMid - 8)
                WheelGeometry.drawCurvedText(in: ctx, text: petal.title, center: .zero, radius: rTitle, midDeg: mid, font: fontTitle, color: tColor)
                WheelGeometry.drawCurvedText(in: ctx, text: petal.subtitle, center: .zero, radius: rSub, midDeg: mid, font: fontSub, color: sColor)
            } else {
                let c = WheelGeometry.point(center: .zero, radius: rMid, clockDeg: mid)
                let chordMax = max(44, min(68, 2.0 * rMid * sin((step * .pi / 180.0) / 2.0) - 10))
                drawCenteredText(petal.title, at: CGPoint(x: c.x, y: c.y + 6), font: fontTitle, color: tColor, maxWidth: chordMax)
                drawCenteredText(petal.subtitle, at: CGPoint(x: c.x, y: c.y - 8), font: fontSub, color: sColor, maxWidth: chordMax)
            }
            ctx.restoreGState()
        }

        // Anneau 2 : affiché UNIQUEMENT quand la souris survole un pétale (5 chorégraphies distinctes)
        if activeIdx >= 0 {
            let subs = petals[activeIdx].subPresets
            if !subs.isEmpty {
                let sectors = WheelGeometry.subSectorAngles(petalIndex: activeIdx, petalCount: n, subCount: subs.count)
                for (j, sec) in sectors.enumerated() {
                    let spose = subPetalPose(subIndex: j, count: subs.count)
                    guard spose.alpha > 0.01 else { continue }
                    let isSub = j == activeSubIndex

                    ctx.saveGState()
                    ctx.setAlpha(spose.alpha)
                    if spose.rotationDeg != 0 {
                        ctx.rotate(by: -spose.rotationDeg * .pi / 180.0)
                    }
                    if spose.radialOffset != 0 {
                        let shift = WheelGeometry.point(center: .zero, radius: spose.radialOffset, clockDeg: sec.mid)
                        ctx.translateBy(x: shift.x, y: shift.y)
                    }
                    if spose.scale != 1.0 {
                        ctx.scaleBy(x: spose.scale, y: spose.scale)
                    }

                    let path = WheelGeometry.exactSectorPath(center: .zero, rIn: sIn, rOut: sOut, a1Deg: sec.a1, a2Deg: sec.a2, gapPx: gapSec, cornerR: subCornerR)
                    ctx.addPath(path)
                    ctx.setFillColor((isSub ? colors.accent : colors.subBg).cgColor)
                    ctx.fillPath()

                    ctx.addPath(path)
                    ctx.setStrokeColor((isSub ? colors.accent : colors.stroke).cgColor)
                    ctx.setLineWidth(1)
                    ctx.strokePath()

                    let srMid = (sIn + sOut) / 2.0
                    let lblColor = isSub ? colors.onAccent : colors.text
                    if labelLayout == .curved {
                        WheelGeometry.drawCurvedText(in: ctx, text: subs[j].label, center: .zero, radius: srMid, midDeg: sec.mid, font: fontSubRing, color: lblColor)
                    } else {
                        let c = WheelGeometry.point(center: .zero, radius: srMid, clockDeg: sec.mid)
                        WheelGeometry.drawWrappedHorizontalText(text: subs[j].label, center: c, font: fontSubRing, color: lblColor)
                    }
                    ctx.restoreGState()
                }
            }
        }
    }

    private func drawHub(ctx: CGContext, colors: WheelColors, activeIdx: Int, isMono: Bool) {
        let hp = hubPose()
        ctx.saveGState()
        ctx.setAlpha(hp.alpha)
        ctx.scaleBy(x: hp.scale, y: hp.scale)

        let r = skin == .orbital ? 58.0 : WheelGeometry.hubRadius
        let rect = CGRect(x: -r, y: -r, width: r * 2, height: r * 2)
        ctx.setFillColor(colors.hubBg.cgColor)
        ctx.fillEllipse(in: rect)
        ctx.setStrokeColor(colors.stroke.cgColor)
        ctx.setLineWidth(1)
        ctx.strokeEllipse(in: rect)

        let fMode = isMono ? NSFont.monospacedSystemFont(ofSize: 9.5, weight: .semibold) : NSFont.systemFont(ofSize: 9.5, weight: .semibold)
        let fTitle = isMono ? NSFont.monospacedSystemFont(ofSize: 13, weight: .bold) : NSFont.systemFont(ofSize: 13, weight: .bold)
        let fEst = isMono ? NSFont.monospacedSystemFont(ofSize: 10, weight: .semibold) : NSFont.systemFont(ofSize: 10, weight: .semibold)

        drawCenteredText(mode.shortBadge, at: CGPoint(x: 0, y: 20), font: fMode, color: colors.textMuted)

        if activeIdx >= 0 && activeIdx < petals.count {
            let petal = petals[activeIdx]
            let sub = (activeSubIndex >= 0 && activeSubIndex < petal.subPresets.count) ? petal.subPresets[activeSubIndex] : nil
            let ratio = sub?.ratioEstimate ?? petal.defaultRatio
            let estBytes = Int64(Double(sourceBytes) * ratio)
            let pct = Int(((ratio - 1.0) * 100.0).rounded())
            let estLabel: String
            if ratio == 1.0 {
                estLabel = fileCount > 1 ? L.t("wheel.filesCount", fileCount) : FileTypeDetector.formatBytes(sourceBytes)
            } else if pct < 0 {
                estLabel = "~\(FileTypeDetector.formatBytes(estBytes)) (\(pct) %)"
            } else {
                estLabel = "~\(FileTypeDetector.formatBytes(estBytes))"
            }
            let title = sub != nil ? "\(petal.title) · \(sub!.label)" : petal.title
            drawCenteredText(title, at: CGPoint(x: 0, y: 0), font: fTitle, color: colors.text, maxWidth: 96)
            drawCenteredText(estLabel, at: CGPoint(x: 0, y: -20), font: fEst, color: colors.estText, maxWidth: 94)
        } else {
            // État neutre à l'ouverture : aucun format sélectionné
            let centerTitle = fileCount > 1 ? L.t("wheel.filesCount", fileCount) : "mRING"
            drawCenteredText(centerTitle, at: CGPoint(x: 0, y: 0), font: fTitle, color: colors.text)
            drawCenteredText(FileTypeDetector.formatBytes(sourceBytes), at: CGPoint(x: 0, y: -20), font: fEst, color: colors.textMuted)
        }

        ctx.restoreGState()
    }

    private func drawCenteredText(_ text: String, at point: CGPoint, font: NSFont, color: NSColor, maxWidth: CGFloat? = nil) {
        var usedFont = font
        var attrs: [NSAttributedString.Key: Any] = [.font: usedFont, .foregroundColor: color]
        let ns = text as NSString
        var sz = ns.size(withAttributes: attrs)
        if let limit = maxWidth, sz.width > limit, limit > 12 {
            let ratio = limit / sz.width
            let fittedSize = max(8.0, floor(font.pointSize * ratio * 2.0) / 2.0)
            usedFont = NSFont(descriptor: font.fontDescriptor, size: fittedSize) ?? NSFont.systemFont(ofSize: fittedSize, weight: .semibold)
            attrs = [.font: usedFont, .foregroundColor: color]
            sz = ns.size(withAttributes: attrs)
        }
        ns.draw(at: CGPoint(x: point.x - sz.width / 2.0, y: point.y - sz.height / 2.0), withAttributes: attrs)
    }
}

/// Panneau flottant non-activant pour afficher la roue directement sous le curseur sans voler le focus.
@MainActor
final class WheelOverlayController {
    private var panel: NSPanel?
    private var canvas: WheelCanvasView?
    private var keyMonitor: Any?
    private var clickMonitor: Any?

    func show(
        at screenPoint: NSPoint,
        urls: [URL],
        mediaKind: MediaKind,
        mode: WheelMode,
        settings: AppSettings,
        isDark: Bool,
        onSelect: @escaping (WheelPetal, SubPreset?) -> Void
    ) {
        hide()

        let size: CGFloat = 436
        let screen = NSScreen.screens.first(where: { NSMouseInRect(screenPoint, $0.frame, false) }) ?? NSScreen.main ?? NSScreen.screens[0]
        let vf = screen.visibleFrame

        var x = screenPoint.x - size / 2
        var y = screenPoint.y - size / 2
        x = max(vf.minX + 8, min(vf.maxX - size - 8, x))
        y = max(vf.minY + 8, min(vf.maxY - size - 8, y))

        let p = NSPanel(
            contentRect: NSRect(x: x, y: y, width: size, height: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .floating
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let view = WheelCanvasView(frame: NSRect(x: 0, y: 0, width: size, height: size))
        var activeMode = mode
        view.petals = BuiltinPacks.petals(for: mediaKind, mode: activeMode, preferredPackID: settings.activePackID, qualitySettings: settings.formatQuality)
        view.mode = activeMode
        view.skin = settings.skin
        view.palette = settings.palette
        view.labelLayout = settings.labelLayout
        view.appearStyle = settings.wheelAnimation
        view.isDark = isDark
        view.sourceBytes = max(1, FileTypeDetector.totalBytes(for: urls))
        view.fileCount = urls.count
        view.activePetalIndex = -1 // Fermée par défaut : 2e anneau ouvert uniquement au survol
        view.activeSubIndex = -1
        view.onSelect = { [weak self] petal, sub in
            self?.hide()
            onSelect(petal, sub)
        }
        view.onCancel = { [weak self] in
            self?.hide()
        }

        p.contentView = view
        p.orderFrontRegardless()
        view.playAppearAnimation(settings.wheelAnimation)
        panel = p
        canvas = view

        keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] ev in
            if ev.keyCode == 53 { // Échap
                DispatchQueue.main.async { self?.hide() }
            } else if ev.keyCode == 48 || ev.keyCode == 18 || ev.keyCode == 19 || ev.keyCode == 20 {
                // Tab / 1 / 2 / 3 : bascule instantanée entre les 3 couches (Convertir / Outils / Actions)
                DispatchQueue.main.async {
                    guard let self, let v = self.canvas else { return }
                    let next: WheelMode
                    switch ev.keyCode {
                    case 18: next = .convert
                    case 19: next = .tools
                    case 20: next = .actions
                    default:
                        let all: [WheelMode] = [.convert, .tools, .actions]
                        let idx = all.firstIndex(of: activeMode) ?? 0
                        next = all[(idx + 1) % all.count]
                    }
                    activeMode = next
                    v.mode = activeMode
                    v.activePetalIndex = -1
                    v.activeSubIndex = -1
                    v.petals = BuiltinPacks.petals(for: mediaKind, mode: activeMode, preferredPackID: settings.activePackID, qualitySettings: settings.formatQuality)
                    v.playAppearAnimation(settings.wheelAnimation)
                }
            }
        }
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, let p = self.panel else { return }
            if !NSMouseInRect(NSEvent.mouseLocation, p.frame, false) {
                DispatchQueue.main.async { self.hide() }
            }
        }
    }

    func hide() {
        if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil }
        if let m = clickMonitor { NSEvent.removeMonitor(m); clickMonitor = nil }
        panel?.orderOut(nil)
        panel = nil
        canvas = nil
        MemoryRelief.schedule()
    }
}

/// Carte flottante compacte (haut centre / haut droite / bas centre) OU barre de progression native dans l'icône Finder.
@MainActor
final class ProgressToastController {
    private var panel: NSPanel?
    private var dismissWork: DispatchWorkItem?
    private var publishedProgresses: [URL: Progress] = [:]

    func update(
        progress: ConversionJobProgress,
        isDark: Bool,
        cornerRadius: Double,
        style: ProgressDisplayStyle = .topCenter,
        sourceURLs: [URL] = []
    ) {
        dismissWork?.cancel()

        // Mode natif : barre de progression directement sur l'icône Finder du/des fichier(s) d'origine
        if style == .finderIcon && !sourceURLs.isEmpty && !progress.isError {
            updateFinderIconProgress(urls: sourceURLs, fraction: progress.fraction, isDone: progress.isDone)
            if let p = panel {
                p.orderOut(nil)
                panel = nil
            }
            return
        }

        // Nettoyage si on change de mode en cours de route
        if !publishedProgresses.isEmpty {
            unpublishAllFinderProgress()
        }

        let colors = SocleColors(isDark: isDark)

        let toastView = HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: max(4, cornerRadius * 0.45), style: .continuous)
                    .fill((progress.isError ? colors.danger : colors.success).opacity(0.18))
                    .frame(width: 28, height: 28)
                Image(systemName: progress.isError ? "xmark" : (progress.isDone ? "checkmark" : "arrow.triangle.2.circlepath"))
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(progress.isError ? colors.danger : colors.success)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(progress.title)
                    .font(Fonts.ui(12.5, weight: .semibold))
                    .foregroundColor(colors.text)
                    .lineLimit(1)
                Text(progress.subtitle)
                    .font(Fonts.ui(11))
                    .foregroundColor(colors.textMuted)
                    .lineLimit(1)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(colors.control)
                        Capsule().fill(progress.isError ? colors.danger : colors.accent)
                            .frame(width: geo.size.width * max(0.05, min(1.0, progress.fraction)))
                    }
                }
                .frame(height: 4)
            }
            Text("\(Int((progress.fraction * 100).rounded())) %")
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundColor(colors.accentText)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(width: 360)
        .background(
            RoundedRectangle(cornerRadius: max(6, cornerRadius * 0.8), style: .continuous)
                .fill(colors.floating)
                .overlay(
                    RoundedRectangle(cornerRadius: max(6, cornerRadius * 0.8), style: .continuous)
                        .strokeBorder(colors.border, lineWidth: 0.5)
                )
        )

        let rect = frameRect(for: style)
        if let existing = panel {
            existing.setFrame(rect, display: true)
        } else {
            let p = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.level = .floating
            p.hidesOnDeactivate = false
            p.ignoresMouseEvents = true
            panel = p
        }

        panel?.contentView = NSHostingView(rootView: toastView)
        panel?.orderFrontRegardless()

        if progress.isDone {
            let work = DispatchWorkItem { [weak self] in
                self?.panel?.orderOut(nil)
                self?.panel = nil
            }
            dismissWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.6, execute: work)
        }
    }

    private func frameRect(for style: ProgressDisplayStyle) -> NSRect {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main ?? NSScreen.screens[0]
        let vf = screen.visibleFrame
        let w: CGFloat = 360
        let h: CGFloat = 68
        switch style {
        case .topCenter, .finderIcon:
            return NSRect(x: vf.midX - w / 2, y: vf.maxY - h - 16, width: w, height: h)
        case .topRight:
            return NSRect(x: vf.maxX - w - 18, y: vf.maxY - h - 16, width: w, height: h)
        case .bottomCenter:
            return NSRect(x: vf.midX - w / 2, y: vf.minY + 24, width: w, height: h)
        }
    }

    private func updateFinderIconProgress(urls: [URL], fraction: Double, isDone: Bool) {
        let completed = Int64(max(0, min(1000, (fraction * 1000.0).rounded())))
        for url in urls {
            let prog: Progress
            if let existing = publishedProgresses[url] {
                prog = existing
            } else {
                let p = Progress(parent: nil, userInfo: [
                    .fileURLKey: url,
                    .fileOperationKindKey: Progress.FileOperationKind.copying
                ])
                p.kind = .file
                p.totalUnitCount = 1000
                p.isCancellable = false
                p.isPausable = false
                p.publish()
                publishedProgresses[url] = p
                prog = p
            }
            prog.completedUnitCount = isDone ? 1000 : max(50, completed)
        }

        if isDone {
            let work = DispatchWorkItem { [weak self] in
                self?.unpublishAllFinderProgress()
            }
            dismissWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
        }
    }

    private func unpublishAllFinderProgress() {
        for (_, p) in publishedProgresses {
            p.unpublish()
        }
        publishedProgresses.removeAll()
    }
}

/// Pont SwiftUI pour afficher exactement le même rendu de roue dans la fenêtre de configuration.
struct WheelPreviewRepresentable: NSViewRepresentable {
    let petals: [WheelPetal]
    let mode: WheelMode
    let skin: WheelSkin
    let palette: WheelPalette
    let labelLayout: LabelLayout
    let wheelAnimation: WheelAnimation
    let animationTrigger: Int
    let isDark: Bool
    let sourceBytes: Int64
    @Binding var activePetalIndex: Int

    final class Coordinator {
        var lastTrigger: Int = 0
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WheelCanvasView {
        let view = WheelCanvasView()
        view.activePetalIndex = activePetalIndex
        view.onHoverChange = { pIdx, _ in
            if activePetalIndex != pIdx {
                activePetalIndex = pIdx
            }
        }
        return view
    }

    func updateNSView(_ nsView: WheelCanvasView, context: Context) {
        nsView.petals = petals
        nsView.mode = mode
        nsView.skin = skin
        nsView.palette = palette
        nsView.labelLayout = labelLayout
        nsView.appearStyle = wheelAnimation
        nsView.isDark = isDark
        nsView.sourceBytes = sourceBytes
        nsView.activePetalIndex = activePetalIndex
        if context.coordinator.lastTrigger != animationTrigger {
            context.coordinator.lastTrigger = animationTrigger
            nsView.playAppearAnimation(wheelAnimation)
        }
    }
}
