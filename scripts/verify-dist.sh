#!/bin/zsh

set -euo pipefail

SCRIPT_DIR="${0:A:h}"
PROJECT_DIR="${SCRIPT_DIR:h}"
VERSION="${VERSION:-$(< "$PROJECT_DIR/Config/VERSION")}"
APP_PATH="$PROJECT_DIR/dist/NextEveryThing.app"
DMG_PATH="$PROJECT_DIR/dist/NextEveryThing-$VERSION.dmg"
EXECUTABLE="$APP_PATH/Contents/MacOS/NextEveryThing"

[[ -x "$EXECUTABLE" ]] || { echo "Missing app executable" >&2; exit 1; }
[[ -f "$DMG_PATH" ]] || { echo "Missing DMG: $DMG_PATH" >&2; exit 1; }
plutil -lint "$APP_PATH/Contents/Info.plist"
PLIST="$APP_PATH/Contents/Info.plist"
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleDisplayName' "$PLIST")" == "NextEveryThing" ]] || {
  echo "Unexpected bundle display name" >&2; exit 1
}
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$PLIST")" == "NextEveryThing" ]] || {
  echo "Unexpected bundle executable name" >&2; exit 1
}
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$PLIST")" == "com.local.nexteverything" ]] || {
  echo "Unexpected bundle identifier" >&2; exit 1
}
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")" == "$VERSION" ]] || {
  echo "Bundle version does not match Config/VERSION" >&2; exit 1
}
[[ -f "$APP_PATH/Contents/Resources/NextEveryThing.icns" ]] || {
  echo "Missing NextEveryThing icon" >&2; exit 1
}
codesign --verify --deep --strict --verbose=2 "$APP_PATH"
file "$EXECUTABLE"

MOUNT_DIR="$(mktemp -d "${TMPDIR:-/tmp}/nexteverything-mount.XXXXXX")"
mounted=0
cleanup() {
  if [[ "$mounted" == "1" ]]; then
    hdiutil detach "$MOUNT_DIR" -quiet || true
  fi
  rmdir "$MOUNT_DIR" 2>/dev/null || true
}
trap cleanup EXIT

hdiutil attach -readonly -nobrowse -mountpoint "$MOUNT_DIR" "$DMG_PATH" >/dev/null
mounted=1
[[ -d "$MOUNT_DIR/NextEveryThing.app" ]] || { echo "DMG is missing NextEveryThing.app" >&2; exit 1; }
[[ -L "$MOUNT_DIR/Applications" ]] || { echo "DMG is missing Applications link" >&2; exit 1; }
[[ "$(readlink "$MOUNT_DIR/Applications")" == "/Applications" ]] || {
  echo "Applications link has the wrong target" >&2
  exit 1
}

echo "Distribution verified: $DMG_PATH"
