#!/bin/bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP="${1:-$ROOT_DIR/outputs/Pulse.app}"
test -f "$APP/Contents/Info.plist"
test -f "$APP/Contents/Resources/Pulse.icns"
test -f "$APP/Contents/Resources/THIRD-PARTY-NOTICES.md"
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")" = "1.0.0"
test "$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$APP/Contents/Info.plist")" = "14.0"
codesign --verify --strict --verbose=2 "$APP"
ARCHS="$(lipo -archs "$APP/Contents/MacOS/Pulse")"
[[ " $ARCHS " == *" arm64 "* ]]
[[ " $ARCHS " == *" x86_64 "* ]]
printf 'Verified architectures: %s\n' "$ARCHS"
otool -L "$APP/Contents/MacOS/Pulse"
if otool -L "$APP/Contents/MacOS/Pulse" | awk '/^\t/{print $1}' | rg '^/(Users|opt|usr/local)'; then
  printf 'Unexpected runtime dependency\n' >&2;exit 1
fi
codesign -dvv "$APP" 2>&1
if [[ -f "$ROOT_DIR/outputs/Pulse-1.0.0.dmg" ]]; then hdiutil verify "$ROOT_DIR/outputs/Pulse-1.0.0.dmg";fi
printf 'Bundle validation passed. Gatekeeper assessment follows and can reject ad-hoc local builds.\n'
spctl --assess --type execute --verbose=2 "$APP" || true
