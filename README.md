# AudioLane

AudioLane is a free Mac app from [Tsuga Digital](https://tsuga.digital). It lets you select the default microphone and speakers separately.

For example, you can listen through Bluetooth headphones and speak into your Mac’s microphone. When you turn off the headphones, AudioLane can switch to the Mac’s speakers.

<p align="center">
  <img src="docs/screenshots/menu.png" width="360" alt="AudioLane uses EDIFIER headphones for output and the MacBook Pro microphone for input.">
</p>

*The screenshots show sample devices and settings.*

## Install the public beta

You need a Mac with Apple silicon and macOS 14 or later.

1. Quit AudioLane if it is open.
2. [Download AudioLane 0.6.1 for Apple silicon](https://github.com/Tsuga-Digital/AudioLane/releases/download/v0.6.1/AudioLane-0.6.1-arm64.dmg).
3. Open the disk image (`.dmg`).
4. Drag **AudioLane** to **Applications**.
5. Eject the disk image.
6. Open **AudioLane** from **Applications**.
7. Click the headphones icon in the menu bar.

AudioLane opens in the menu bar. It does not open a separate window. If the app does not start, see [Troubleshooting](#troubleshooting).

[Release notes and checksums](https://github.com/Tsuga-Digital/AudioLane/releases/tag/v0.6.1)

## Choose your devices

### Set the role of each device

Open **Settings → Devices**. Select a role for each device. AudioLane shows only the roles that the device supports.

| Role | How AudioLane uses the device |
| --- | --- |
| **Out Only** | Use the device for playback. |
| **In Only** | Use the device as a microphone. |
| **Both** | Use the device for input and output. |
| **Ignored** | Exclude the device from automatic selection. |

Some Bluetooth headsets have separate entries in macOS for the microphone and headphones. AudioLane combines these entries when their Bluetooth addresses match.

By default, AudioLane ignores a new headset’s separate microphone to preserve playback quality. To use the headset microphone and headphones together, select **Both**.

### Set the priorities

Set **Input priority** and **Output priority** separately. Use a number from 0 to 100. AudioLane selects the available device with the highest priority for each role. Priority does not change the volume.

In this example, the headphones have an output priority of 80. The speakers have an output priority of 50. AudioLane selects the headphones when both devices are available.

<img src="docs/screenshots/devices.png" width="680" alt="The headphones have output priority 80. The MacBook Pro speakers have output priority 50.">

## Switch devices

Click the AudioLane icon in the menu bar. Use the **Output** row for playback or the **Input** row for the microphone.

| Task | Action |
| --- | --- |
| Select a device | Click the current device name and select another device. |
| Identify the next device | Move the pointer over the circular arrows. |
| Switch to the next device | Click the circular arrows. |
| Use the saved priorities again | Click **Resume Auto** in the applicable row. |

When the guard is on, AudioLane keeps your selection until you disconnect the device, quit AudioLane or select **Resume Auto**. A change to the output does not change the input.

### Set keyboard shortcuts

1. Open **Settings → Shortcuts**.
2. Next to **Cycle output**, click **Record Shortcut**.
3. Press a key combination, for example **Control–Option–O**.
4. Next to **Cycle input**, click **Record Shortcut**.
5. Press a different key combination, for example **Control–Option–I**.
6. Select **Output** above the device list.
7. Select the devices to include in the output cycle.
8. Repeat steps 6 and 7 for **Input**.

The shortcuts work in other apps while AudioLane runs. Each key combination selects the next device in priority order. After the last device, the cycle starts again. By default, the cycle excludes virtual and aggregate devices.

<img src="docs/screenshots/shortcuts.png" width="680" alt="The Shortcuts tab shows two keyboard shortcuts and three selected output devices.">

## Follow changes in macOS

To keep an output selection that you make in Control Center or Sound settings, use these steps.

1. Open **Settings → Media & Rules**.
2. Turn on **Guard Output (headphones/speakers) automatically**.
3. Turn on **Follow macOS output changes**.

This option is off by default. When it is on, AudioLane also follows changes that other apps make to the default output. Apps that select their own devices can bypass the macOS defaults.

To use the same output for system sounds, select **Keep macOS System Sounds on the allowed output device**.

## Control playback when the microphone is active

Open **Settings → Media & Rules**. Under **When any microphone becomes active**, select an action.

| Action | Result |
| --- | --- |
| **Do Nothing** | Playback continues at the same volume. This is the default. |
| **Duck Volume** | AudioLane reduces the volume. Some devices do not support this function. |
| **Pause Spotify / Music** | AudioLane pauses playback in Spotify or Apple Music. macOS can ask for permission to control these apps. |

Use **Resume / restore delay** to set the time before AudioLane restores the volume or resumes playback.

Some devices use the same audio connection for input and output. On these devices, playback can activate the microphone indicator.

## Change the icon

1. Open **Settings → Appearance**.
2. Select a color for the menu bar icon.

To use the default icon again, click **Restore Titanium**. Finder always shows the Titanium icon.

<img src="docs/screenshots/appearance.png" width="680" alt="The Appearance tab shows nine icon colors. Titanium is selected.">

## Privacy

AudioLane does not record audio or send usage data. You do not need an account. External links open in your browser.

| Data | Storage location |
| --- | --- |
| Device names, identifiers, roles and priorities | `~/Library/Application Support/AudioLane/config.json` |
| Keyboard shortcuts and icon color | macOS user defaults |
| Activity log | Memory only, until you clear the log or quit AudioLane |

## Troubleshooting

### AudioLane does not open

Run these commands in Terminal. They show the macOS version and processor architecture, check the installed app and try to open it.

```sh
sw_vers -productVersion
uname -m
codesign --verify --deep --strict --verbose=2 /Applications/AudioLane.app
spctl --assess --type execute --verbose=4 /Applications/AudioLane.app
open /Applications/AudioLane.app
```

If the problem continues, [report the problem on GitHub](https://github.com/Tsuga-Digital/AudioLane/issues). Include the macOS version, Mac chip, AudioLane version and exact error message.

Remove personal information from the command output. Do not post your settings file, device identifiers or signing credentials.

### AudioLane cannot load your settings

If the file format is invalid, AudioLane saves the original file under a recovery name in the same folder. It pauses automatic device selection. Check your device roles and priorities before you turn the guard on again.

If AudioLane cannot read the file or make a backup, it disables saving for that session. Check the folder permissions. Then restart AudioLane.

## Build and test

Use macOS 14 or later with Xcode and Swift 5.9 or later. Run the commands from the project folder.

1. Quit the installed copy of AudioLane. The development build uses the same settings.
2. Run the tests and build the app.

   ```bash
   ./scripts/test-routing.sh
   ./scripts/test-icons.sh
   ./scripts/build-app.sh
   ```

3. Open the development build.

   ```bash
   open dist/AudioLane.app
   ```

If you do not set `CODESIGN_IDENTITY`, the build script signs the app for local tests only.

## Sign and notarize a release

1. Set and export `CODESIGN_IDENTITY` with your Developer ID Application identity.
2. Set and export `NOTARY_PROFILE` with the name of your saved Apple notarization profile.
3. Run these commands.

   ```bash
   USE_SWIFTC=1 ./scripts/sign-and-notarize.sh
   ./scripts/test-icons.sh dist/AudioLane.app/Contents/Resources
   ./scripts/package-dmg.sh
   ```

4. Distribute the versioned `.dmg` file in `dist`.

The signing script uses `AudioLane-notary.zip` to submit the app to Apple. Do not distribute this ZIP file.

## Project files

| File or folder | Purpose |
| --- | --- |
| `Package.swift` | Defines the Swift package. The package has no external dependencies. |
| `Sources/AudioLane/` | Contains the SwiftUI interface and Core Audio routing code. |
| `Info.plist` | Defines the app identifier, version and menu bar settings. |
| `AudioLane.entitlements` | Specifies permissions for audio input and Apple Events. |
| `scripts/build-app.sh` | Builds the app and puts it in `dist`. |
| `scripts/sign-and-notarize.sh` | Signs the app and submits it to Apple if you set `NOTARY_PROFILE`. |
| `scripts/package-dmg.sh` | Creates, signs and notarizes the disk image. |

## Contribute

Read the [contribution guide](CONTRIBUTING.md). Run both test scripts and build the app before you submit a pull request. Include the expected result, actual result, macOS version and device types.

The routing tests simulate audio devices. The shortcut test registers temporary keyboard shortcuts. Use sample device identifiers in tests.

## Support AudioLane

All features are free. You can [make a one-time contribution through Stripe](https://buy.stripe.com/3cI5kF9QE07991q8UW0ZW0f).

## License

The source code is available under the [MIT License](LICENSE). Tsuga Digital reserves the branding and WaveLock artwork. See [Branding and artwork](BRANDING.md) for details.
