#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$ROOT/build"
APP_BUNDLE="$BUILD_DIR/M7 Control.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS" "$RESOURCES"

echo "Compiling M7 Control..."
clang -fobjc-arc -O2 -Wall -Wextra -Wno-unused-parameter \
  -framework Cocoa \
  -framework Network \
  -framework Security \
  -framework Carbon \
  "$ROOT/Sources/M7Config.m" \
  "$ROOT/Sources/M7Client.m" \
  "$ROOT/Sources/M7ControlSlider.m" \
  "$ROOT/Sources/M7SegmentedPill.m" \
  "$ROOT/Sources/M7HUDWindow.m" \
  "$ROOT/Sources/M7HotKeyManager.m" \
  "$ROOT/Sources/M7ShortcutRecorder.m" \
  "$ROOT/Sources/M7PopoverViewController.m" \
  "$ROOT/Sources/main.m" \
  -o "$MACOS/M7Control"

cp "$ROOT/Info.plist" "$CONTENTS/Info.plist"

echo "Generating AppIcon.icns..."
ICONSET="$BUILD_DIR/AppIcon.iconset"
rm -rf "$ICONSET"
clang -fobjc-arc -O2 -framework Cocoa "$ROOT/make_icon.m" -o "$BUILD_DIR/make_icon"
"$BUILD_DIR/make_icon" "$ICONSET"
iconutil -c icns "$ICONSET" -o "$RESOURCES/AppIcon.icns"
rm -rf "$ICONSET" "$BUILD_DIR/make_icon"

codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true

echo "Built: $APP_BUNDLE"
