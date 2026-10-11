#!/bin/bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"
CONFIG="${1:-debug}"
DEST="${2:-$ROOT_DIR/work/build/Pulse.app}"
BUILD_COMMAND=(swift build -c "$CONFIG")
if [[ "$CONFIG" == "release" ]]; then BUILD_COMMAND+=(--arch arm64 --arch x86_64); fi
"${BUILD_COMMAND[@]}" --product Pulse
BIN_DIR="$("${BUILD_COMMAND[@]}" --show-bin-path)"
mkdir -p "$ROOT_DIR/work/icon/Pulse.iconset"
if [[ ! -f "$ROOT_DIR/Resources/Pulse.icns" ]]; then
  swift "$ROOT_DIR/script/create_icon.swift" "$ROOT_DIR/work/icon/master.png"
  for DIM in 16 32 128 256 512; do
    sips -z "$DIM" "$DIM" "$ROOT_DIR/work/icon/master.png" --out "$ROOT_DIR/work/icon/Pulse.iconset/icon_${DIM}x${DIM}.png" >/dev/null
    DOUBLE=$((DIM*2))
    sips -z "$DOUBLE" "$DOUBLE" "$ROOT_DIR/work/icon/master.png" --out "$ROOT_DIR/work/icon/Pulse.iconset/icon_${DIM}x${DIM}@2x.png" >/dev/null
  done
  iconutil -c icns "$ROOT_DIR/work/icon/Pulse.iconset" -o "$ROOT_DIR/Resources/Pulse.icns"
fi
if [[ -d "$DEST" ]]; then rm -rf "$DEST"; fi
mkdir -p "$DEST/Contents/MacOS" "$DEST/Contents/Resources"
cp "$BIN_DIR/Pulse" "$DEST/Contents/MacOS/Pulse"
cp "$ROOT_DIR/Resources/Info.plist" "$DEST/Contents/Info.plist"
cp "$ROOT_DIR/Resources/Pulse.icns" "$DEST/Contents/Resources/"
cp "$ROOT_DIR/docs/THIRD-PARTY-NOTICES.md" "$DEST/Contents/Resources/"
printf 'APPL????' > "$DEST/Contents/PkgInfo"
chmod +x "$DEST/Contents/MacOS/Pulse"
codesign --force --sign - --options runtime "$DEST"
codesign --verify --strict --verbose=2 "$DEST"
printf '%s\n' "$DEST"
