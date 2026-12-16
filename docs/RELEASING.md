# Releasing

Releases are built by `.github/workflows/release.yml` when a `v*.*.*` tag is pushed. It archives a Release build,
signs it with Developer ID, notarizes and staples the app and DMG, publishes a GitHub release, updates the Sparkle
appcast on GitHub Pages and pushes the new cask to `teamsnaptiva/homebrew-tap`.

## One-time setup

1. **Apple Developer Program** membership. Create a *Developer ID Application* certificate and export it as `.p12`.
2. **App Store Connect API key** (Users and Access ▸ Integrations ▸ Keys, role *Developer*) for `notarytool`.
3. **Sparkle keys**: run `Scripts/sparkle-keys.sh` on a trusted Mac. It stores the private key in your login
   keychain and prints both keys.
4. **Repositories**: create `teamsnaptiva/screenshotter` (enable GitHub Pages from the `gh-pages` branch) and
   `teamsnaptiva/homebrew-tap` (with a `Casks/` folder).
5. **GitHub Actions secrets** in `teamsnaptiva/screenshotter`:

| Secret | Value |
|---|---|
| `DEVELOPER_ID_CERTIFICATE_P12` | `base64 -i certificate.p12` |
| `DEVELOPER_ID_CERTIFICATE_PASSWORD` | password of the `.p12` |
| `DEVELOPER_ID_IDENTITY` | e.g. `Developer ID Application: Team Snaptiva (ABCDE12345)` |
| `TEAM_ID` | your team id |
| `NOTARY_API_KEY_P8` | contents of `AuthKey_XXXX.p8` |
| `NOTARY_API_KEY_ID` | key id |
| `NOTARY_API_ISSUER_ID` | issuer id |
| `SPARKLE_PUBLIC_KEY` | public EdDSA key |
| `SPARKLE_PRIVATE_KEY` | private EdDSA key |
| `HOMEBREW_TAP_TOKEN` | fine-grained token with *Contents: write* on `homebrew-tap` |

## Release checklist

- [ ] `main` is green in CI; `make lint test` passes locally.
- [ ] Manual smoke test on a Release build (`CONFIG=Release make run`): area capture with annotations on every
      display, window capture, fullscreen, scrolling capture, text capture, editor round trip (save project, reopen),
      pin, quick-access drag, history search, settings import/export, English and Turkish UI.
- [ ] `CHANGELOG.md`: move entries from *Unreleased* to the new version with today's date and update the links.
- [ ] Bump nothing by hand — the version comes from the tag and the build number from the commit count.
- [ ] Dry run: `DRY_RUN=1 VERSION=vX.Y.Z Scripts/release.sh` builds the DMG, appcast and cask locally.
- [ ] Tag and push: `git tag vX.Y.Z && git push origin vX.Y.Z`.
- [ ] Verify: the GitHub release has the DMG, `https://teamsnaptiva.github.io/screenshotter/appcast.xml` lists the
      version, `brew upgrade --cask screenshotter` installs it, and "Check for Updates…" in the previous version
      offers the update.
- [ ] Once the project meets Homebrew's notability requirements, submit the cask to `homebrew/homebrew-cask`.
