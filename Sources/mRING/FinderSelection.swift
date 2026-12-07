import AppKit
import ApplicationServices
import Foundation

/// Lecture ultra-rapide (< 1 ms) des fichiers Finder sous le curseur via l'API Accessibilité (AXUIElement),
/// compatible vues Icônes, Liste, Colonnes, Galerie et Bureau, avec gestion de la multi-sélection.
final class FinderSelectionReader {
    static let shared = FinderSelectionReader()

    /// Compilé seulement au premier double appui d'une touche dans le Finder (seul usage) : compiler charge le moteur
    /// AppleScript et le dictionnaire du Finder (environ 14 Mo gardés ensuite), inutile pour le clic droit.
    private lazy var compiledScript: NSAppleScript? = {
        let source = """
        tell application "Finder"
            set sel to selection
            if (count of sel) is 0 then return ""
            set outList to {}
            repeat with itemRef in sel
                try
                    set end of outList to POSIX path of (itemRef as alias)
                end try
            end repeat
            set AppleScript's text item delimiters to linefeed
            return outList as text
        end tell
        """
        let script = NSAppleScript(source: source)
        var err: NSDictionary?
        script?.compileAndReturnError(&err)
        return script
    }()

    /// Détecte le ou les fichiers Finder exactement sous le pointeur (coordonnées Quartz top-left).
    /// Retourne `[]` si le clic n'est pas sur un fichier Finder (ex. zone vide, autre appli).
    func finderFileURLs(atQuartzPoint pt: CGPoint) -> [URL] {
        let systemWide = AXUIElementCreateSystemWide()
        var hitRef: AXUIElement?
        guard AXUIElementCopyElementAtPosition(systemWide, Float(pt.x), Float(pt.y), &hitRef) == .success,
              let hit = hitRef else {
            Self.log("AX hit=nil at \(pt)")
            return []
        }

        // Vérifie que l'élément sous le curseur appartient au Finder (fenêtre Finder ou Bureau)
        var pid: pid_t = 0
        guard AXUIElementGetPid(hit, &pid) == .success,
              NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.finder" else {
            return []
        }

        let hitRole = axRole(of: hit) ?? "?"
        // Remonte la hiérarchie pour trouver : l'élément fichier, le conteneur de sélection, et la fenêtre (pour AXDocument)
        var clickedURL: URL?
        var clickedRowOrItem: AXUIElement?
        var containerForSelection: AXUIElement?
        var windowElement: AXUIElement?
        var isDesktop = false

        var current: AXUIElement? = hit
        for _ in 0..<10 {
            guard let el = current else { break }
            let role = axRole(of: el) ?? ""

            if clickedURL == nil {
                clickedURL = extractDirectURL(from: el)
                if clickedURL == nil, (role == (kAXRowRole as String) || role == (kAXCellRole as String) || role == (kAXGroupRole as String)) {
                    clickedURL = extractDirectURLFromChildren(el, maxDepth: 2)
                }
            }

            if clickedRowOrItem == nil {
                if role == (kAXRowRole as String) || role == (kAXCellRole as String) ||
                   (role == (kAXGroupRole as String) && (axFilenameOrTitle(of: el) != nil)) {
                    clickedRowOrItem = el
                }
            }

            if containerForSelection == nil {
                if role == (kAXOutlineRole as String) || role == (kAXListRole as String) ||
                   role == (kAXGroupRole as String) || role == "AXIconView" || role == "AXBrowser" {
                    if hasSelectedChildren(el) {
                        containerForSelection = el
                    }
                }
            }

            if role == (kAXWindowRole as String) {
                windowElement = el
            }
            if role == (kAXScrollAreaRole as String),
               let desc = axStringAttr(el, kAXDescriptionAttribute as CFString)?.lowercased(),
               desc.contains("desktop") || desc.contains("bureau") {
                isDesktop = true
            }

            current = axParent(of: el)
        }

        // Dossier parent de la fenêtre Finder (ou ~/Desktop pour le Bureau)
        let folderURL = resolveFolderURL(window: windowElement, isDesktop: isDesktop)

        // Stratégie 2 : si AXURL absent (vue Liste / Colonnes), reconstruire depuis AXFilename / AXValue + dossier fenêtre
        if clickedURL == nil {
            let candidateName = axFilenameOrTitle(of: hit) ?? clickedRowOrItem.flatMap { axFilenameOrTitle(of: $0) }
            if let name = candidateName, let folder = folderURL {
                let candidate = folder.appendingPathComponent(name)
                if FileManager.default.fileExists(atPath: candidate.path) {
                    clickedURL = candidate
                }
            }
        }

        // Stratégie 3 : si on a cliqué sur une ligne/cellule/texte dans Finder mais dans un sous-dossier déplié
        // dont le chemin diffère de la fenêtre, utilise la sélection Finder si le nom correspond.
        if clickedURL == nil, let item = clickedRowOrItem ?? (hitRole == (kAXStaticTextRole as String) || hitRole == (kAXTextFieldRole as String) ? hit : nil) {
            let name = axFilenameOrTitle(of: item)
            let sel = selectedFinderURLs()
            if let name, let match = sel.first(where: { $0.lastPathComponent == name }) {
                clickedURL = match
            } else if !sel.isEmpty && isElementSelected(item) {
                Self.log("Resolved via selected Finder fallback: \(sel.map(\.lastPathComponent))")
                return sel
            }
        }

        guard let targetURL = clickedURL else {
            Self.log("No file URL under cursor (role=\(hitRole), folder=\(folderURL?.path ?? "nil"))")
            return []
        }

        // Multi-sélection : si le fichier cliqué appartient à une sélection multiple, retourner toute la sélection
        if let container = containerForSelection {
            let selected = extractSelectedURLs(from: container, folderURL: folderURL)
            if selected.count > 1 && selected.contains(where: { $0.standardizedFileURL == targetURL.standardizedFileURL }) {
                Self.log("Multi-selection resolved: \(selected.count) files")
                return selected
            }
        }

        Self.log("Single file resolved: \(targetURL.lastPathComponent) (role=\(hitRole))")
        return [targetURL]
    }

    func selectedFinderURLs() -> [URL] {
        guard let script = compiledScript else { return [] }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        guard error == nil, let raw = result.stringValue, !raw.isEmpty else { return [] }
        return raw
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map { URL(fileURLWithPath: String($0)) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func draggedFileURLs() -> [URL] {
        let pb = NSPasteboard(name: .drag)
        guard let items = pb.readObjects(forClasses: [NSURL.self], options: [
            .urlReadingFileURLsOnly: true
        ]) as? [URL] else {
            return []
        }
        return items.filter { $0.isFileURL && FileManager.default.fileExists(atPath: $0.path) }
    }

    // MARK: - Helpers AXUIElement

    private func resolveFolderURL(window: AXUIElement?, isDesktop: Bool) -> URL? {
        if let w = window {
            if let doc = axStringAttr(w, kAXDocumentAttribute as CFString),
               let url = URL(string: doc), url.isFileURL {
                return url
            }
            if let url = extractDirectURL(from: w) {
                return url
            }
        }
        if isDesktop || window == nil {
            return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        }
        return nil
    }

    private func axRole(of el: AXUIElement) -> String? {
        axStringAttr(el, kAXRoleAttribute as CFString)
    }

    private func axStringAttr(_ el: AXUIElement, _ attr: CFString) -> String? {
        var val: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr, &val) == .success else { return nil }
        return val as? String
    }

    private func isElementSelected(_ el: AXUIElement) -> Bool {
        var val: CFTypeRef?
        if AXUIElementCopyAttributeValue(el, kAXSelectedAttribute as CFString, &val) == .success,
           let b = val as? Bool {
            return b
        }
        return false
    }

    private func axFilenameOrTitle(of el: AXUIElement) -> String? {
        if let fn = axStringAttr(el, "AXFilename" as CFString), !fn.isEmpty { return fn }
        if let v = axStringAttr(el, kAXValueAttribute as CFString), !v.isEmpty, v.contains(".") { return v }
        if let t = axStringAttr(el, kAXTitleAttribute as CFString), !t.isEmpty, t.contains(".") { return t }
        // Cherche dans les enfants immédiats (ex. AXRow → AXCell → AXTextField)
        var val: CFTypeRef?
        if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &val) == .success,
           let children = val as? [AXUIElement] {
            for child in children.prefix(4) {
                if let fn = axStringAttr(child, "AXFilename" as CFString), !fn.isEmpty { return fn }
                if let v = axStringAttr(child, kAXValueAttribute as CFString), !v.isEmpty, v.contains(".") { return v }
                if let t = axStringAttr(child, kAXTitleAttribute as CFString), !t.isEmpty, t.contains(".") { return t }
                var subVal: CFTypeRef?
                if AXUIElementCopyAttributeValue(child, kAXChildrenAttribute as CFString, &subVal) == .success,
                   let subs = subVal as? [AXUIElement] {
                    for sub in subs.prefix(3) {
                        if let v = axStringAttr(sub, kAXValueAttribute as CFString), !v.isEmpty, v.contains(".") { return v }
                    }
                }
            }
        }
        return nil
    }

    private func axParent(of el: AXUIElement) -> AXUIElement? {
        var val: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXParentAttribute as CFString, &val) == .success, let ref = val else { return nil }
        return (ref as! AXUIElement)
    }

    private func extractDirectURL(from el: AXUIElement) -> URL? {
        var val: CFTypeRef?
        if AXUIElementCopyAttributeValue(el, kAXURLAttribute as CFString, &val) == .success, let ref = val {
            if let url = ref as? URL, url.isFileURL { return url }
            if let str = ref as? String, let url = URL(string: str), url.isFileURL { return url }
        }
        return nil
    }

    private func extractDirectURLFromChildren(_ el: AXUIElement, maxDepth: Int) -> URL? {
        guard maxDepth > 0 else { return nil }
        var val: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &val) == .success,
              let children = val as? [AXUIElement] else { return nil }
        for child in children.prefix(6) {
            if let url = extractDirectURL(from: child) { return url }
            if let deeper = extractDirectURLFromChildren(child, maxDepth: maxDepth - 1) { return deeper }
        }
        return nil
    }

    private func hasSelectedChildren(_ el: AXUIElement) -> Bool {
        var val: CFTypeRef?
        if AXUIElementCopyAttributeValue(el, kAXSelectedChildrenAttribute as CFString, &val) == .success,
           let arr = val as? [AXUIElement], !arr.isEmpty {
            return true
        }
        if AXUIElementCopyAttributeValue(el, kAXSelectedRowsAttribute as CFString, &val) == .success,
           let arr = val as? [AXUIElement], !arr.isEmpty {
            return true
        }
        return false
    }

    private func extractSelectedURLs(from container: AXUIElement, folderURL: URL?) -> [URL] {
        var val: CFTypeRef?
        var elements: [AXUIElement] = []
        if AXUIElementCopyAttributeValue(container, kAXSelectedChildrenAttribute as CFString, &val) == .success,
           let arr = val as? [AXUIElement], !arr.isEmpty {
            elements = arr
        } else if AXUIElementCopyAttributeValue(container, kAXSelectedRowsAttribute as CFString, &val) == .success,
                  let arr = val as? [AXUIElement], !arr.isEmpty {
            elements = arr
        }

        var urls: [URL] = []
        var seen = Set<String>()
        for el in elements {
            var resolved = extractDirectURL(from: el) ?? extractDirectURLFromChildren(el, maxDepth: 2)
            if resolved == nil, let name = axFilenameOrTitle(of: el), let folder = folderURL {
                let candidate = folder.appendingPathComponent(name)
                if FileManager.default.fileExists(atPath: candidate.path) {
                    resolved = candidate
                }
            }
            if let u = resolved {
                let key = u.standardizedFileURL.path
                if seen.insert(key).inserted {
                    urls.append(u)
                }
            }
        }
        return urls
    }

    static func log(_ msg: String) {
        // Silencieux en production (zéro écriture disque par clic)
    }
}
