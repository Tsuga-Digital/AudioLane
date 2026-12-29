# AudioLane

AudioLane is a free Mac menu bar app by [Tsuga Digital](https://tsuga.digital). Use your Bluetooth headphones for sound and your Mac’s microphone for calls. When you turn off the headphones, AudioLane switches to the next available output.

<p align="center">
  <img src="docs/screenshots/menu.png" width="360" alt="AudioLane menu with EDIFIER headphones selected for output and the MacBook Pro microphone selected for input">
</p>

*Examples use sample devices and settings.*

## Install the public beta

[Download AudioLane 0.6.1 for Apple silicon](https://github.com/Tsuga-Digital/AudioLane/releases/download/v0.6.1/AudioLane-0.6.1-arm64.dmg) · [Release notes and checksums](https://github.com/Tsuga-Digital/AudioLane/releases/tag/v0.6.1)

You need a Mac with Apple silicon and macOS 14 or later.

1. Quit any running copy. Open the DMG and drag AudioLane to Applications.
2. Eject the disk image. Open AudioLane from Applications and look for the headphones in the menu bar.
3. Open **Settings → Devices**. Set your headphones to **Out Only**. Set your microphone to **In Only**.

AudioLane manages the Mac’s default devices. Apps that select their own hardware can bypass those defaults. If you see an opening error, see [Troubleshooting](#troubleshooting).

## Choose your devices

In **Settings → Devices**, select a role for each device. Choose **Both** to use its microphone and speakers. Choose **Ignored** to exclude it from automatic selection.

Set a priority from 0 to 100 for each input and output. A higher number gives the device priority over other available devices. It does not change the volume.

In this example, the headphones have an output priority of 80. The MacBook Pro speakers have a priority of 50. AudioLane uses the headphones when both are available.

<img src="docs/screenshots/devices.png" width="680" alt="Devices settings showing separate input and output priorities for headphones, a MacBook Pro and a USB audio interface">

Some Bluetooth headsets appear in macOS as separate input and output devices. AudioLane groups them by Bluetooth address. By default, it ignores the separate headset microphone to keep playback quality high. Select **Both** to enable the microphone.

## Switch devices

Click the current **Output** or **Input** in the menu bar to select another device. Click the circular arrows to cycle through devices in priority order. Hover over the arrows to see which device comes next.

In **Settings → Shortcuts**, select **Record Shortcut** for each direction. For example, use **Control–Option–O** for output and **Control–Option–I** for input.

Select **Output** or **Input** above the device list. Check the devices you want to cycle through. Virtual and aggregate devices start unchecked.

<img src="docs/screenshots/shortcuts.png" width="680" alt="Shortcuts settings with separate keys for input and output and three devices selected for output switching">

When the guard is on, your selection stays active until you disconnect the device, quit AudioLane or select **Resume Auto**. Switching the output leaves the input unchanged.

## Follow changes in macOS

To keep a selection you make in Control Center, turn on **Settings → Media & Rules → Follow macOS output changes**. This setting also follows changes made by other apps. It is off by default.

In **Media & Rules**, you can also route system sounds to your selected output. When the microphone is active, AudioLane can lower the volume or pause Spotify and Apple Music. These actions are optional. Some devices do not support software volume changes. On some devices that support both input and output, playback can trigger the microphone activity indicator.

## Change the icon

Open **Settings → Appearance** and select a color. The menu bar uses your selected icon. Finder always uses Titanium. Select **Restore Titanium** to return to the default.

<img src="docs/screenshots/appearance.png" width="680" alt="Appearance settings showing nine WaveLock icon colors with Titanium selected">

## Privacy and troubleshooting

AudioLane stores device names, identifiers and routing preferences in `~/Library/Application Support/AudioLane/config.json`. Keyboard shortcuts and icon choices are stored in macOS user defaults. Activity entries are kept in memory. The app does not record audio samples, send telemetry or require an account. Optional media controls use Apple Events and may prompt for Automation access. External links open in your browser.

If settings cannot be decoded, AudioLane saves the original beside config.json under a recovery filename and pauses the guard. If the file cannot be read or backed up, saving is blocked for that session.

## Troubleshooting

If the installed app fails to launch, include the macOS version, Mac chip, AudioLane version and exact error in a [bug report](https://github.com/Tsuga-Digital/AudioLane/issues). These commands check the installed copy and attempt to open it.

```sh
sw_vers -productVersion
uname -m
codesign --verify --deep --strict --verbose=2 /Applications/AudioLane.app
spctl --assess --type execute --verbose=4 /Applications/AudioLane.app
open /Applications/AudioLane.app
```

Remove identifying details from diagnostic output. Never post your config file or signing credentials.

## Build and test

Use macOS 14+ with Xcode and Swift 5.9 or newer. The build script creates a locally signed app without a Developer ID. Quit the installed copy before launching a development build.

```bash
./scripts/test-routing.sh
./scripts/test-icons.sh
./scripts/build-app.sh
open dist/AudioLane.app
```

## Signing & Notarization
With `CODESIGN_IDENTITY` and `NOTARY_PROFILE` exported, run the following commands.

```bash
USE_SWIFTC=1 ./scripts/sign-and-notarize.sh
./scripts/test-icons.sh dist/AudioLane.app/Contents/Resources
./scripts/package-dmg.sh
```

Share the versioned DMG in `dist`. Open it, drag AudioLane to Applications, then open AudioLane from Applications. Look for the icon in the menu bar. The intermediate `AudioLane-notary.zip` is for submission to Apple.

## Structure
- `Package.swift` — SwiftPM manifest (macOS 14+, zero external dependencies)
- `Sources/AudioLane/` — SwiftUI menu bar app + CoreAudio HAL routing engine
- `Info.plist` — Bundle metadata (`digital.tsuga.audiolane`, `LSUIElement = true`)
- `AudioLane.entitlements` — Hardened runtime entitlements for audio input & Apple Events
- `scripts/build-app.sh` — Builds release binary and packages `dist/AudioLane.app`
- `scripts/sign-and-notarize.sh` — Developer ID signing, notarization, and Gatekeeper verification


## Contributing

Run both test scripts and build the app before submitting a focused pull request. Include expected and actual behavior, macOS version and the device types you tested. Keep private device identifiers out of fixtures. The routing tests use simulated hardware and temporarily register shortcuts inside the test process.

[Support AudioLane](https://buy.stripe.com/3cI5kF9QE07991q8UW0ZW0f) with an optional one-time contribution through Stripe. All features are free.
