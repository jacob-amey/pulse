#!/bin/bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
MODE="${1:-run}"
pkill -x Pulse >/dev/null 2>&1 || true
"$ROOT_DIR/script/build.sh" debug
APP="$ROOT_DIR/work/build/Pulse.app"
case "$MODE" in
 run) open -n "$APP" ;;
 --verify) open -n "$APP"; sleep 2; pgrep -x Pulse >/dev/null ;;
 --debug) lldb -- "$APP/Contents/MacOS/Pulse" ;;
 --logs|--telemetry) open -n "$APP"; /usr/bin/log stream --info --style compact --predicate 'subsystem == "com.pulse.monitor"' ;;
 *) printf 'Usage: %s [run|--verify|--debug|--logs|--telemetry]\n' "$0";exit 2 ;;
esac
