#!/bin/zsh

set -euo pipefail

SCRIPT_DIR="${0:A:h}"
PROJECT_DIR="${SCRIPT_DIR:h}"
VERSION="${VERSION:-$(< "$PROJECT_DIR/Config/VERSION")}"
APP_PATH="$PROJECT_DIR/dist/NextEveryThing.app"
DMG_PATH="$PROJECT_DIR/dist/NextEveryThing-$VERSION.dmg"

"$SCRIPT_DIR/build-app.sh"

STAGING_DIR="$(mktemp -d "${TMPDIR:-/tmp}/nexteverything-dmg.XXXXXX")"
TEMP_DMG="$PROJECT_DIR/dist/.NextEveryThing-$VERSION.$$.dmg"
trap 'rm -rf "$STAGING_DIR"; rm -f "$TEMP_DMG"' EXIT

ditto "$APP_PATH" "$STAGING_DIR/NextEveryThing.app"
ln -s /Applications "$STAGING_DIR/Applications"
hdiutil create \
  -volname "NextEveryThing" \
  -srcfolder "$STAGING_DIR" \
  -ov \
  -format UDZO \
  "$TEMP_DMG"

rm -f "$DMG_PATH"
mv "$TEMP_DMG" "$DMG_PATH"
echo "Built $DMG_PATH"
