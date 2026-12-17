# DBoss

A macOS menu bar app for per-application volume control. Adjust the volume of each app independently, set a master level on top of the device volume, and mute any app — all from a single popover.

## How it works

macOS has no public per-process volume API. DBoss uses **CoreAudio process taps** (`CATapDescription`, available since macOS 14.2): when an app's volume is below 100%, DBoss taps its audio stream, silences the app's direct output, and replays the stream at the chosen level through the same output device. At 100% the tap is removed and the app's audio is left completely untouched.

Failure is safe: if DBoss quits or crashes, the tap is released and every app's audio goes straight back to your speakers.

## Requirements

- macOS 14.2 or later (macOS 15/26 recommended)
- Xcode with the macOS SDK and an Apple Development signing identity
- Audio capture permission granted when macOS prompts for it on first launch

## Build

```zsh
./build.sh          # produces build/DBoss.app
./build.sh install  # also copies to ~/Applications/DBoss.app
```

The script signs the app with your Apple Development certificate so the audio-capture permission survives rebuilds without re-prompting.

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
build.sh                  build + sign script
```

## Limitations

- An app that routes audio to a non-default output device is redirected to the default output while its tap is active.
- When the master is below 100%, a newly started app may play at full volume for up to ~250 ms before its tap is created.
- Hardware volume (a headset wheel, a monitor's OSD) cannot be read or set by macOS software.
- Not distributed or notarized — personal use only.
