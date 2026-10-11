#!/bin/bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"
./script/build.sh release "$ROOT_DIR/outputs/Pulse.app"
STAGE="$ROOT_DIR/work/dmg-stage"
rm -rf "$STAGE";mkdir -p "$STAGE"
ditto "$ROOT_DIR/outputs/Pulse.app" "$STAGE/Pulse.app"
ln -s /Applications "$STAGE/Applications"
cp "$ROOT_DIR/docs/Quick-Start.md" "$STAGE/READ ME FIRST.md"
DMG="$ROOT_DIR/outputs/Pulse-1.0.0.dmg"
rm -f "$DMG"
hdiutil create -volname 'Pulse 1.0.0' -srcfolder "$STAGE" -format UDZO -ov "$DMG"
ditto -c -k --sequesterRsrc --keepParent "$ROOT_DIR/outputs/Pulse.app" "$ROOT_DIR/outputs/Pulse-1.0.0.zip"
cd "$ROOT_DIR/outputs"
shasum -a 256 Pulse-1.0.0.dmg Pulse-1.0.0.zip > SHA256SUMS.txt
