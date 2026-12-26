#!/bin/sh
set -e
cd "$(dirname "$0")"
DEST="$HOME/.local/opt/dereqina-pet"
mkdir -p "$DEST" "$HOME/.local/share/applications" "$HOME/.local/share/icons/hicolor/256x256/apps"
cp desktop-pet "$DEST/"
fontdir=fonts
if [ ! -d "$fontdir" ]; then fontdir=../macos/fonts; fi
mkdir -p "$DEST/fonts"
cp "$fontdir/NaikaiFont-Regular.ttf" "$fontdir/OFL.txt" "$DEST/fonts/"
rm -rf "$DEST/pack" "$DEST/Extras"
if [ -d pack ]; then cp -a pack "$DEST/pack"; else cp -a ../macos/pack "$DEST/pack"; fi
if [ -d Extras ]; then cp -a Extras "$DEST/Extras"; else cp -a ../macos/Extras "$DEST/Extras"; fi
cp dereqina-pet.png "$HOME/.local/share/icons/hicolor/256x256/apps/dereqina-pet.png"
sed "s|^Exec=.*|Exec=$DEST/desktop-pet|" dereqina-pet.desktop > "$HOME/.local/share/applications/dereqina-pet.desktop"
autostart="$HOME/.config/autostart/dereqina-pet.desktop"
if [ "${1:-}" = "--autostart" ]; then
  mkdir -p "$HOME/.config/autostart"
  cp "$HOME/.local/share/applications/dereqina-pet.desktop" "$autostart"
elif [ -f "$autostart" ] && [ ! -L "$autostart" ] && grep -Fqx "Exec=$DEST/dereqina-pet" "$autostart"; then
  # Migrate only our old command. Keep user options, including Hidden=true.
  sed -i '/^Exec=/s|/dereqina-pet$|/desktop-pet|' "$autostart"
fi
echo "installed to $DEST"
