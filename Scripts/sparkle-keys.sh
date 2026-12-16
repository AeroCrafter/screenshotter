#!/usr/bin/env bash
# One-time setup for signed updates. Generates (or reads) the Sparkle EdDSA key pair stored in your login keychain
# and prints the values to add as GitHub secrets SPARKLE_PUBLIC_KEY and SPARKLE_PRIVATE_KEY.
set -euo pipefail
SPARKLE_VERSION="2.11.0"
TOOLS="$(mktemp -d)"
trap 'rm -rf "$TOOLS"' EXIT
curl -sSL "https://github.com/sparkle-project/Sparkle/releases/download/$SPARKLE_VERSION/Sparkle-$SPARKLE_VERSION.tar.xz" | tar -xJ -C "$TOOLS"
"$TOOLS/bin/generate_keys" >/dev/null
echo "SPARKLE_PUBLIC_KEY:"
"$TOOLS/bin/generate_keys" -p
echo
echo "SPARKLE_PRIVATE_KEY (keep secret — add it as a GitHub Actions secret, never commit it):"
EXPORT="$TOOLS/private-key"
"$TOOLS/bin/generate_keys" -x "$EXPORT" >/dev/null
cat "$EXPORT"
echo
