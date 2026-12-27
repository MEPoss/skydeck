#!/bin/bash
# Compila e crea Skydeck.app in questa cartella.
set -e
cd "$(dirname "$0")"
swift build -c release
APP=Skydeck.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/Skydeck "$APP/Contents/MacOS/Skydeck"
mkdir -p "$APP/Contents/Resources"
cp Resources/* "$APP/Contents/Resources/"
# L'icona (Icon Composer) va compilata con actool, che sta dentro Xcode.
mkdir -p "$APP/Contents/Resources"
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun actool Skydeck.icon \
  --compile "$APP/Contents/Resources" --platform macosx --minimum-deployment-target 26.0 \
  --app-icon Skydeck --output-partial-info-plist .build/icon-info.plist >/dev/null
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Skydeck</string>
<key>CFBundleIdentifier</key><string>org.example.skydeck</string>
<key>CFBundleName</key><string>Skydeck</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.4.18</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
<key>CFBundleIconName</key><string>Skydeck</string>
<key>CFBundleIconFile</key><string>Skydeck</string>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
STAGE=$(mktemp -d)
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname Skydeck -srcfolder "$STAGE" -ov -format UDZO Skydeck.dmg
rm -rf "$STAGE"
echo "Creati: $(pwd)/$APP e $(pwd)/Skydeck.dmg"
