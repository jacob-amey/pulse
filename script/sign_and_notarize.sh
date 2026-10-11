#!/bin/bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
: "${PULSE_DEVELOPER_ID:?Set PULSE_DEVELOPER_ID to a Developer ID Application identity}"
: "${PULSE_NOTARY_PROFILE:?Set PULSE_NOTARY_PROFILE to a configured notarytool keychain profile}"
APP="$ROOT_DIR/outputs/Pulse.app"
codesign --force --options runtime --timestamp --sign "$PULSE_DEVELOPER_ID" "$APP"
codesign --verify --strict --verbose=2 "$APP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ROOT_DIR/work/Pulse-notarization.zip"
xcrun notarytool submit "$ROOT_DIR/work/Pulse-notarization.zip" --keychain-profile "$PULSE_NOTARY_PROFILE" --wait
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
spctl --assess --type execute --verbose=2 "$APP"
# Repackage from the now-stapled app without rebuilding or replacing its signature.
ditto "$APP" "$ROOT_DIR/work/dmg-stage/Pulse.app"
hdiutil create -volname 'Pulse 1.0.0' -srcfolder "$ROOT_DIR/work/dmg-stage" -format UDZO -ov "$ROOT_DIR/outputs/Pulse-1.0.0.dmg"
codesign --timestamp --sign "$PULSE_DEVELOPER_ID" "$ROOT_DIR/outputs/Pulse-1.0.0.dmg"
xcrun notarytool submit "$ROOT_DIR/outputs/Pulse-1.0.0.dmg" --keychain-profile "$PULSE_NOTARY_PROFILE" --wait
xcrun stapler staple "$ROOT_DIR/outputs/Pulse-1.0.0.dmg"
xcrun stapler validate "$ROOT_DIR/outputs/Pulse-1.0.0.dmg"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ROOT_DIR/outputs/Pulse-1.0.0.zip"
cd "$ROOT_DIR/outputs"
if [[ -f Pulse-1.0.0-Source.zip ]]; then
    shasum -a 256 Pulse-1.0.0.dmg Pulse-1.0.0.zip Pulse-1.0.0-Source.zip > SHA256SUMS.txt
else
    shasum -a 256 Pulse-1.0.0.dmg Pulse-1.0.0.zip > SHA256SUMS.txt
fi
