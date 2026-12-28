#!/bin/bash
# Crea appcast.xml, il file che annuncia la versione nuova alle app installate.
# Va caricato in ogni release insieme a Skydeck.dmg, altrimenti il controllo non trova niente.
# Con "intel" crea appcast-intel.xml, da caricare insieme a Skydeck-Intel.dmg.
# Uso: ./appcast.sh note.md [intel]   (serve la chiave di firma "skydeck" nel Portachiavi)
set -e
NOTES=$(realpath "$1")
cd "$(dirname "$0")"
if [ "$2" = intel ]; then NAME=Skydeck-Intel; FEED=appcast-intel.xml; else NAME=Skydeck; FEED=appcast.xml; fi
VERSION=$(sed -n 's/^VERSION=//p' build.sh)
STAGE=$(mktemp -d)
cp $NAME.dmg "$STAGE/"
cp "$NOTES" "$STAGE/$NAME.md"
.build/artifacts/sparkle/Sparkle/bin/generate_appcast --account skydeck --embed-release-notes --maximum-deltas 0 \
  --download-url-prefix "https://github.com/MEPoss/skydeck/releases/download/v$VERSION/" \
  --link https://skydeckapp.vercel.app "$STAGE"
cp "$STAGE/$FEED" .
rm -rf "$STAGE"
echo "Creato: $(pwd)/$FEED per la $VERSION"
