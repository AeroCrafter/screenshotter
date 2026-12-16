#!/usr/bin/env bash
# Prints the CHANGELOG.md section for a version (without the heading), e.g. `Scripts/changelog-section.sh 1.0.0`.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${1#v}"
awk -v version="$VERSION" '
  $0 ~ "^## \\[" version "\\]" { printing = 1; next }
  printing && /^## \[/ { exit }
  printing && /^\[.*\]: / { exit }
  printing { print }
' CHANGELOG.md | sed -e '/./,$!d'
