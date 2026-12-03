// mRING — option Socle « Police très lisible » : Atkinson Hyperlegible Next (licence OFL), police système par défaut.
import AppKit
import CoreText
import SwiftUI

enum Fonts {
    static let family = "Atkinson Hyperlegible Next"
    nonisolated(unsafe) static var legible = false

    private static let registered: Bool = {
        guard let url = Bundle.main.url(forResource: "AtkinsonHyperlegibleNext", withExtension: "ttf", subdirectory: "fonts") else {
            return false
        }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        return NSFontManager.shared.availableMembers(ofFontFamily: family)?.isEmpty == false
    }()

    /// La police du système reste en place si la police livrée ne peut pas être chargée.
    static func apply(_ on: Bool) {
        legible = on && registered
    }

    static func ns(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        let system = NSFont.systemFont(ofSize: size, weight: weight)
        guard legible else { return system }
        let traits: [NSFontDescriptor.TraitKey: Any] = [.weight: weight]
        let d = NSFontDescriptor(fontAttributes: [.family: family, .traits: traits])
        return NSFont(descriptor: d, size: size) ?? system
    }

    static func ui(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        legible ? .custom(family, fixedSize: size).weight(weight) : .system(size: size, weight: weight)
    }
}

/// Compatibilité minimale avec `InterfaceZoom.swift` de Socle (sans NSToolbar recouvert).
@MainActor
enum WindowChrome {
    static let barHeight: CGFloat = 52
    static var scale: CGFloat = 1

    static func placeButtons(_ window: NSWindow) {
        // Les boutons de fenêtre natifs macOS restent alignés dans la barre unifiée.
        _ = window
    }
}
