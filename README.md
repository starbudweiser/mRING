# mRING

Convertisseur radial de fichiers pour macOS (DESKTOP MAC TOOLKIT).

## About

mRING is a native Swift radial file converter for macOS inspired by ROSACE (Artefact Lab, not affiliated with its authors). Right-click a media file or a PDF (or a selection of files of the same type: images, RAW photos, videos, audio or PDF) in Finder or on the Desktop to open a flat radial wheel under the pointer. On any other file, folder or empty area, macOS displays its standard contextual menu. PDF recipes unlock restricted files, turn pages into images, compress, export pages, copy text and merge. All conversions run locally on your Mac.

- Authors: Starbudweiser & Gemini. MIT License, © 2026 Starbudweiser.
- Provided as is, without warranty. Part of the DESKTOP MAC TOOLKIT.
- In the app: menu **About mRING**.

![mRING main window in dark mode with the radial wheel preview](docs/screenshot.png)

## Fonctionnalités

- Détection du type de média au clic droit dans le Finder et sur le Bureau (Images, RAW, Vidéos, Audio, PDF) sur un fichier ou un lot homogène. Sur tout autre fichier ou sélection mixte, le menu contextuel macOS classique s'ouvre normalement. `⌘` + clic droit force aussi le menu macOS.
- PDF : déprotéger (retire les restrictions d'impression, de copie et de modification, le texte reste du texte), mettre en image, compresser, exporter les pages en JPG ou PNG, copier le texte, fusionner plusieurs fichiers dans l'ordre de leurs noms. Un PDF qui demande un mot de passe à l'ouverture n'est pas pris en charge.
- Conversions locales sur le Mac : ImageIO, CoreImage et Vision (JPG, PNG, WEBP, AVIF, HEIC, TIFF 16 bits, PDF, ICO, OCR, suppression EXIF/GPS), RAW vers DNG sans perte (via Adobe DNG Converter CLI), vidéo matérielle Apple Silicon (VideoToolbox H.264, HEVC, ProRes, limite 25 Mo, GIF), audio (MP3, M4A, FLAC, OPUS, WAV, normalisation −14 LUFS, mono) et actions rapides (ZIP sans `.DS_Store`, AirDrop, copie du chemin, Terminal).
- 4 skins 100 % flat à géométrie exacte (Pétales mats, Anneau continu, Pastilles orbitales, Instrument), 5 palettes couleur (Socle, Mat mono, Chaud, Froid, Pastel), 2 modes de libellés (courbé dans la longueur du pétale ou horizontal adaptatif) et des packs de recettes par type de fichier.
- 4 langues (français, anglais, espagnol, italien), thème sombre et clair sable avec accent orange sable, dossiers surveillés et mise à jour automatique vérifiée par signature Developer ID.

## Documentation

- [docs/mRING-presentation-FR-EN.pdf](docs/mRING-presentation-FR-EN.pdf)
- [docs/mRING-guide-FR-EN.pdf](docs/mRING-guide-FR-EN.pdf)
- [docs/DESCRIPTION.md](docs/DESCRIPTION.md)

## Support / Soutenir

This app is free. If it is useful to you, you can support the project (optional, no reward expected): [GitHub Sponsors](https://github.com/sponsors/starbudweiser).

Cette appli est gratuite. Si elle vous est utile, vous pouvez soutenir le projet (facultatif, sans contrepartie) : [GitHub Sponsors](https://github.com/sponsors/starbudweiser).
