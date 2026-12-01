#!/bin/zsh
set -euo pipefail
PROJECT_DIR="${0:A:h:h}"
ICONSET_DIR="$PROJECT_DIR/.build/Resonant.iconset"
LOGO_PATH="$PROJECT_DIR/Sources/ResonantApp/Resources/ResonantLogo.png"
APP_ICON_PATH="$PROJECT_DIR/Sources/ResonantApp/Resources/ResonantAppIcon.png"
mkdir -p "$ICONSET_DIR" "$PROJECT_DIR/Branding"
swift "$PROJECT_DIR/scripts/render-icon.swift" "$LOGO_PATH" "$APP_ICON_PATH"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$APP_ICON_PATH" --out "$ICONSET_DIR/icon_${size}x${size}.png" >/dev/null
    doubled=$((size * 2))
    sips -z "$doubled" "$doubled" "$APP_ICON_PATH" --out "$ICONSET_DIR/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET_DIR" -o "$PROJECT_DIR/Branding/Resonant.icns"
