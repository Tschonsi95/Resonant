#!/bin/zsh
set -euo pipefail
PROJECT_DIR="${0:A:h:h}"
APP_DIR="${PROJECT_DIR:h}/Resonant.app"
"$PROJECT_DIR/scripts/build-icon.sh"
swift build --package-path "$PROJECT_DIR" -c release --arch arm64 --product Resonant -Xswiftc -gnone
BIN_DIR=$(swift build --package-path "$PROJECT_DIR" -c release --arch arm64 --show-bin-path)
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BIN_DIR/Resonant" "$APP_DIR/Contents/MacOS/Resonant.new"
mv -f "$APP_DIR/Contents/MacOS/Resonant.new" "$APP_DIR/Contents/MacOS/Resonant"
cp "$PROJECT_DIR/Branding/Resonant.icns" "$APP_DIR/Contents/Resources/Resonant.icns"
cp "$PROJECT_DIR/Sources/ResonantApp/Resources/ResonantAppIcon.png" "$APP_DIR/Contents/Resources/ResonantAppIcon.png"
cp "$PROJECT_DIR/Sources/ResonantApp/Resources/ResonantLogo.png" "$APP_DIR/Contents/Resources/ResonantLogo.png"
if [[ -d "$BIN_DIR/Resonant_ResonantApp.bundle" ]]; then
    cp -R "$BIN_DIR/Resonant_ResonantApp.bundle" "$APP_DIR/Contents/Resources/"
fi
cat > "$APP_DIR/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Resonant</string>
<key>CFBundleIdentifier</key><string>local.resonant.prototype</string>
<key>CFBundleName</key><string>Resonant</string>
<key>CFBundleDisplayName</key><string>Resonant</string>
<key>CFBundleIconFile</key><string>Resonant</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.7.3</string>
<key>CFBundleVersion</key><string>14</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSMicrophoneUsageDescription</key><string>Resonant analysiert die von dir ausgewählten Audioeingänge für Spektrum und Laufzeitmessung. Es werden keine Audioaufnahmen gespeichert oder übertragen.</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
# Synced Documents folders can re-create FinderInfo attributes while codesign runs.
# Sign a clean temporary copy, then install its signature and binary atomically.
SIGN_DIR=$(mktemp -d "${TMPDIR:-/tmp/}resonant-sign.XXXXXX")
trap 'rm -rf "$SIGN_DIR"' EXIT
STAGED_APP="$SIGN_DIR/Resonant.app"
ditto --noextattr --norsrc "$APP_DIR" "$STAGED_APP"
codesign --force --sign - "$STAGED_APP"
codesign --verify --deep --strict "$STAGED_APP"
cp "$STAGED_APP/Contents/MacOS/Resonant" "$APP_DIR/Contents/MacOS/Resonant.new"
mv -f "$APP_DIR/Contents/MacOS/Resonant.new" "$APP_DIR/Contents/MacOS/Resonant"
ditto --noextattr --norsrc "$STAGED_APP/Contents/_CodeSignature" "$APP_DIR/Contents/_CodeSignature"
print "App erstellt: $APP_DIR"
