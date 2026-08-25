#!/bin/zsh

set -euo pipefail

SCRIPT_DIR="${0:A:h}"
PROJECT_DIR="${SCRIPT_DIR:h}"
VERSION="${VERSION:-$(< "$PROJECT_DIR/Config/VERSION")}"
BUILD_NUMBER="${BUILD_NUMBER:-$VERSION}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
APP_PATH="$PROJECT_DIR/dist/NextEveryThing.app"
ARCH_ARGS=()

if [[ -n "${ARCHS:-}" ]]; then
  for build_arch in ${(z)ARCHS}; do
    ARCH_ARGS+=(--arch "$build_arch")
  done
fi

cd "$PROJECT_DIR"
swift build -c release --product NextEveryThing "${ARCH_ARGS[@]}"
BIN_DIR="$(swift build -c release --show-bin-path "${ARCH_ARGS[@]}")"

STAGING_DIR="$(mktemp -d "${TMPDIR:-/tmp}/nexteverything-app.XXXXXX")"
trap 'rm -rf "$STAGING_DIR"' EXIT
STAGED_APP="$STAGING_DIR/NextEveryThing.app"

mkdir -p "$STAGED_APP/Contents/MacOS" "$STAGED_APP/Contents/Resources" "$PROJECT_DIR/dist"
install -m 755 "$BIN_DIR/NextEveryThing" "$STAGED_APP/Contents/MacOS/NextEveryThing"
cp "$PROJECT_DIR/Config/Info.plist" "$STAGED_APP/Contents/Info.plist"
install -m 644 "$PROJECT_DIR/Config/NextEveryThing.icns" "$STAGED_APP/Contents/Resources/NextEveryThing.icns"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$STAGED_APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$STAGED_APP/Contents/Info.plist"
plutil -lint "$STAGED_APP/Contents/Info.plist"

if [[ "$SIGN_IDENTITY" == "-" ]]; then
  codesign --force --deep --sign - "$STAGED_APP"
else
  codesign --force --deep --options runtime --timestamp --sign "$SIGN_IDENTITY" "$STAGED_APP"
fi
codesign --verify --deep --strict "$STAGED_APP"

rm -rf "$APP_PATH"
ditto "$STAGED_APP" "$APP_PATH"
echo "Built $APP_PATH"
