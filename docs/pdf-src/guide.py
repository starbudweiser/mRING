"""mRING, document « Guide d'utilisation » (FR | EN)."""
from socle_pdf import *

d = Doc("guide", ("Guide d'utilisation", "User Guide"), "cover-guide.jpg")
d.cover(("Maîtriser la roue radiale, les skins flat, les packs de recettes, les dossiers surveillés et les réglages système.",
         "Master the radial wheel, flat skins, preset packs, watched folders and system settings."))
d.toc()

# 1 -------------------------------------------------------------------------------------------------------------------------------
d.opener("1", ("Roue et déclenchement", "Wheel and triggers"),
         ("Comprendre l'écran principal et l'ouverture au clic droit.",
          "Understand the main window and right-click detection."),
         "wheel.jpg", ("Roue", "Wheel"))

d.add(title(("Roue", "Wheel"), ("L'espace de travail", "The workspace")) +
      shot_marked("atelier", [(11, 22), (38, 13), (42, 26), (44, 62), (82, 28), (82, 62)],
            [("Navigation latérale : Roue et skins, Packs et recettes, Dossiers surveillés, File et historique, Applis exclues et Réglages.", "Sidebar navigation: Wheel & skins, Packs & recipes, Watched folders, Queue & history, Excluded apps and Settings."),
             ("Modes de roue : ⇧ Convertir, ⌃ Outils et ⌥ Actions, et types de médias : Images, RAW, Vidéos, Audio.", "Wheel modes: ⇧ Convert, ⌃ Tools and ⌥ Actions, plus media types: Images, RAW, Videos, Audio."),
             ("Sélecteurs de skin (4 styles flat), de palette couleur (5 thèmes) et de disposition de texte (courbé ou horizontal).", "Selectors for skin (4 flat styles), color palette (5 themes) and label layout (curved or horizontal)."),
             ("Aperçu interactif identique à la roue flottante : survolez un pétale pour ouvrir le deuxième anneau et lire le poids estimé au centre.", "Interactive preview identical to the floating wheel: hover a petal to open the second ring and read the estimated size at the hub."),
             ("Six packs préconfigurés (Équilibré, Photographe, Créateur Web, Monteur Vidéo, Audio / Podcast, Partage rapide).", "Six ready-to-use packs (Balanced, Photographer, Web Creator, Video Editor, Audio / Podcast, Quick Share)."),
             ("Pétales actifs du pack sélectionné et historique récent des conversions avec gain de place.", "Active petals for the selected pack and recent conversion history with size savings.")]),
      ("Roue", "Wheel"))

# 2 -------------------------------------------------------------------------------------------------------------------------------
d.opener("2", ("Skins, thèmes et packs", "Skins, themes and packs"),
         ("Adapter la géométrie et les couleurs à votre manière de travailler.",
          "Match the geometry and colors to the way you work."),
         "packs.jpg", ("Apparence", "Appearance"), right=True)

d.add(title(("Apparence", "Appearance"), ("Clair sable et skins", "Sand light and skins")) +
      shot("light", ("La fenêtre et la roue en thème clair sable (#ece3d0, surfaces #f7f1e3) avec l'accent orange sable (#c2641a). Chaque skin reste 100 % plat, sans flou ni transparence.",
                     "The window and wheel in sand light mode (#ece3d0, surfaces #f7f1e3) with the sand-orange accent (#c2641a). Every skin stays 100% flat, with no blur or transparency.")) +
      bullets([("Pétales mats : secteurs à écarts parallèles constants et congés tangents.", "Matte petals: sectors with constant parallel gaps and tangent fillets."),
               ("Anneau continu : roue monobloc divisée par des filets nets de 1 px.", "Continuous ring: solid wheel split by crisp 1 px radial lines."),
               ("Pastilles orbitales : cercles équidistants sur orbite avec satellites alignés.", "Orbital dots: evenly spaced circles on an orbit with aligned satellites."),
               ("Instrument : angles vifs (0 px), repères angulaires et police monospace.", "Instrument: sharp 0 px corners, radial tick marks and monospace type.")]),
      ("Apparence", "Appearance"))

# 3 -------------------------------------------------------------------------------------------------------------------------------
d.opener("3", ("Formats et RAW vers DNG", "Formats and RAW to DNG"),
         ("Les moteurs locaux utilisés pour chaque famille de fichiers.",
          "The local engines used for each media family."),
         "settings.jpg", ("Formats", "Formats"))

d.add(title(("Formats", "Formats"), ("Formats pris en charge", "Supported formats")) +
      table((["Type détecté", "Formats et outils disponibles"], ["Detected type", "Available formats and tools"]),
            [(["Images", "JPG, WEBP, AVIF, PNG, HEIC, PDF, ICO, redimensionnement, suppression EXIF/GPS, OCR Apple Vision"], ["Images", "JPG, WEBP, AVIF, PNG, HEIC, PDF, ICO, resize, EXIF/GPS strip, Apple Vision OCR"]),
             (["Photos RAW", "CR2, CR3, NEF, ARW, RAF, ORF, RW2, PEF → DNG sans perte (Adobe DNG Converter), TIFF 16 bits P3/sRGB, JPG Q95, Client 2048 px"], ["RAW photos", "CR2, CR3, NEF, ARW, RAF, ORF, RW2, PEF → lossless DNG (Adobe DNG Converter), 16-bit TIFF P3/sRGB, JPG Q95, Client 2048 px"]),
             (["Vidéos", "MP4 H.264 et HEVC (VideoToolbox Apple Silicon), ProRes Proxy/LT, objectif < 25 Mo, GIF, extraction audio, suppression son"], ["Videos", "MP4 H.264 and HEVC (Apple Silicon VideoToolbox), ProRes Proxy/LT, < 25 MB target, GIF, audio extract, mute"]),
             (["Audio", "MP3, M4A (AAC AudioToolbox), FLAC, OPUS, WAV 24 bits, normalisation −14 / −16 LUFS, mixage Mono"], ["Audio", "MP3, M4A (AAC AudioToolbox), FLAC, OPUS, 24-bit WAV, −14 / −16 LUFS loudness, Mono mix"]),
             (["Actions (⌥)", "ZIP sans .DS_Store, AirDrop natif, copie du chemin POSIX ou du nom, réunion en PDF, ouverture du Terminal"], ["Actions (⌥)", "Clean ZIP without .DS_Store, native AirDrop, copy POSIX path or name, merge to PDF, open Terminal"])]) +
      note(("Les dossiers surveillés utilisent kqueue (0 % de CPU au repos) pour convertir automatiquement les fichiers déposés dedans, sans jamais boucler sur les fichiers déjà convertis.",
            "Watched folders use kqueue (0% idle CPU) to convert incoming files automatically without ever looping on already converted outputs.")),
      ("Formats", "Formats"))

# 4 -------------------------------------------------------------------------------------------------------------------------------
d.chapter("4", ("Système et exclusions", "System and exclusions"))
d.add(title(("Système", "System"), ("Intégration macOS", "macOS integration")) +
      table((["Réglage", "Comportement"], ["Setting", "Behavior"]),
            [(["Présence", "Barre de menus seule, Dock seul ou Les deux, appliqué instantanément sans redémarrer (compatible mHUB)"], ["Presence", "Menu bar only, Dock only or Both, applied live without restarting (mHUB compatible)"]),
             (["Service système", "Lancement silencieux à l'ouverture de session via SMAppService (ou LaunchAgent utilisateur) et actualisation du service Finder"], ["System service", "Silent launch at login via SMAppService (or user LaunchAgent) plus Finder service refresh"]),
             (["Applis exclues", "Ajout en un clic depuis les applications ouvertes en mémoire ou depuis /Applications : la roue y reste fermée"], ["Excluded apps", "One-click exclude from currently running apps or from /Applications: the wheel stays closed there"]),
             (["Déclenchement", "Clic droit direct par défaut (⌘ + clic droit = menu macOS), ou sur touche ⇧ / ⌥ / ⌃ au choix"], ["Trigger", "Direct right-click by default (⌘ + right-click = macOS menu), or gated by ⇧ / ⌥ / ⌃"]),
             (["Mises à jour", "Recherche quotidienne des releases GitHub et vérification stricte de la signature Developer ID avant remplacement"], ["Updates", "Daily GitHub release check with strict Developer ID signature verification before replacing"])]) +
      identity("mRING · DESKTOP MAC TOOLKIT", "mRING · DESKTOP MAC TOOLKIT") +
      note(("Cliquez sur « Autoriser… » dans mRING et suivez les étapes affichées (avant macOS 27.3 : Réglages Système > Confidentialité et sécurité > Accessibilité). Une seule fois suffit : la signature Developer ID stable conserve l'autorisation d'une mise à jour à l'autre.",
            "Click “Allow…” in mRING and follow the steps on screen (before macOS 27.3: System Settings > Privacy & Security > Accessibility). Once is enough: the stable Developer ID signature keeps the permission across updates.")),
      ("Système", "System"))
