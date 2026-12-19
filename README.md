# Puente 1.2

Puente runs on Apple devices and translates between English and Spanish using Apple Translation. Choose Auto or select the source language. Press Return or Command-Return to translate and Shift-Return to insert a line break. Search, reuse, copy or delete translations in History. History stays in the app’s local preferences.

## Build and run

Use an Apple silicon Mac running macOS 15 or later with full Xcode installed at `/Applications/Xcode.app`. The build uses Swift and Apple frameworks directly. No Xcode project or external packages are required.

From the repository root, run

```bash
out="$(mktemp -d)"
./build.command "$out/Puente.app" && open "$out/Puente.app"
```

The script builds the widget and app, embeds the extension, signs both locally and checks the bundle. Without an argument it writes `Puente.app` in this folder. Use a fresh output path. The build is for local use and has no distribution certificate or notarization.

## Desktop widget

For a persistent installation, quit Puente, copy the built app to your Applications folder and launch that copy. Right-click the desktop, choose **Edit Widgets** and search for **Puente**. The widget opens the translation window or history. Apple may prompt for language downloads on first use.

## Files

- `Puente.swift` contains the SwiftUI app, keyboard handling, language detection, translation and history.
- `PuenteWidget.swift` defines the small and medium WidgetKit shortcuts.
- `Sandbox.plist` supplies the sandbox entitlements for both targets.
- `build.command` generates the bundle metadata and builds both targets. Keep the widget’s `_NSExtensionMain` entry point and retained Swift `_main` when changing linker flags.
