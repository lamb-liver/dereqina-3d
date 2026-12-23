#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
# Build in an empty staging directory. Publish just one signed artifact.
dest="../德蕾琪娜3D.app"
stage="$(mktemp -d ../.build-XXXXXX)"
trap 'if [[ -d "$stage/previous.app" && ! -e "$dest" ]]; then mv "$stage/previous.app" "$dest"; fi; if [[ ! -d "$stage/previous.app" ]]; then rm -rf "$stage"; fi' EXIT
app="$stage/德蕾琪娜3D.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp src/Info-pet.plist "$app/Contents/Info.plist"
cp NOTICE.txt "$app/Contents/Resources/"
ditto Extras "$app/Contents/Resources/Extras"
ditto pack "$app/Contents/Resources/pack"
swiftc -O -target arm64-apple-macos13.0 src/*.swift -o "$app/Contents/MacOS/Dereqina3D"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
if [[ -e "$dest" ]]; then
  [[ ! -L "$dest" && "$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$dest/Contents/Info.plist")" == "0.7.0" && "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$dest/Contents/Info.plist")" == "local.dereqina.pet3d.companion" ]] || { echo "保留既有其他版本，建置停止" >&2; exit 1; }
  mv "$dest" "$stage/previous.app"
fi
mv "$app" "$dest"
if [[ -d "$stage/previous.app" ]]; then rm -rf "$stage/previous.app"; fi
