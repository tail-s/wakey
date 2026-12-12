#!/usr/bin/env bash
# Packages build/Wakey.app into build/Wakey-<version>.dmg (drag-to-Applications layout).
# Usage: scripts/make-dmg.sh [version]   (default: the latest tag plus "-dev", e.g. 0.2.0-dev)
set -euo pipefail
cd "$(dirname "$0")/.."

LATEST_TAG="$(git describe --tags --abbrev=0 2>/dev/null || echo v0.0.0)"
VERSION="${1:-${LATEST_TAG#v}-dev}"
[[ -d build/Wakey.app ]] || scripts/build-app.sh "$VERSION"

STAGE="$(mktemp -d)"
cp -R build/Wakey.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
DMG="build/Wakey-$VERSION.dmg"
rm -f "$DMG"
hdiutil create -volname "Wakey" -srcfolder "$STAGE" -ov -format UDZO "$DMG" > /dev/null
rm -rf "$STAGE"

IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/ { print $2; exit }')}"
if [[ -n "$IDENTITY" && "$IDENTITY" != "-" ]]; then
  codesign --timestamp --sign "$IDENTITY" "$DMG"
fi
echo "Created $DMG"
