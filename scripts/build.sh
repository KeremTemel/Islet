#!/bin/bash
# Builds Islet.app into ./build. Usage: scripts/build.sh [--install] [--run]
set -euo pipefail
cd "$(dirname "$0")/.."

INSTALL=0
RUN=0
for arg in "$@"; do
  case "$arg" in
    --install) INSTALL=1 ;;
    --run) RUN=1 ;;
  esac
done

APP="build/Islet.app"

echo "▸ Compiling (release)…"
swift build -c release --arch arm64
BIN="$(swift build -c release --arch arm64 --show-bin-path)/Islet"

echo "▸ Generating icon…"
if [ ! -f build/AppIcon.icns ] || [ scripts/make-icon.swift -nt build/AppIcon.icns ]; then
  mkdir -p build/AppIcon.iconset
  swift scripts/make-icon.swift build/icon-1024.png >/dev/null
  for s in 16 32 128 256 512; do
    sips -z $s $s build/icon-1024.png --out "build/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
    sips -z $((s * 2)) $((s * 2)) build/icon-1024.png --out "build/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi

echo "▸ Assembling bundle…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Islet"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Sign with an Apple Development identity if one exists (keeps privacy permissions across
# rebuilds); otherwise fall back to ad-hoc signing.
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 '"Apple Development' | sed -E 's/.*"(.*)"/\1/' || true)}"
echo "▸ Signing with: ${IDENTITY:-ad-hoc}"
codesign --force --options runtime --entitlements Resources/Islet.entitlements --sign "${IDENTITY:--}" "$APP"

if [ "$INSTALL" = 1 ]; then
  echo "▸ Installing to /Applications…"
  pkill -x Islet 2>/dev/null || true
  rm -rf /Applications/Islet.app
  cp -R "$APP" /Applications/Islet.app
  APP="/Applications/Islet.app"
fi

if [ "$RUN" = 1 ]; then
  pkill -x Islet 2>/dev/null || true
  sleep 0.3
  open "$APP"
fi

echo "✓ Done: $APP"
