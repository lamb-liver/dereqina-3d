#!/bin/sh
set -e
cd "$(dirname "$0")"
DEST="$HOME/.local/opt/dereqina-pet"
mkdir -p "$DEST" "$HOME/.local/share/applications" "$HOME/.local/share/icons/hicolor/256x256/apps"
cp dereqina-pet "$DEST/"
fontdir=fonts
if [ ! -d "$fontdir" ]; then fontdir=../macos/fonts; fi
mkdir -p "$DEST/fonts"
cp "$fontdir/NaikaiFont-Regular.ttf" "$fontdir/OFL.txt" "$DEST/fonts/"
rm -rf "$DEST/pack" "$DEST/Extras"
if [ -d pack ]; then cp -a pack "$DEST/pack"; else cp -a ../macos/pack "$DEST/pack"; fi
if [ -d Extras ]; then cp -a Extras "$DEST/Extras"; else cp -a ../macos/Extras "$DEST/Extras"; fi
cp dereqina-pet.png "$HOME/.local/share/icons/hicolor/256x256/apps/dereqina-pet.png"
sed "s|^Exec=.*|Exec=$DEST/dereqina-pet|" dereqina-pet.desktop > "$HOME/.local/share/applications/dereqina-pet.desktop"
if [ "$1" = "--autostart" ]; then mkdir -p "$HOME/.config/autostart"; cp "$HOME/.local/share/applications/dereqina-pet.desktop" "$HOME/.config/autostart/"; fi
echo "installed to $DEST"
