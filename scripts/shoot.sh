#!/usr/bin/env bash
#
# Capture the frontmost Orbion window after a short countdown. Run from any
# terminal while Orbion is the active app and you have the right view open.
#
# Usage:
#   ./scripts/shoot.sh dashboard
#   ./scripts/shoot.sh research
#   ./scripts/shoot.sh keywords
#
# Output: docs/screenshots/<name>.png with the window's rounded corners +
# system drop shadow on a transparent background.

set -euo pipefail

NAME="${1:-shot}"
DELAY="${SHOOT_DELAY:-3}"
OUT_DIR="$(cd "$(dirname "$0")/.." && pwd)/docs/screenshots"
mkdir -p "$OUT_DIR"
OUT="$OUT_DIR/$NAME.png"

echo "Switching to Orbion. Capturing in ${DELAY}s..."
osascript -e 'tell application "Orbion" to activate' 2>/dev/null || true
sleep "$DELAY"

# -o   no shadow added (we keep the real one from the live window)
# -w   capture the window the cursor is over; the window-picker UI starts
#      with the frontmost window already targeted, so a single click captures.
# -W   wait for user click to confirm the window (consistent results)
screencapture -W -o "$OUT"
echo "Saved $OUT"
