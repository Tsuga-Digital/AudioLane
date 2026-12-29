# AudioLane

A free Mac menu bar app by [Tsuga Digital](https://tsuga.digital). Listen through Bluetooth headphones while using your laptop microphone. When the headphones disconnect, AudioLane chooses the next available output by priority.

## Install the public beta

[Download AudioLane 0.6.1 for Apple silicon](https://github.com/Tsuga-Digital/AudioLane/releases/download/v0.6.1/AudioLane-0.6.1-arm64.dmg) · [Release notes and checksums](https://github.com/Tsuga-Digital/AudioLane/releases/tag/v0.6.1)

Requires an Apple silicon Mac running macOS 14 or later. This release has no Intel or iOS binary.

1. Quit any running copy. Open the DMG and drag AudioLane to Applications.
2. Eject the disk image. Open AudioLane from Applications and look for the headphones in the menu bar.
3. Open Settings → Devices. Assign roles before adjusting priorities. Use Output Only for headphones and Input Only for your preferred mic.

AudioLane manages the Mac’s default devices. Apps that select their own hardware can bypass those defaults. If you see an opening error, see [Troubleshooting](#troubleshooting).

## Device roles

New split Bluetooth microphone endpoints start ignored, even if the microphone connects before playback. To use one, select Input Only or Both. Using a Bluetooth headset mic may reduce playback quality. Existing saved choices are preserved.

Media & Rules also lets you align system sounds with the output and optionally lower volume or pause Spotify and Apple Music during microphone activity. These actions are off by default. Some devices do not support software volume changes. AudioLane uses device activity as a signal, which may include playback on some duplex devices.

## Automatic output and manual changes

In Devices, set separate input and output priorities from 0 to 100. Higher ranks win for each direction. If headphones ranked 80 disconnect, speakers ranked 50 can take over. Set a virtual device to Ignore if you never want automatic routing to choose it.

In Media & Rules, enable Follow macOS output changes to keep eligible choices made through Control Center, Sound settings or other apps. This option starts off. With Output Guard on and the connected outputs unchanged, a new default holds until Resume Auto, disconnect or quit. Connecting and disconnecting devices still uses the normal routing rules.

## Quick switching

Open AudioLane in the menu bar. Click the current Output or Input name to choose a device, or use the circular arrows to cycle in one click. Hover over the arrows to see the next device. Choose Resume Auto separately for each direction.

Under Settings → Shortcuts, record independent global keys for output and input, such as Control–Option–O and Control–Option–I. Choose the Output or Input segment to set each cycle list. A device can be included in one list and excluded from the other. Virtual and aggregate devices start unchecked. Only connected devices allowed by their role appear.

Each press advances in descending priority order and wraps to the first device. With guarding on, a selection holds until Resume Auto, disconnect or quit. Cycling one direction leaves the other direction and all saved priorities unchanged.

## Icon colors

Choose one of nine WaveLock colors in Settings → Appearance. Titanium is the default and the Finder icon. The menu bar keeps the selected icon while the microphone is active. Open the menu to check microphone activity.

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
