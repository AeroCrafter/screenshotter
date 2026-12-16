# Localization

Screenshotter uses String Catalogs:

- `Packages/ScreenshotterKit/Sources/SharedUI/Resources/Localizable.xcstrings` — UI in the package (`L("…")`, `LF("…", args)`)
- `App/Resources/Localizable.xcstrings` — menus and messages in the app target (`String(localized: "…")`)

Keys are the English strings. Strings with values use `%@` / `%lld` placeholders and are formatted with `LF` or
`String(format:)`; do not interpolate inside localized keys.

## Adding or changing strings

```sh
Scripts/l10n.py          # adds new keys to both catalogs and lists missing translations
Scripts/l10n.py --check  # fails if anything is missing (CI runs this)
```

## Adding a language

1. Add the language code to `LANGUAGES` in `Scripts/l10n.py`.
2. Open the catalogs in Xcode (or edit the JSON) and translate every key. Keep placeholders, `⌘` symbols and
   trailing `…` intact.
3. Run `Scripts/l10n.py --check`, build, and switch the app's language in System Settings ▸ General ▸ Language &
   Region ▸ Applications to review the UI. Watch for truncated labels in the toolbars and settings.
4. Open a pull request. Thank you!
