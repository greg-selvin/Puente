#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
out="$(mktemp -d)"
echo "Build products in $out"
for platform in macOS iOS "iOS Simulator"; do
  xcodebuild -quiet -project Puente.xcodeproj -scheme Puente -configuration Debug \
    -destination "generic/platform=$platform" -derivedDataPath "$out" \
    CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO build
done
python3 - "$out/Build/Products" <<'PY'
from pathlib import Path
import plistlib, sys
for suffix in ("", "-iphoneos", "-iphonesimulator"):
    app = Path(sys.argv[1]) / ("Debug" + suffix) / "Puente.app"
    root = app if suffix else app / "Contents"
    ext = root / "PlugIns" / "PuenteWidget.appex"
    if not suffix:
        ext = ext / "Contents"
    host, widget = [plistlib.loads((p / "Info.plist").read_bytes()) for p in (root, ext)]
    for key in ("NSMicrophoneUsageDescription", "NSSpeechRecognitionUsageDescription"):
        assert host.get(key) and key not in widget
    assert widget["CFBundleIdentifier"] == host["CFBundleIdentifier"] + ".widget"
    assert widget["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.widgetkit-extension"
    for target, info in [(root, host), (ext, widget)]:
        assert ((target if suffix else target / "MacOS") / info["CFBundleExecutable"]).is_file()
        if suffix:
            assert set(info["UIDeviceFamily"]) == {1, 2}
    print("Verified app and embedded widget", app)
PY
