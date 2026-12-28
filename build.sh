#!/bin/bash
# Compila e crea Skydeck.app in questa cartella.
# Uso: ./build.sh (Apple silicon) oppure ./build.sh intel (crea Skydeck-Intel.dmg, senza toccare gli altri file)
set -e
VERSION=0.5.0
cd "$(dirname "$0")"
if [ "$1" = intel ]; then
  ARCH=x86_64; SCRATCH=.build/intel; APP=$SCRATCH/app/Skydeck.app; DMG=Skydeck-Intel.dmg; FEED=appcast-intel.xml
else
  ARCH=arm64; SCRATCH=.build; APP=Skydeck.app; DMG=Skydeck.dmg; FEED=appcast.xml
fi
swift build -c release --arch $ARCH --scratch-path $SCRATCH
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp $SCRATCH/release/Skydeck "$APP/Contents/MacOS/Skydeck"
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
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>SUFeedURL</key><string>https://github.com/MEPoss/skydeck/releases/latest/download/$FEED</string>
<key>SUPublicEDKey</key><string>pGTqcac+VL5gENIVrwPAyhLH0ovhko+pypt5ICD4xJM=</string>
<key>SUEnableAutomaticChecks</key><true/>
<key>SUVerifyUpdateBeforeExtraction</key><true/>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
<key>CFBundleIconName</key><string>Skydeck</string>
<key>CFBundleIconFile</key><string>Skydeck</string>
</dict></plist>
PLIST
# Sparkle, per gli aggiornamenti: solo il processore scelto e senza i servizi per le app in sandbox.
FW="$APP/Contents/Frameworks/Sparkle.framework"
mkdir -p "$APP/Contents/Frameworks"
ditto --arch $ARCH $SCRATCH/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework "$FW"
rm -rf "$FW/XPCServices" "$FW/Versions/B/XPCServices"
codesign --force --sign - "$FW/Versions/B/Autoupdate"
codesign --force --sign - "$FW/Versions/B/Updater.app"
codesign --force --sign - "$FW"
codesign --force --sign - "$APP"
STAGE=$(mktemp -d)
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname Skydeck -srcfolder "$STAGE" -ov -format UDZO $DMG
rm -rf "$STAGE"
echo "Creati: $(pwd)/$APP e $(pwd)/$DMG"
