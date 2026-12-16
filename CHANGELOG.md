# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses [Semantic Versioning](https://semver.org).

## [Unreleased]

### Added
- Scripted scrolling capture through the URL scheme: `screenshotter://capture?mode=scrolling&rect=…&duration=…`.

## [1.0.0]

### Added
- Area capture on a frozen screen with pixel loupe, HEX color picker, size readout, handles, keyboard nudging and window snapping.
- Window (with optional shadow), fullscreen, timed, repeat-last-region and scrolling capture with automatic stitching.
- On-device text recognition (OCR) and QR/barcode detection.
- In-place annotation toolbar and a full editor: arrows (curved, double, open), lines, rectangles, ellipses, pen,
  highlighter, text styles, step counters, blur, pixelate, spotlight, magnifier, emoji stamps, pixel ruler and image layers.
- Selection, transform handles, snapping guides, layers with lock/hide, undo/redo, copy/paste of annotations.
- Beautifier with gradient and solid backgrounds, padding, rounded corners, shadow and aspect ratios.
- Crop, zoom, re-editable `.screenshotter` projects, autosave and crash recovery.
- Copy, save (PNG/JPEG/HEIC/TIFF/PDF), Save As, pin to screen, share, quick-access thumbnail with drag and drop.
- Searchable local capture history.
- `screenshotter://` URL scheme for automation.
- Fully configurable shortcuts, toolbar, palette, after-capture actions, appearance and filename templates.
- English and Turkish localization, VoiceOver labels and keyboard control.
- Sparkle updates, notarized DMG and Homebrew cask.

[Unreleased]: https://github.com/teamsnaptiva/screenshotter/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/teamsnaptiva/screenshotter/releases/tag/v1.0.0
