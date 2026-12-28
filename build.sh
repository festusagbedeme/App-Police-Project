#!/usr/bin/env bash
#
# Builds the modern AppPolice app bundle at build/AppPolice.app.
#
# Usage:
#   ./build.sh              Build build/AppPolice.app
#   ./build.sh --install    Build, then install to /Applications (with backup)
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

INSTALL=0
for arg in "$@"; do
  case "$arg" in
    --install) INSTALL=1 ;;
    -h|--help)
      echo "Usage: $0 [--install]"
      exit 0
      ;;
    *)
      echo "error: unknown argument: $arg" >&2
      echo "Usage: $0 [--install]" >&2
      exit 2
      ;;
  esac
done

APP_NAME="AppPolice"
CONFIG="${CONFIG:-release}"
BUILD_DIR="$ROOT/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"

# Optional space-separated architecture list for universal builds, e.g.
# ARCHS="arm64 x86_64" ./build.sh (needs a full Xcode install; the GitHub
# Actions release workflow uses this).
ARCH_ARGS=()
for arch in ${ARCHS:-}; do
  ARCH_ARGS+=(--arch "$arch")
done

run_swift_build() {
  if [[ ${#ARCH_ARGS[@]} -gt 0 ]]; then
    swift build -c "$CONFIG" "${ARCH_ARGS[@]}" "$@"
  else
    swift build -c "$CONFIG" "$@"
  fi
}

echo "==> Building $APP_NAME ($CONFIG)…"
run_swift_build

BIN_DIR="$(run_swift_build --show-bin-path)"
BIN_PATH="$BIN_DIR/$APP_NAME"
if [[ ! -x "$BIN_PATH" ]]; then
  echo "error: compiled binary not found at $BIN_PATH" >&2
  exit 1
fi

echo "==> Assembling app bundle…"
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp "$ROOT/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
printf 'APPL????' > "$APP_BUNDLE/Contents/PkgInfo"

if [[ ! -f "$ROOT/Resources/AppIcon.icns" ]]; then
  echo "==> Generating app icon from the original asset catalog…"
  mkdir -p "$ROOT/Resources"
  ICONSET="$(mktemp -d)/AppPolice.iconset"
  mkdir -p "$ICONSET"
  cp "$ROOT/AppPolice/Media.xcassets/AppPolice.appiconset/"*.png "$ICONSET/"
  iconutil -c icns "$ICONSET" -o "$ROOT/Resources/AppIcon.icns"
  rm -rf "$(dirname "$ICONSET")"
fi
cp "$ROOT/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
cp "$ROOT/Resources/status_icon.png" "$APP_BUNDLE/Contents/Resources/status_icon.png"
if [[ -f "$ROOT/Resources/status_icon@2x.png" ]]; then
  cp "$ROOT/Resources/status_icon@2x.png" "$APP_BUNDLE/Contents/Resources/status_icon@2x.png"
fi

echo "==> Signing (ad-hoc)…"
codesign --force --sign - --timestamp=none "$APP_BUNDLE" >/dev/null

echo "Built: $APP_BUNDLE"

if [[ "$INSTALL" == "1" ]]; then
  "$ROOT/scripts/install.sh" "$APP_BUNDLE"
fi
