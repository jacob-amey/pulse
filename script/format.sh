#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "${1:-}" == '--check' ]]; then
    xcrun swift-format lint --strict --configuration .swift-format Package.swift Sources Tests --recursive
elif [[ $# -eq 0 ]]; then
    xcrun swift-format format --in-place --configuration .swift-format Package.swift Sources Tests --recursive
else
    printf 'Usage: %s [--check]\n' "$0" >&2
    exit 2
fi
