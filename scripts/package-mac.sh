#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
if [[ $# == 0 ]]; then
  ./build.command "$tmp/Puente.app"
  (cd "$tmp" && zip -qr app.zip Puente.app)
else
  cp "$1" "$tmp/app.zip"
  unzip -q "$tmp/app.zip" -d "$tmp"
fi
codesign --verify --deep --strict "$tmp/Puente.app"
version=$(plutil -extract CFBundleShortVersionString raw "$tmp/Puente.app/Contents/Info.plist")
[[ "$version" =~ ^[0-9.]+$ ]]
digest=$(shasum -a 256 "$tmp/app.zip" | cut -d' ' -f1)
installer="$tmp/Install-Puente.command"
sed -e "s/@VERSION@/$version/g" -e "s/@SHA256@/$digest/g" scripts/installer.sh > "$installer"
echo __PUENTE_ZIP__ >> "$installer"
base64 -b 76 -i "$tmp/app.zip" >> "$installer"
chmod 755 "$installer"
HOME="$tmp" "$installer" --check-only
(cd "$tmp" && zip -q Install-Puente.zip Install-Puente.command)
cp "$tmp/Install-Puente.zip" Install-Puente.zip
