#!/bin/bash
set -eu
cd "$(dirname "$0")"
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
app="${1:-$PWD/Puente.app}"
widget="$app/Contents/PlugIns/PuenteWidget.appex"
for name in PuenteWidget Puente; do
  if [[ "$name" == PuenteWidget ]]; then
    dir="$widget"; suffix=.widget; kind=XPC!; extra='-application-extension -Xlinker -e -Xlinker _NSExtensionMain -Xlinker -u -Xlinker _main'
    config='<key>NSExtension</key><dict><key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string></dict>'
  else
    dir="$app"; suffix=''; kind=APPL; extra='Practice.swift'
    config='<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>Puente</string><key>CFBundleURLSchemes</key><array><string>puentegreg</string></array></dict></array>'
  fi
  mkdir -p "$dir/Contents/MacOS"
  cat > "$dir/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.gregselvin.Puente$suffix</string>
<key>CFBundleDisplayName</key><string>Puente</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
<key>CFBundleName</key><string>$name</string>
<key>CFBundleExecutable</key><string>$name</string>
<key>CFBundlePackageType</key><string>$kind</string>
<key>CFBundleVersion</key><string>7</string>
<key>CFBundleShortVersionString</key><string>1.5.1</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
$config
</dict></plist>
PLIST
  xcrun swiftc -module-cache-path "${TMPDIR:-/tmp}/PuenteModules" -parse-as-library -target arm64-apple-macosx15.0 $extra "$name.swift" -o "$dir/Contents/MacOS/$name"
  xattr -cr "$dir"
  entitlements=Sandbox.plist
  if [[ "$name" == Puente ]]; then
    entitlements=Voice.plist
    for key in NSMicrophoneUsageDescription NSSpeechRecognitionUsageDescription; do
      plutil -insert "$key" -string "$(plutil -extract "$key" raw AppInfo.plist)" "$dir/Contents/Info.plist"
    done
  fi
  codesign -f -s - --entitlements "$entitlements" "$dir"
done
codesign --verify --deep --strict "$app"
