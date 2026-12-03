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

/// Compatibilité complète avec `InterfaceZoom.swift` de Socle (règle macOS 27 : pas de NSToolbar vide).
@MainActor
enum WindowChrome {
    static let barHeight: CGFloat = 52
    static var scale: CGFloat = 1
    private static var shownHeight: CGFloat { barHeight * scale }

    static func apply(_ window: NSWindow) {
        window.styleMask.insert(.fullSizeContentView)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.titlebarSeparatorStyle = .none
        watch(window)
    }

    private static func watch(_ window: NSWindow) {
        guard let container = window.standardWindowButton(.closeButton)?.superview?.superview else { return }
        container.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: container, queue: nil) { [weak window, weak container] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if let window, let container, abs(container.frame.height - shownHeight) > 0.5 {
                        placeButtons(window)
                    }
                }
            }
        }
    }

    static func placeButtons(_ window: NSWindow) {
        guard !window.styleMask.contains(.fullScreen),
              let close = window.standardWindowButton(.closeButton),
              let container = close.superview?.superview else { return }
        container.frame = NSRect(x: 0, y: window.frame.height - shownHeight, width: window.frame.width, height: shownHeight)
        close.superview?.frame = container.bounds
        for (i, kind) in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].enumerated() {
            guard let button = window.standardWindowButton(kind) else { continue }
            button.setFrameOrigin(NSPoint(x: 20 + CGFloat(i) * 23, y: (shownHeight - button.frame.height) / 2))
        }
    }
}
