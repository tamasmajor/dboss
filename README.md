# DBoss

A macOS menu bar app for per-application volume control. Adjust the volume of each app independently, set a master level on top of the device volume, and mute any app — all from a single popover.

**[Download DBoss.dmg](https://github.com/tamasmajor/dboss/releases/latest/download/DBoss.dmg)** (Apple Silicon, macOS 14.2+). No Xcode or build tools needed. See [Install](#install) for the first-launch steps.

## How it works

macOS has no public per-process volume API. DBoss uses **CoreAudio process taps** (`CATapDescription`, available since macOS 14.2): when an app's volume is below 100%, DBoss taps its audio stream, silences the app's direct output, and replays the stream at the chosen level through the same output device. At 100% the tap is removed and the app's audio is left completely untouched.

Failure is safe: if DBoss quits or crashes, the tap is released and every app's audio goes straight back to your speakers.

## Requirements

- macOS 14.2 or later (macOS 15/26 recommended)
- Xcode with the macOS SDK and an Apple Development signing identity
- Audio capture permission granted when macOS prompts for it on first launch

## Install

Download `DBoss.dmg` from the [latest release](https://github.com/tamasmajor/dboss/releases/latest), open it and drag DBoss to Applications. No Xcode needed. The release build is for Apple Silicon Macs.

The app is not notarized, so macOS blocks it the first time you launch it. To allow it, try to open DBoss once, then go to **System Settings → Privacy & Security**, scroll down to the message about DBoss and click **Open Anyway**. Alternatively, run:

```zsh
xattr -d com.apple.quarantine /Applications/DBoss.app
```

Release builds are ad-hoc signed, so macOS may ask for audio capture permission again after you update.

![DBoss popover showing per-app volume sliders, device volume and master](screenshot.png)

## Build from source

```zsh
./build.sh          # produces build/DBoss.app
./build.sh install  # also copies to ~/Applications/DBoss.app
./build.sh dmg      # also produces build/DBoss.dmg
```

The script signs the app with your Apple Development certificate if one is available, so the audio-capture permission survives rebuilds without re-prompting. Without one it signs ad hoc.

## Releasing

Push a version tag and GitHub Actions builds the DMG and attaches it to a GitHub release:

```zsh
git tag v1.0.0
git push origin v1.0.0
```

## Usage

After launching, a slider icon appears in the menu bar. Click it to open the mixer.

- **Per-app rows** appear as soon as an app produces sound. The slider and mute button affect only that app.
- **Master** (Output section) scales all apps together on top of the device volume. Setting it below 100% causes DBoss to tap every playing app, not just those with individual adjustments.
- **Device volume** is the same value the keyboard volume keys change.

Volumes are saved per bundle ID and re-applied the next time an app starts playing.

## Project layout

```
Sources/DBoss/
  DBossApp.swift          app entry point and menu bar extra
  MixerModel.swift        @MainActor state, polling, reconciliation
  MixerView.swift         SwiftUI popover UI
  AppTapController.swift  one CoreAudio tap + aggregate device per app
  AppResolver.swift       maps helper processes back to their parent app
  CoreAudioHelpers.swift  thin CoreAudio wrappers
Resources/
  Info.plist              app bundle metadata
build.sh                  build + sign + dmg script
.github/workflows/
  release.yml             builds and publishes the DMG on version tags
```

## Limitations

- An app that routes audio to a non-default output device is redirected to the default output while its tap is active.
- When the master is below 100%, a newly started app may play at full volume for up to ~250 ms before its tap is created.
- Hardware volume (a headset wheel, a monitor's OSD) cannot be read or set by macOS software.
- Not notarized (no paid Apple Developer account), so first launch needs the manual "Open anyway" step described above.
