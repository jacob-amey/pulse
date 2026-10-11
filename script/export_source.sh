#!/bin/bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$ROOT_DIR/work/source" "$ROOT_DIR/outputs"
SOURCE_WORK="$(mktemp -d "$ROOT_DIR/work/source/export.XXXXXX")"
trap 'rm -rf "$SOURCE_WORK"' EXIT
SOURCE_STAGE="$SOURCE_WORK/Pulse-1.0.0-Source"
mkdir -p "$SOURCE_STAGE"
for ITEM in Package.swift README.md CONTRIBUTING.md LICENSE .gitignore .swift-format .github Sources Tests Resources script docs; do
    ditto --norsrc --noextattr --noqtn "$ROOT_DIR/$ITEM" "$SOURCE_STAGE/$ITEM"
done
ditto -c -k --norsrc --noextattr --keepParent "$SOURCE_STAGE" "$ROOT_DIR/outputs/Pulse-1.0.0-Source.zip"
cd "$ROOT_DIR/outputs"
PACKAGES=()
for PACKAGE in Pulse-1.0.0.dmg Pulse-1.0.0.zip Pulse-1.0.0-Source.zip; do
    if [[ -f "$PACKAGE" ]]; then PACKAGES+=("$PACKAGE"); fi
done
shasum -a 256 "${PACKAGES[@]}" > SHA256SUMS.txt
