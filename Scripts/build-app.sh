#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="${SAVE_TO_NOTES_DIST_DIR:-$ROOT/dist}"
APP="$DIST_DIR/Save to Notes.app"
ZIP="$DIST_DIR/Save-to-Notes-1.3.7-macOS-x86_64.zip"

BUILD_ARGS=(--disable-sandbox -c release --product SaveToNotes)
if [[ -n "${SWIFT_SDK_PATH:-}" ]]; then
  BUILD_ARGS+=(--sdk "$SWIFT_SDK_PATH")
fi
if [[ -n "${SWIFT_CACHE_PATH:-}" ]]; then
  BUILD_ARGS+=(--cache-path "$SWIFT_CACHE_PATH")
fi
if [[ -n "${SWIFT_SCRATCH_PATH:-}" ]]; then
  BUILD_ARGS+=(--scratch-path "$SWIFT_SCRATCH_PATH")
fi

swift build "${BUILD_ARGS[@]}"
BIN_DIR="$(swift build "${BUILD_ARGS[@]}" --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/SaveToNotes" "$APP/Contents/MacOS/SaveToNotes"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
chmod +x "$APP/Contents/MacOS/SaveToNotes"

# Ad-hoc signing keeps the app bundle internally consistent. Distribution signing
# and notarization can replace this step when an Apple Developer identity is available.
# Sign in a temporary local staging area so cloud-provider metadata cannot invalidate
# the bundle, then make an extended-attribute-free ZIP for distribution.
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
STAGED_APP="$STAGE/Save to Notes.app"
ditto --norsrc "$APP" "$STAGED_APP"
xattr -cr "$STAGED_APP"
# Keep a stable designated requirement across local rebuilds. Without this,
# ad-hoc signing defaults to the exact CDHash and macOS treats every rebuild as
# a different application for Screen Recording permission.
codesign --force --deep --sign - \
  --requirements '=designated => identifier "local.savetonotes.app"' \
  "$STAGED_APP"
codesign --verify --deep --strict "$STAGED_APP"
rm -f "$ZIP"
(cd "$STAGE" && /usr/bin/zip -qry -X "$ZIP" "Save to Notes.app")
echo "Created $APP"
echo "Created verified distribution archive $ZIP"
