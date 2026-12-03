import AppKit

/// Fenêtre « À propos » conforme au modèle de référence Socle (`swift/AboutWindow.swift`).
@MainActor
enum AboutWindow {
    private static var window: NSWindow?
    private static let sideMargin: CGFloat = 28
    private static let textWidth: CGFloat = 300
    private static let supportURL = URL(string: "https://github.com/sponsors/starbudweiser")!

    private final class SupportOpener: NSObject {
        @MainActor @objc func openSupport() { NSWorkspace.shared.open(AboutWindow.supportURL) }
    }
    private static let opener = SupportOpener()

    static func show(isDark: Bool) {
        window?.close()
        let w = makeWindow(isDark: isDark)
        centerWindow(w)
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window = w
    }

    private static func centerWindow(_ w: NSWindow) {
        if NSApp.activationPolicy() == .regular,
           let host = NSApp.windows.first(where: { $0 !== w && $0.isVisible && $0.canBecomeMain }) {
            let f = host.frame
            w.setFrameOrigin(NSPoint(x: f.midX - w.frame.width / 2, y: f.midY - w.frame.height / 2))
            return
        }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main ?? NSScreen.screens[0]
        let v = screen.visibleFrame
        w.setFrameOrigin(NSPoint(x: v.midX - w.frame.width / 2, y: v.midY - w.frame.height / 2))
    }

    private static func makeWindow(isDark: Bool) -> NSWindow {
        let c = SocleColors(isDark: isDark)
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = info["CFBundleVersion"] as? String ?? "1"

        func label(_ text: String, size: CGFloat = 12, bold: Bool = false, secondary: Bool = false) -> NSTextField {
            let field = NSTextField(wrappingLabelWithString: text)
            let font = bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size)
            let color: NSColor = secondary ? NSColor(c.textMuted) : NSColor(c.text)
            field.attributedStringValue = BrandAttributed.string(text, font: font, textColor: color, brandColor: c.brandNS, centered: true)
            field.alignment = .center
            field.preferredMaxLayoutWidth = textWidth
            field.isSelectable = false
            field.translatesAutoresizingMaskIntoConstraints = false
            field.widthAnchor.constraint(lessThanOrEqualToConstant: textWidth).isActive = true
            return field
        }

        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 84).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 84).isActive = true

        let supportBtn = NSButton(title: "", target: opener, action: #selector(SupportOpener.openSupport))
        supportBtn.isBordered = false
        supportBtn.attributedTitle = NSAttributedString(string: "♥ " + L.t("about.support"), attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor(c.text),
            .underlineStyle: NSUnderlineStyle.single.rawValue
        ])

        let views: [NSView] = [
            icon,
            label("mRING", size: 17, bold: true),
            label(L.t("about.version", version, build), secondary: true),
            label(L.t("about.tagline")),
            label(L.t("about.authors"), bold: true),
            label(L.t("about.license")),
            label(L.t("about.disclaimer"), secondary: true),
            label(L.t("about.credit"), secondary: true),
            supportBtn
        ]

        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 12
        stack.setCustomSpacing(6, after: views[1])
        stack.setCustomSpacing(18, after: views[2])
        stack.edgeInsets = NSEdgeInsets(top: 38, left: sideMargin, bottom: 28, right: sideMargin)
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.widthAnchor.constraint(equalToConstant: textWidth + 2 * sideMargin).isActive = true

        let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        w.title = L.t("about.menu")
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.backgroundColor = c.bgNS
        w.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        w.isReleasedWhenClosed = false
        w.contentView = stack
        w.layoutIfNeeded()
        w.setContentSize(stack.fittingSize)
        return w
    }
}
