#!/usr/bin/env bash
# Publishes the artifacts produced by Scripts/release.sh:
#   * tags the release and creates the GitHub release with the notarized DMG
#   * updates the Sparkle appcast on the gh-pages branch (served by GitHub Pages)
#   * updates Casks/screenshotter.rb in teamsnaptiva/homebrew-tap
# Requires an authenticated GitHub CLI (`gh auth login`).
set -euo pipefail
cd "$(dirname "$0")/.."

REPOSITORY="teamsnaptiva/screenshotter"
TAP="teamsnaptiva/homebrew-tap"
VERSION="${VERSION:?Set VERSION, e.g. VERSION=v1.0.0}"
VERSION="${VERSION#v}"
DMG="dist/Screenshotter-$VERSION.dmg"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

log() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
for file in "$DMG" dist/appcast.xml dist/screenshotter.rb; do
  [[ -f "$file" ]] || { echo "error: $file is missing — run Scripts/release.sh first" >&2; exit 1; }
done
spctl --assess --type open --context context:primary-signature "$DMG" || { echo "error: DMG is not notarized" >&2; exit 1; }

log "Tagging v$VERSION"
if ! git rev-parse "v$VERSION" >/dev/null 2>&1; then
  git tag -a "v$VERSION" -m "Screenshotter $VERSION"
fi
git ls-remote --exit-code --tags origin "v$VERSION" >/dev/null || git push --quiet origin "v$VERSION"

log "Creating GitHub release"
Scripts/changelog-section.sh "$VERSION" > "$WORK/notes.md"
if gh release view "v$VERSION" --repo "$REPOSITORY" >/dev/null 2>&1; then
  echo "Release v$VERSION already exists"
else
  gh release create "v$VERSION" "$DMG" --repo "$REPOSITORY" --title "Screenshotter $VERSION" --notes-file "$WORK/notes.md" --verify-tag
fi

log "Publishing appcast"
gh repo clone "$REPOSITORY" "$WORK/pages" -- --quiet
cd "$WORK/pages"
if git ls-remote --exit-code --heads origin gh-pages >/dev/null; then
  git checkout --quiet gh-pages
else
  git checkout --quiet --orphan gh-pages
  git rm -rf --quiet .
  touch .nojekyll
fi
cp "$OLDPWD/dist/appcast.xml" appcast.xml
cp -R "$OLDPWD/site/." .
git add -A
git diff --cached --quiet || git commit --quiet -m "Appcast for $VERSION"
git push --quiet origin gh-pages
cd "$OLDPWD"
gh api "repos/$REPOSITORY/pages" >/dev/null 2>&1 || gh api -X POST "repos/$REPOSITORY/pages" -f "source[branch]=gh-pages" -f "source[path]=/" >/dev/null

log "Updating Homebrew cask"
gh repo clone "$TAP" "$WORK/tap" -- --quiet
mkdir -p "$WORK/tap/Casks"
cp dist/screenshotter.rb "$WORK/tap/Casks/screenshotter.rb"
cd "$WORK/tap"
git add Casks/screenshotter.rb
git diff --cached --quiet || git commit --quiet -m "screenshotter $VERSION"
git push --quiet origin HEAD
cd "$OLDPWD"

log "Published Screenshotter $VERSION"
echo "Release: https://github.com/$REPOSITORY/releases/tag/v$VERSION"
echo "Install: brew install --cask teamsnaptiva/tap/screenshotter"
