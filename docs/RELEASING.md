# Releasing

Releases are built, notarized and published from the release manager's Mac. No signing secrets are stored on GitHub:
the Developer ID certificate and the Sparkle EdDSA private key stay in the login keychain, and the App Store Connect
API key stays in `~/.appstoreconnect`.

## One-time setup

1. **Developer ID Application certificate** — created by the team's Account Holder (developer.apple.com ▸
   Certificates ▸ + ▸ Developer ID Application, with a CSR from Keychain Access) and installed in the login keychain.
2. **App Store Connect API key** (Users and Access ▸ Integrations ▸ Team Keys, role *Developer*) saved as
   `~/.appstoreconnect/AuthKey_<KEY_ID>.p8` with permissions `600`.
3. **Sparkle keys** — `Scripts/sparkle-keys.sh` stores the private key in the keychain. The public key is in
   `Config/Release.xcconfig` (`SPARKLE_PUBLIC_KEY`). Back up the private key (`generate_keys -x`) somewhere safe;
   losing it means existing installs cannot verify future updates.
4. **GitHub CLI** authenticated with push access to `teamsnaptiva/screenshotter` and `teamsnaptiva/homebrew-tap`.

## Release checklist

- [ ] `main` is green in CI; `make lint test` passes locally.
- [ ] Manual smoke test of a Release build (`CONFIG=Release make run`): area capture with annotations, window,
      fullscreen, scrolling and text capture, editor round trip, pin, quick-access drag, history search,
      settings import/export, English and Turkish UI.
- [ ] `CHANGELOG.md`: move *Unreleased* entries under the new version with today's date and update the links. Commit and push.
- [ ] Build and notarize:
      ```sh
      export NOTARY_KEY_ID=<key id> NOTARY_ISSUER_ID=<issuer id>
      export NOTARY_KEY_PATH=~/.appstoreconnect/AuthKey_$NOTARY_KEY_ID.p8
      VERSION=vX.Y.Z Scripts/release.sh
      ```
- [ ] Publish (tag, GitHub release, appcast, Homebrew cask): `VERSION=vX.Y.Z Scripts/publish.sh`
- [ ] Verify: the release page has the DMG, `https://teamsnaptiva.github.io/screenshotter/appcast.xml` lists the
      version, `brew install --cask teamsnaptiva/tap/screenshotter` installs it, and "Check for Updates…" in the
      previous version offers the update.
- [ ] Once the project meets Homebrew's notability requirements, submit the cask to `homebrew/homebrew-cask`.
