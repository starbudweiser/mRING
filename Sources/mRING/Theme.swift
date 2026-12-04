import AppKit
import SwiftUI

enum AppThemeMode: String, Codable, CaseIterable {
    case dark, light, auto
}

struct SocleColors {
    let isDark: Bool

    var bg: Color { isDark ? Color(hex: 0x131316) : Color(hex: 0xECE3D0) }
    var bgNS: NSColor { isDark ? NSColor(hex: 0x131316) : NSColor(hex: 0xECE3D0) }
    var surface: Color { isDark ? Color(hex: 0x1C1C1F) : Color(hex: 0xF7F1E3) }
    var surfaceRaised: Color { isDark ? Color(hex: 0x232327) : Color(hex: 0xF7F1E3) }
    var sunken: Color { isDark ? Color(hex: 0x101013) : Color(hex: 0xE6DCC4) }
    var floating: Color { isDark ? Color(hex: 0x2C2C31) : Color(hex: 0xFBF7EC) }
    var control: Color { isDark ? Color(hex: 0x2C2C31) : Color(hex: 0xE1D6BD) }
    var controlHover: Color { isDark ? Color(hex: 0x38383E) : Color(hex: 0xD8CBAE) }
    var selected: Color { isDark ? Color.white.opacity(0.14) : Color(hex: 0xDBCDAE) }
    var border: Color { isDark ? Color.white.opacity(0.10) : Color(hex: 0xD6C9AB) }
    var text: Color { isDark ? Color(hex: 0xF5F5F7) : Color(hex: 0x2B2619) }
    var textMuted: Color { isDark ? Color(hex: 0x98989F) : Color(hex: 0x5C533D) }
    // Accent orange sable (#E78A4E) en sombre avec texte sombre AAA, orange sable profond (#C2641A) en clair sable
    var accent: Color { isDark ? Color(hex: 0xE78A4E) : Color(hex: 0xC2641A) }
    var accentText: Color { isDark ? Color(hex: 0xE78A4E) : Color(hex: 0x9E4E10) }
    var onAccent: Color { isDark ? Color(hex: 0x131316) : .white }
    var brand: Color { isDark ? Color(hex: 0xE78A4E) : Color(hex: 0xC2641A) }
    var brandNS: NSColor { isDark ? NSColor(hex: 0xE78A4E) : NSColor(hex: 0xC2641A) }
    var success: Color { isDark ? Color(hex: 0x30D158) : Color(hex: 0x276038) }
    var warning: Color { isDark ? Color(hex: 0xFF9F0A) : Color(hex: 0x764B06) }
    var danger: Color { isDark ? Color(hex: 0xFF453A) : Color(hex: 0x9E2C1B) }
}

struct WheelColors {
    let petalBg: NSColor
    let subBg: NSColor
    let hubBg: NSColor
    let stroke: NSColor
    let text: NSColor
    let textMuted: NSColor
    let accent: NSColor
    let onAccent: NSColor
    let estText: NSColor

    static func resolve(palette: WheelPalette, isDark: Bool) -> WheelColors {
        switch (palette, isDark) {
        case (.socle, true):
            return WheelColors(
                petalBg: NSColor(hex: 0x232327), subBg: NSColor(hex: 0x2C2C31), hubBg: NSColor(hex: 0x1C1C1F),
                stroke: NSColor(hex: 0x3A3A42), text: NSColor(hex: 0xF5F5F7), textMuted: NSColor(hex: 0x98989F),
                accent: NSColor(hex: 0xE78A4E), onAccent: NSColor(hex: 0x131316), estText: NSColor(hex: 0xE78A4E)
            )
        case (.socle, false):
            return WheelColors(
                petalBg: NSColor(hex: 0xF7F1E3), subBg: NSColor(hex: 0xE1D6BD), hubBg: NSColor(hex: 0xECE3D0),
                stroke: NSColor(hex: 0xC7B896), text: NSColor(hex: 0x2B2619), textMuted: NSColor(hex: 0x5C533D),
                accent: NSColor(hex: 0xC2641A), onAccent: .white, estText: NSColor(hex: 0x9E4E10)
            )
        case (.mat, true):
            return WheelColors(
                petalBg: NSColor(hex: 0x1E1E22), subBg: NSColor(hex: 0x2A2A2F), hubBg: NSColor(hex: 0x161619),
                stroke: NSColor(hex: 0x38383F), text: NSColor(hex: 0xF5F5F7), textMuted: NSColor(hex: 0x9A9AA2),
                accent: NSColor(hex: 0xF5F5F7), onAccent: NSColor(hex: 0x131316), estText: NSColor(hex: 0xF5F5F7)
            )
        case (.mat, false):
            return WheelColors(
                petalBg: NSColor(hex: 0xF4EFE2), subBg: NSColor(hex: 0xE4DBC6), hubBg: NSColor(hex: 0xECE3D0),
                stroke: NSColor(hex: 0xC5B99E), text: NSColor(hex: 0x221E14), textMuted: NSColor(hex: 0x615844),
                accent: NSColor(hex: 0x221E14), onAccent: NSColor(hex: 0xF7F1E3), estText: NSColor(hex: 0x221E14)
            )
        case (.chaud, true):
            return WheelColors(
                petalBg: NSColor(hex: 0x26201D), subBg: NSColor(hex: 0x332924), hubBg: NSColor(hex: 0x1C1715),
                stroke: NSColor(hex: 0x473830), text: NSColor(hex: 0xF7EFE9), textMuted: NSColor(hex: 0xB9A598),
                accent: NSColor(hex: 0xE06D3B), onAccent: .white, estText: NSColor(hex: 0xF4A261)
            )
        case (.chaud, false):
            return WheelColors(
                petalBg: NSColor(hex: 0xF8EFE4), subBg: NSColor(hex: 0xECDCC8), hubBg: NSColor(hex: 0xF2E4D3),
                stroke: NSColor(hex: 0xD7BEA3), text: NSColor(hex: 0x332116), textMuted: NSColor(hex: 0x6E5240),
                accent: NSColor(hex: 0xC95424), onAccent: .white, estText: NSColor(hex: 0xB44619)
            )
        case (.froid, true):
            return WheelColors(
                petalBg: NSColor(hex: 0x1C2229), subBg: NSColor(hex: 0x252F3A), hubBg: NSColor(hex: 0x151A20),
                stroke: NSColor(hex: 0x334150), text: NSColor(hex: 0xEEF5FB), textMuted: NSColor(hex: 0x94A9BE),
                accent: NSColor(hex: 0x1CA7D8), onAccent: NSColor(hex: 0x0B1922), estText: NSColor(hex: 0x56CCF2)
            )
        case (.froid, false):
            return WheelColors(
                petalBg: NSColor(hex: 0xEAF2F6), subBg: NSColor(hex: 0xD6E5EE), hubBg: NSColor(hex: 0xE1ECF2),
                stroke: NSColor(hex: 0xB5CCD9), text: NSColor(hex: 0x142633), textMuted: NSColor(hex: 0x466275),
                accent: NSColor(hex: 0x0284C7), onAccent: .white, estText: NSColor(hex: 0x0369A1)
            )
        case (.pastel, true):
            return WheelColors(
                petalBg: NSColor(hex: 0x25262C), subBg: NSColor(hex: 0x31333B), hubBg: NSColor(hex: 0x1D1E24),
                stroke: NSColor(hex: 0x424552), text: NSColor(hex: 0xF2F2F7), textMuted: NSColor(hex: 0xA9ACB8),
                accent: NSColor(hex: 0x8EC5A8), onAccent: NSColor(hex: 0x14261C), estText: NSColor(hex: 0xA9D8BF)
            )
        case (.pastel, false):
            return WheelColors(
                petalBg: NSColor(hex: 0xF5F2EB), subBg: NSColor(hex: 0xE6E1D8), hubBg: NSColor(hex: 0xEDE8DF),
                stroke: NSColor(hex: 0xCFC8BC), text: NSColor(hex: 0x282622), textMuted: NSColor(hex: 0x625E56),
                accent: NSColor(hex: 0x6FA88B), onAccent: .white, estText: NSColor(hex: 0x3D7559)
            )
        }
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: alpha
        )
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: alpha
        )
    }
}

/// Règle Socle « Nom de l'appli » : la lettre minuscule « m » prend la couleur de marque.
struct BrandTitle: View {
    let colors: SocleColors
    var size: CGFloat = 15

    var body: some View {
        HStack(spacing: 0) {
            Text("m").foregroundColor(colors.brand)
            Text("RING").foregroundColor(colors.text)
        }
        .font(.system(size: size, weight: .bold))
    }
}

enum BrandAttributed {
    static func string(_ text: String, font: NSFont, textColor: NSColor, brandColor: NSColor, centered: Bool = false) -> NSAttributedString {
        let p = NSMutableParagraphStyle()
        p.alignment = centered ? .center : .left
        let attr = NSMutableAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: textColor,
            .paragraphStyle: p
        ])
        let ns = text as NSString
        var searchRange = NSRange(location: 0, length: ns.length)
        while true {
            let found = ns.range(of: "mRING", options: [], range: searchRange)
            if found.location == NSNotFound { break }
            attr.addAttribute(.foregroundColor, value: brandColor, range: NSRange(location: found.location, length: 1))
            let next = found.location + found.length
            searchRange = NSRange(location: next, length: ns.length - next)
        }
        return attr
    }
}
