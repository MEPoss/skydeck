#!/bin/bash
# Crea appcast.xml, il file che annuncia la versione nuova alle app installate.
# Va caricato in ogni release insieme a Skydeck.dmg, altrimenti il controllo non trova niente.
# Uso: ./appcast.sh note.md   (serve la chiave di firma "skydeck" nel Portachiavi)
set -e
NOTES=$(realpath "$1")
cd "$(dirname "$0")"
VERSION=$(sed -n 's/^VERSION=//p' build.sh)
STAGE=$(mktemp -d)
cp Skydeck.dmg "$STAGE/"
cp "$NOTES" "$STAGE/Skydeck.md"
.build/artifacts/sparkle/Sparkle/bin/generate_appcast --account skydeck --embed-release-notes --maximum-deltas 0 \
  --download-url-prefix "https://github.com/MEPoss/skydeck/releases/download/v$VERSION/" \
  --link https://skydeckapp.vercel.app "$STAGE"
cp "$STAGE/appcast.xml" .
rm -rf "$STAGE"
echo "Creato: $(pwd)/appcast.xml per la $VERSION"
