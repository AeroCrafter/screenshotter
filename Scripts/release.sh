#!/usr/bin/env bash
# Builds a distributable release on the release manager's Mac: archive → Developer ID signing → notarization →
# stapled DMG → Sparkle appcast → Homebrew cask, written to dist/. Publish with Scripts/publish.sh.
#
# Environment:
#   VERSION                 e.g. v1.2.0 (defaults to the latest tag)
#   DEVELOPER_ID_IDENTITY   optional; defaults to the "Developer ID Application" identity in the keychain
#   NOTARY_KEY_PATH, NOTARY_KEY_ID, NOTARY_ISSUER_ID   App Store Connect API key for notarytool
#   SPARKLE_PRIVATE_KEY     optional; by default sign_update uses the EdDSA key stored in the login keychain
#
# The Sparkle feed URL and public key come from Config/Release.xcconfig.
# DRY_RUN=1 skips notarization and appcast signing to verify the pipeline without credentials.
set -euo pipefail
cd "$(dirname "$0")/.."

REPOSITORY="teamsnaptiva/screenshotter"
SPARKLE_VERSION="2.11.0"
DRY_RUN="${DRY_RUN:-0}"

VERSION="${VERSION:-$(git describe --tags --abbrev=0 2>/dev/null || echo v1.0.0)}"
VERSION="${VERSION#v}"
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
DIST="dist"
ARCHIVE="build/Screenshotter.xcarchive"
EXPORT_DIR="build/export"
APP="$EXPORT_DIR/Screenshotter.app"
DMG="$DIST/Screenshotter-$VERSION.dmg"

log() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
require() { [[ -n "${!1:-}" ]] || { echo "error: $1 is required" >&2; exit 1; }; }

KEYCHAIN_IDENTITY="$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/ {print $2; exit}')"
if [[ "$DRY_RUN" != "1" ]]; then
  for var in NOTARY_KEY_PATH NOTARY_KEY_ID NOTARY_ISSUER_ID; do require "$var"; done
  SIGN_IDENTITY="${DEVELOPER_ID_IDENTITY:-$KEYCHAIN_IDENTITY}"
  [[ -n "$SIGN_IDENTITY" ]] || { echo "error: no Developer ID Application identity found" >&2; exit 1; }
else
  SIGN_IDENTITY="${DEVELOPER_ID_IDENTITY:-${KEYCHAIN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')}}"
  SIGN_IDENTITY="${SIGN_IDENTITY:--}"
fi
TEAM_ID="$(echo "$SIGN_IDENTITY" | sed -nE 's/.*\(([A-Z0-9]{10})\)$/\1/p')"

rm -rf "$DIST" "$ARCHIVE" "$EXPORT_DIR"
mkdir -p "$DIST" "$EXPORT_DIR"

log "Generating project"
xcodegen generate --quiet

log "Archiving Screenshotter $VERSION ($BUILD_NUMBER)"
xcodebuild -project Screenshotter.xcodeproj -scheme Screenshotter -configuration Release \
  -archivePath "$ARCHIVE" -destination 'generic/platform=macOS' \
  MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$SIGN_IDENTITY" DEVELOPMENT_TEAM="$TEAM_ID" \
  OTHER_CODE_SIGN_FLAGS="--timestamp --options=runtime" \
  archive -quiet

cp -R "$ARCHIVE/Products/Applications/Screenshotter.app" "$APP"

# Sparkle's helper tools keep their upstream signature when Xcode embeds the framework. Notarization requires every
# executable to carry our Developer ID signature with a secure timestamp, so re-sign inside-out.
if [[ "$SIGN_IDENTITY" != "-" ]]; then
  log "Re-signing embedded Sparkle components"
  SPARKLE="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
  sign() { codesign --force --sign "$SIGN_IDENTITY" --options runtime --timestamp "$@"; }
  sign "$SPARKLE/XPCServices/Installer.xpc"
  sign --preserve-metadata=entitlements "$SPARKLE/XPCServices/Downloader.xpc"
  sign "$SPARKLE/Autoupdate"
  sign "$SPARKLE/Updater.app"
  sign "$APP/Contents/Frameworks/Sparkle.framework"
  sign --entitlements App/Screenshotter.entitlements "$APP"
fi

log "Verifying signature"
codesign --verify --deep --strict --verbose=2 "$APP"
codesign -dv "$APP" 2>&1 | grep -E "Authority|TeamIdentifier|flags" || true

notarize() {
  xcrun notarytool submit "$1" --key "$NOTARY_KEY_PATH" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID" --wait --timeout 30m
}

if [[ "$DRY_RUN" != "1" ]]; then
  log "Notarizing app"
  ditto -c -k --keepParent "$APP" "$DIST/notarize.zip"
  notarize "$DIST/notarize.zip"
  xcrun stapler staple "$APP"
  rm "$DIST/notarize.zip"
fi

log "Creating DMG"
STAGING="build/dmg"
rm -rf "$STAGING"
mkdir -p "$STAGING"
cp -R "$APP" "$STAGING/"
ln -s /Applications "$STAGING/Applications"
hdiutil create -volname "Screenshotter $VERSION" -srcfolder "$STAGING" -ov -format UDZO -imagekey zlib-level=9 "$DMG" -quiet
if [[ "$SIGN_IDENTITY" != "-" ]]; then
  codesign --sign "$SIGN_IDENTITY" --timestamp "$DMG"
fi

if [[ "$DRY_RUN" != "1" ]]; then
  log "Notarizing DMG"
  notarize "$DMG"
  xcrun stapler staple "$DMG"
  spctl --assess --type open --context context:primary-signature --verbose "$DMG"
fi

SHA256="$(shasum -a 256 "$DMG" | awk '{print $1}')"
LENGTH="$(stat -f%z "$DMG")"
DOWNLOAD_URL="https://github.com/$REPOSITORY/releases/download/v$VERSION/Screenshotter-$VERSION.dmg"

log "Writing Sparkle appcast"
SIGNATURE=""
if [[ "$DRY_RUN" != "1" ]]; then
  TOOLS="build/sparkle-tools"
  mkdir -p "$TOOLS"
  curl -sSL "https://github.com/sparkle-project/Sparkle/releases/download/$SPARKLE_VERSION/Sparkle-$SPARKLE_VERSION.tar.xz" | tar -xJ -C "$TOOLS"
  if [[ -n "${SPARKLE_PRIVATE_KEY:-}" ]]; then
    SIGNATURE="$(echo "$SPARKLE_PRIVATE_KEY" | "$TOOLS/bin/sign_update" --ed-key-file - -p "$DMG")"
  else
    SIGNATURE="$("$TOOLS/bin/sign_update" -p "$DMG")"
  fi
fi
NOTES_HTML="$(Scripts/changelog-section.sh "$VERSION" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g')"
cat > "$DIST/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Screenshotter</title>
    <link>https://github.com/$REPOSITORY</link>
    <item>
      <title>Version $VERSION</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>$BUILD_NUMBER</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <sparkle:releaseNotesLink>https://github.com/$REPOSITORY/releases/tag/v$VERSION</sparkle:releaseNotesLink>
      <description><![CDATA[<pre>$NOTES_HTML</pre>]]></description>
      <enclosure url="$DOWNLOAD_URL" length="$LENGTH" type="application/octet-stream" sparkle:edSignature="$SIGNATURE"/>
    </item>
  </channel>
</rss>
XML

log "Rendering Homebrew cask"
sed -e "s/{{VERSION}}/$VERSION/g" -e "s/{{SHA256}}/$SHA256/g" Casks/screenshotter.rb.template > "$DIST/screenshotter.rb"

log "Done"
ls -lh "$DIST"
echo "SHA-256: $SHA256"
