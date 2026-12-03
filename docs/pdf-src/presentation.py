"""mRING, document « Présentation » (FR | EN)."""
from socle_pdf import *

d = Doc("presentation", ("Présentation", "Overview"), "cover-presentation.jpg")
d.cover(("Convertir images, photos RAW, vidéos et sons d'un clic droit sur Mac, sans quitter le Finder.",
         "Convert images, RAW photos, videos and audio with a right-click on Mac, without leaving Finder."))
d.toc()

# 1 -------------------------------------------------------------------------------------------------------------------------------
d.opener("1", ("Pourquoi mRING", "Why mRING"),
         ("Ouvrir un logiciel lourd ou un site web juste pour passer un PNG en WEBP ou un RAW en DNG fait perdre du temps. mRING tient dans une roue sous le pointeur.",
          "Opening a heavy app or a website just to turn a PNG into WEBP or a RAW into DNG wastes time. mRING lives in a wheel right under your pointer."),
         "why.jpg", ("Présentation", "Overview"))

d.add(title(("Présentation", "Overview"), ("Ce que l'appli fait à votre place", "What the app handles for you")) +
      cards([("Clic droit intelligent", "mRING détecte en moins d'une milliseconde le type du fichier (ou du lot homogène) sous votre souris. Sur un dossier, un texte ou une sélection mixte, macOS ouvre son menu contextuel habituel.",
              "Smart right-click", "mRING detects the file type (or homogeneous batch) under your pointer in under a millisecond. On folders, documents or mixed selections, macOS opens its regular contextual menu."),
             ("Deux anneaux, zéro dialogue", "Survolez un pétale pour ouvrir son deuxième anneau de réglages (qualité, largeur, débit, aperçu DNG). Le centre annonce le poids estimé avant même de relâcher.",
              "Two rings, no dialog", "Hover a petal to open its second ring of presets (quality, width, bitrate, DNG preview). The center hub shows the estimated output size before you release."),
             ("100 % local et matériel", "Images via ImageIO, CoreImage et Vision, RAW vers DNG sans perte via Adobe DNG Converter, vidéos accélérées par VideoToolbox sur Apple Silicon. Aucun fichier ne quitte le Mac.",
              "100% local and hardware-accelerated", "Images through ImageIO, CoreImage and Vision, lossless RAW to DNG via Adobe DNG Converter, videos accelerated by VideoToolbox on Apple Silicon. Files never leave your Mac."),
             ("Personnalisation flat", "Quatre skins géométriques 100 % flat, cinq palettes couleur, deux dispositions de libellés (courbé dans le pétale ou horizontal) et six packs de recettes prêts à l'emploi.",
              "Flat customization", "Four geometric flat skins, five color palettes, two label layouts (curved along the petal or horizontal) and six ready-to-use preset packs.")]),
      ("Présentation", "Overview"))

d.add(title(("Atelier", "Workspace"), ("La fenêtre de réglage", "The configuration window")) +
      shot("atelier", ("À gauche, la navigation, les déclencheurs et les économies de disque. Au centre, l'aperçu interactif de la roue (4 skins, 5 palettes, texte courbé ou horizontal). À droite, les 6 packs de recettes.",
                       "On the left, navigation, triggers and disk savings. In the center, the interactive wheel preview (4 skins, 5 palettes, curved or horizontal labels). On the right, the 6 preset packs.")),
      ("Présentation", "Overview"))

# 2 -------------------------------------------------------------------------------------------------------------------------------
d.opener("2", ("Comment ça marche", "How it works"),
         ("Clic droit dans le Finder, survol d'un pétale, conversion en arrière-plan.",
          "Right-click in Finder, pick a petal, convert in the background."),
         "how.jpg", ("Fonctionnement", "How it works"), right=True)

d.add(title(("Fonctionnement", "How it works"), ("En quatre étapes", "In four steps")) +
      steps([("<b>Cliquer droit sur un média.</b> Dans le Finder ou sur le Bureau, cliquez droit sur une image, un RAW, une vidéo, un son ou un lot homogène. La roue s'ouvre sous le pointeur sans voler le focus.",
              "<b>Right-click a media file.</b> In Finder or on the Desktop, right-click an image, RAW photo, video, audio file or homogeneous batch. The wheel opens under the pointer without stealing focus."),
             ("<b>Choisir le format ou le sous-réglage.</b> Relâchez sur le pétale principal pour le réglage par défaut, ou glissez vers le deuxième anneau (Q 95, 2048 px, 1080p, Sans perte).",
              "<b>Pick a format or sub-preset.</b> Release on the main petal for the default preset, or move into the second ring (Q 95, 2048 px, 1080p, Lossless)."),
             ("<b>Suivre discrètement.</b> Une carte compacte en bas d'écran affiche la progression et le gain de poids. Le fichier d'origine n'est jamais modifié ni écrasé.",
              "<b>Track discreetly.</b> A compact floating card at the bottom of the screen shows progress and size savings. The original file is never modified or overwritten."),
             ("<b>Garder le menu macOS quand il faut.</b> Sur tout fichier non média, sur un dossier ou en maintenant ⌘ au clic droit, macOS affiche son menu contextuel classique.",
              "<b>Keep the macOS menu when needed.</b> On any non-media file, on a folder or while holding ⌘ on right-click, macOS displays its standard contextual menu.")]) +
      note(("Vous pouvez aussi glisser un fichier et taper ⇧, ⌃ ou ⌥, ou taper deux fois la touche sur une sélection Finder.",
            "You can also drag a file and tap ⇧, ⌃ or ⌥, or double-tap the key on a Finder selection.")),
      ("Fonctionnement", "How it works"))

# 3 -------------------------------------------------------------------------------------------------------------------------------
d.opener("3", ("En bref", "At a glance"),
         ("La fiche technique et les choix assumés de mRING.",
          "Technical specs and the deliberate boundaries of mRING."),
         "brief.jpg", ("En bref", "At a glance"))

d.add(title(("En bref", "At a glance"), ("Fiche technique et limites", "Facts and limits")) +
      table((["Sujet", "Détail"], ["Topic", "Detail"]),
            [(["Version", "1.0.0 · licence MIT"], ["Version", "1.0.0 · MIT license"]),
             (["Système", "macOS 14 ou plus · Apple Silicon"], ["System", "macOS 14 or later · Apple Silicon"]),
             (["Langues", "français, anglais, espagnol, italien"], ["Languages", "French, English, Spanish, Italian"]),
             (["Moteurs", "ImageIO, CoreImage, Vision, VideoToolbox, FFmpeg, Adobe DNG Converter"], ["Engines", "ImageIO, CoreImage, Vision, VideoToolbox, FFmpeg, Adobe DNG Converter"]),
             (["Apparence", "sombre commun (#131316) ou clair sable (#ece3d0, accent #c2641a)"], ["Appearance", "shared dark (#131316) or sand light (#ece3d0, accent #c2641a)"])]) +
      h3(("Ce que mRING ne fait pas", "What mRING does not do")) +
      bullets([("Il n'envoie aucun fichier sur un serveur : toutes les conversions tournent sur votre Mac.", "It never uploads files to a server: every conversion runs on your Mac."),
               ("Il ne remplace jamais un fichier source : chaque sortie reçoit un nom distinct.", "It never overwrites a source file: every output receives a unique filename."),
               ("La conversion RAW vers DNG sans perte utilise Adobe DNG Converter s'il est installé sur le Mac ; TIFF 16 bits et JPG fonctionnent nativement via CoreImage.", "Lossless RAW to DNG uses Adobe DNG Converter when installed on your Mac; 16-bit TIFF and JPG run natively through CoreImage."),
               ("Aucun suivi, aucune publicité, aucun compte utilisateur.", "No tracking, no ads, no user account.")]),
      ("En bref", "At a glance"))

d.chapter("4", ("Licence et soutien", "License and support"))
d.add(title(("Licence et soutien", "License and support"), ("Libre et gratuit", "Free and open source")) +
      identity("mRING fait partie du DESKTOP MAC TOOLKIT.", "mRING is part of the DESKTOP MAC TOOLKIT.") +
      text(["mRING est publié sous <b>licence MIT</b>, en l'état et sans garantie. Le code source est disponible sur <b>github.com/starbudweiser/mRING</b>."],
           ["mRING is released under the <b>MIT license</b>, as is and without warranty. Source code is at <b>github.com/starbudweiser/mRING</b>."], tags=True) +
      note(("<b>♥ Soutenir le projet</b> : entièrement facultatif, aucune fonction bloquée. Lien dans la fenêtre « À propos » : github.com/sponsors/starbudweiser.",
            "<b>♥ Support the project</b>: optional, no feature locked. Link in the “About” window: github.com/sponsors/starbudweiser.")) +
      stats([("4", ("skins 100 % flat", "flat wheel skins")), ("6", ("packs de recettes", "preset packs")), ("4", ("langues", "languages")), ("1.0.0", ("version décrite ici", "version described here"))]),
      ("Licence", "License"))
