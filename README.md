# mRING

Convertisseur radial de fichiers pour macOS — **DESKTOP MAC TOOLKIT**.

## About

mRING is a native Swift radial file converter for macOS inspired by ROSACE (Artefact Lab, not affiliated with its authors). Right-click a media file (or a homogeneous selection of images, RAW, video, or audio files) with a modifier key to open a flat radial wheel under the cursor; non-media selections keep the standard macOS contextual menu. All conversions run locally on your Mac.

- **Authors**: Starbudweiser & Gemini
- **License**: MIT License. © 2026 Starbudweiser.
- **Disclaimer**: Provided as-is, without warranty.
- Accessible inside the app via **About mRING** in the menu bar.

![mRING radial file converter in dark mode](docs/screenshot.png)

## Fonctionnalités

- Détection instantanée du type de média (Images, RAW, Vidéos, Audio) sur un fichier ou un lot homogène ; repli automatique sur le menu contextuel macOS classique pour tout autre fichier.
- Conversions 100 % locales : ImageIO / CoreImage / Vision (JPG, PNG, WEBP, AVIF, HEIC, TIFF 16 bits, PDF, ICO, OCR, suppression EXIF/GPS), RAW vers DNG sans perte (via Adobe DNG Converter CLI), Vidéo matérielle Apple Silicon (VideoToolbox H.264 / HEVC / ProRes, < 25 Mo, GIF), Audio (MP3, M4A, FLAC, OPUS, WAV, −14 LUFS, Mono) et Actions (ZIP propre, AirDrop, Chemin, Terminal).
- 4 skins 100 % flat à géométrie exacte (Pétales mats, Anneau continu, Pastilles orbitales, Instrument), 5 palettes couleur (Socle, Mat mono, Chaud, Froid, Pastel), 2 dispositions de texte (courbé dans le pétale ou horizontal adaptatif) et 6 packs de recettes.
- 4 langues (français, anglais, espagnol, italien), thème sombre et clair sable avec accent orange sable.

## Support / Soutenir

- [GitHub Sponsors — starbudweiser](https://github.com/sponsors/starbudweiser)
