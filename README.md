# Puente 1.5.1

## Install or update Puente on Mac

**[Download the Mac installer](https://github.com/greg-selvin/Puente/raw/refs/heads/main/Install-Puente.zip)**

Requires an Apple silicon Mac (M1 or newer) running macOS 15 or later. No Xcode, administrator password or typing required for installation.

1. Quit Puente if it’s open.
2. Open **Downloads**. If you see **Install-Puente.zip**, double-click it to unpack it.
3. Double-click **Install-Puente.command**. A Terminal window opens and Puente starts automatically. Once you see the installed message, close the window.

This build is not notarized by Apple. If macOS blocks the file, confirm it came from this repository and follow [Apple’s instructions for opening a trusted app](https://support.apple.com/en-us/102445). Only approve files you trust.

Puente installs in your home folder under **Applications**. Updates keep your translation history and back up the previous app in `~/Library/Application Support/Puente/Backups`. On first use, allow the English and Spanish language downloads if prompted.

## About Puente

Puente runs on Apple devices and translates between English and Spanish using Apple Translation. It supports macOS 15+, iOS 18+ and iPadOS 18+. The app and widget share one Xcode project. There are no third-party dependencies.

## Practice your vocabulary

Open Practice to review unique English and Spanish pairs from local translation history. Search either language to narrow the round, then choose Quiz me. Read the English prompt, tap Speak Spanish and wait for Listening before answering. Pause to finish or select Finish. First word and Next word reveal the answer gradually. Show Spanish reveals the full phrase and Listen plays an example.

The results count first attempts matching the saved phrase without hints. Case and punctuation are ignored. Other wordings can be valid. Retry missed, skipped and assisted phrases at the end of a round.

The separate 1–10 pronunciation estimate compares the sound and timing of the recording to one synthesized Mexican Spanish voice. For different wording it uses the recognized Spanish words. It compares normalized spectral bands and loudness contours using dynamic time warping and a duration penalty. A 10 is a close match to this voice. The scale is heuristic and has not been calibrated against native speakers. Voice quality, the microphone and background noise can affect the result. A Mexican Spanish system voice is required for scoring. If the local Spanish recognizer cannot transcribe, Practice still compares the audio with the saved phrase and labels word accuracy as unverified. A live meter shows input and a countdown. Microphone errors appear in an alert. Quiz audio stays in memory during evaluation and quiz attempts do not enter History.

## Speak and listen

Choose the microphone for the language you will speak, English or Español. Allow microphone and speech recognition access when prompted. Wait for Listening, say a word or short phrase, then pause or tap Finish. Puente pronounces the recognized text and reads the translation aloud. Cancel discards the recording without changing the previous input. Listening stops after 15 seconds at most.

The speaker beside the microphones reads the source text. The speaker by the result reads the translation. To practice pronunciation without translating, type a word, choose its language and tap the source speaker. Voices prefer Mexican Spanish and US English.

Puente requests on-device recognition only and does not save audio. If a language is unavailable, check Dictation settings or type instead. Only the main app requests microphone access. Successful translations appear in local history, where you can delete them.

## Run on iPhone or iPad

1. Open `Puente.xcodeproj` in Xcode on your Mac. Select the **Puente** scheme.
2. In **Xcode > Settings > Apple Accounts**, sign in with your Apple Account. Select the blue project icon and choose the same team under **Signing & Capabilities** for **Puente** and **PuenteWidget**. Leave automatic signing enabled.
3. Connect and unlock your device, accept the pairing prompt, and enable Developer Mode if prompted. Select the device as the run destination and press **Command-R**. Repeat for your other device.
4. Open Puente and try a translation. Allow the English and Spanish downloads if requested. Test offline on the device after downloading both languages.

If the bundle identifier is unavailable, set the project-level user-defined build setting `PUENTE_BUNDLE_ID` to a unique value. The widget inherits the same prefix. A new identifier creates a separate app with separate history.

See [Apple’s device setup guide](https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices).

## Build from source on Mac (developers)

Choose **My Mac** in Xcode and press **Command-R**. Alternatively, on Apple silicon with full Xcode at `/Applications/Xcode.app`, run the following in the repository root.

```bash
out="$(mktemp -d)"
./build.command "$out/Puente.app" && open "$out/Puente.app"
```

The script builds and signs the app and embedded widget for local use. Without an argument it writes `Puente.app` in this folder. Use a fresh output path. For a persistent installation, quit Puente, copy the app to your Applications folder and launch it there. The default bundle identifier and history key match version 1.2.

Run `./scripts/package-mac.sh` on Apple silicon to rebuild and verify the self-contained installer. Commit the regenerated `Install-Puente.zip` with each Mac release. The installer template lives in `scripts/installer.sh`.

## Translate and review

- Choose Auto, English or Spanish. Type, paste or use system dictation.
- Return, Command-Return or the on-screen Go key translates. Shift-Return or the keyboard toolbar’s New line button inserts a line break.
- Tap the speaker to hear the result in Mexican Spanish or US English. Reverse loads the result as the next input.
- History supports search, reuse, copy and deletion. Each device stores its own history locally. There is no iCloud sync.
- After launching the app, open the widget gallery on the Mac desktop or mobile Home Screen and search for Puente. The small widget opens Translate. The medium widget also links to History.

## Verify a build

Run `./verify.command` with Xcode and Python 3 installed. It builds unsigned Mac, iOS device and iOS simulator products in a temporary directory. It checks the app and extension executables, bundle identifiers, widget extension point and both mobile device families. These checks do not install the app or test translation on a physical device.

For a manual check, type “Buenos días.”, add a new line, type “¿Cómo estás?” and submit. Confirm that the result appears in English, play it aloud, then reopen the app and search History for “días”. Check widget links on each device.
