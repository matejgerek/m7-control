#!/bin/bash
# Builds M7 Control.app with the Command Line Tools (no Xcode needed).
#   ./build.sh               build into ./build/M7 Control.app, install to /Applications and launch
#   ./build.sh --no-install  build only
# Environment (used by the Hub release workflow in CI):
#   HUB_VERSION=1.0.42       stamp the built bundle as version 1.0.42 (build 42)
#   HUB_SIGN_IDENTITY=<id>   sign with exactly this identity ("-" = ad hoc), skipping the lookup
#   M7_SIGN_IDENTITY=<id>    local signing override (HUB_SIGN_IDENTITY takes precedence)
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
# Match LSMinimumSystemVersion in Info.plist; without this the binary would
# require whatever macOS version the build machine's SDK targets.
clang -fobjc-arc -O2 -Wall -Wextra -Wno-unused-parameter \
  -mmacosx-version-min=13.0 \
  -framework Cocoa \
  -framework QuartzCore \
  -framework Network \
  -framework Security \
  -framework Carbon \
  "$ROOT/Sources/M7Config.m" \
  "$ROOT/Sources/M7DisplayMonitor.m" \
  "$ROOT/Sources/M7Client.m" \
  "$ROOT/Sources/M7ControlSlider.m" \
  "$ROOT/Sources/M7SegmentedPill.m" \
  "$ROOT/Sources/M7HUDWindow.m" \
  "$ROOT/Sources/M7HotKeyManager.m" \
  "$ROOT/Sources/M7HubStatus.m" \
  "$ROOT/Sources/M7ShortcutRecorder.m" \
  "$ROOT/Sources/M7PopoverViewController.m" \
  "$ROOT/Sources/main.m" \
  -o "$MACOS/M7Control"

cp "$ROOT/Info.plist" "$CONTENTS/Info.plist"

# Stamp the release version into the bundle's copy of Info.plist (never the committed one).
if [[ -n "${HUB_VERSION:-}" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $HUB_VERSION" "$CONTENTS/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${HUB_VERSION##*.}" "$CONTENTS/Info.plist"
  echo "Version: $HUB_VERSION"
fi

echo "Generating AppIcon.icns..."
ICONSET="$BUILD_DIR/AppIcon.iconset"
rm -rf "$ICONSET"
clang -fobjc-arc -O2 -framework Cocoa "$ROOT/make_icon.m" -o "$BUILD_DIR/make_icon"
"$BUILD_DIR/make_icon" "$ICONSET"
iconutil -c icns "$ICONSET" -o "$RESOURCES/AppIcon.icns"
rm -rf "$ICONSET" "$BUILD_DIR/make_icon"

# Sign with a stable identity. An ad-hoc signature changes on every build, which
# makes macOS forget the Accessibility grant that the ⌘+Brightness keys need.
# Override with M7_SIGN_IDENTITY="<name or SHA-1>". Defaults to the dedicated
# "M7 Control Local Signing" identity, then any valid code-signing identity,
# falling back to ad-hoc. HUB_SIGN_IDENTITY (set by CI) wins over all of these.
DEFAULT_IDENTITY="M7 Control Local Signing"
if [[ -n "${HUB_SIGN_IDENTITY:-}" ]]; then
  SIGN_IDENTITY="$HUB_SIGN_IDENTITY"
else
  VALID_IDENTITIES="$(security find-identity -v -p codesigning 2>/dev/null || true)"
  if [[ -n "${M7_SIGN_IDENTITY:-}" ]]; then
    SIGN_IDENTITY="$M7_SIGN_IDENTITY"
  elif grep -qF "\"$DEFAULT_IDENTITY\"" <<<"$VALID_IDENTITIES"; then
    SIGN_IDENTITY="$DEFAULT_IDENTITY"
  else
    SIGN_IDENTITY="$(awk -F'"' 'NF>1 {print $2; exit}' <<<"$VALID_IDENTITIES")"
  fi
fi
if [[ -n "$SIGN_IDENTITY" ]]; then
  codesign --force --deep --identifier com.m7control.app --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
  echo "Signed with: $SIGN_IDENTITY"
else
  codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true
  echo "warning: no code-signing identity found; signed ad-hoc." >&2
  echo "         Accessibility permission will need re-granting after each build." >&2
fi

echo "Built: $APP_BUNDLE"

# Install into /Applications and relaunch (skip with --no-install).
if [[ "${1:-}" != "--no-install" ]]; then
  INSTALL_PATH="/Applications/M7 Control.app"
  BINARY_MATCH="M7 Control.app/Contents/MacOS/M7Control"
  WAS_RUNNING=0
  if pgrep -f "$BINARY_MATCH" >/dev/null; then
    WAS_RUNNING=1
    osascript -e "quit app \"$INSTALL_PATH\"" >/dev/null 2>&1 || true
    for _ in 1 2 3 4 5; do pgrep -f "$BINARY_MATCH" >/dev/null || break; sleep 1; done
    pkill -f "$BINARY_MATCH" || true
  fi
  rm -rf "$INSTALL_PATH"
  ditto "$APP_BUNDLE" "$INSTALL_PATH"
  echo "Installed: $INSTALL_PATH"
  open "$INSTALL_PATH"
  [[ $WAS_RUNNING -eq 1 ]] && echo "Relaunched M7 Control." || echo "Launched M7 Control."
fi
