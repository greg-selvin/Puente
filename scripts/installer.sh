#!/bin/bash
# This file is the installer template. The packaging script appends the bundled app.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
version='@VERSION@'
digest='@SHA256@'
fail() { printf '\nPuente could not be installed. %s\n' "$*" >&2; exit 1; }
echo "Installing Puente ${version}..."
[[ "$(uname -s)" == Darwin ]] || fail "This installer requires macOS."
os=$(sw_vers -productVersion)
[[ "${os%%.*}" -ge 15 ]] || fail "Puente requires macOS 15 or newer."
[[ "$(uname -m)" == arm64 || "$(sysctl -n hw.optional.arm64 2>/dev/null || true)" == 1 ]] || fail "This version requires a Mac with Apple silicon."
folder="$HOME/Applications"
target="$folder/Puente.app"
[[ "$HOME" == /* && "$HOME" != / ]] || fail "Could not find your home folder."
mkdir -p "$folder" || fail "Could not create your Applications folder."
stage=$(mktemp -d "$folder/.puente.XXXXXXXX") || fail "Could not prepare your Applications folder."
moved=0
placed=0
committed=0
cleanup() {
  code=$?
  trap - EXIT
  set +e
  if [[ $committed == 0 ]]; then
    if [[ $placed == 1 ]]; then mv "$target" "$stage/failed.app"; fi
    if [[ $moved == 1 ]]; then
      if [[ -e "$target" || -L "$target" ]] || ! mv "$stage/previous.app" "$target"; then
        echo "Your previous app is in $stage/previous.app" >&2
        exit 1
      fi
      echo "Your previous version was restored."
    fi
    if [[ $code != 0 ]]; then echo "Your translation history was left untouched." >&2; fi
  fi
  rm -rf "$stage"
  exit "$code"
}
trap cleanup EXIT
trap 'exit 1' INT TERM HUP
# Read only the payload after the marker at the end of this script.
sed '1,/^__PUENTE_ZIP__$/d' "$0" | base64 -D > "$stage/app.zip" || fail "Please download the installer again."
actual=$(shasum -a 256 "$stage/app.zip" | cut -d' ' -f1)
[[ "$actual" == "$digest" ]] || fail "The download is incomplete or damaged. Please download it again."
unzip -q "$stage/app.zip" -d "$stage" || fail "Could not unpack Puente. Check free disk space."
info() { plutil -extract "$2" raw "$1/Contents/Info.plist"; }
verify() {
  [[ -x "$1/Contents/MacOS/Puente" && -x "$1/Contents/PlugIns/PuenteWidget.appex/Contents/MacOS/PuenteWidget" ]] &&
  [[ "$(info "$1" CFBundleIdentifier)" == com.gregselvin.Puente && "$(info "$1" CFBundleShortVersionString)" == "$version" ]] &&
  codesign --verify --deep --strict "$1"
}
verify "$stage/Puente.app" || fail "The app failed verification. Please download a fresh copy."
if [[ "${1:-}" == --check-only ]]; then echo "Puente $version verified."; exit 0; fi
if [[ -e "$target" || -L "$target" ]]; then
  [[ ! -L "$target" && -d "$target" && "$(info "$target" CFBundleIdentifier)" == com.gregselvin.Puente ]] || fail "Another item named Puente.app is in your Applications folder. Move it first."
  old=$(info "$target" CFBundleVersion)
  new=$(info "$stage/Puente.app" CFBundleVersion)
  [[ "$old" =~ ^[0-9]+$ && "$old" -le "$new" ]] || fail "Please get the latest installer. Your existing version may be newer."
fi
if pgrep -x -u "$UID" Puente >/dev/null; then
  echo "Quit Puente with Command-Q. Installation will continue automatically."
  while pgrep -x -u "$UID" Puente >/dev/null; do sleep 1; done
fi
if [[ -d "$target" ]]; then
  backup="$HOME/Library/Application Support/Puente/Backups"
  mkdir -p "$backup"
  copy="$backup/Puente-$(date +%Y%m%d-%H%M%S)-$$.zip"
  (cd "$folder"; zip -qry "$copy" Puente.app) && unzip -tqq "$copy" || fail "Could not back up your current app."
  mv "$target" "$stage/previous.app"
  moved=1
fi
mv "$stage/Puente.app" "$target" || fail "Could not move Puente into Applications."
placed=1
verify "$target" || fail "The installed copy did not pass verification."
open "$target" || fail "macOS could not open Puente. Check System Settings > Privacy & Security."
committed=1
echo "Puente $version installed in $folder. You can close this window."
exit 0
