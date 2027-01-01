# AudioLane

AudioLane is a free Mac app from [Tsuga Digital](https://tsuga.digital). It lets you select the default microphone and speakers separately.

For example, you can listen through Bluetooth headphones and speak into your Mac’s microphone. When you turn off the headphones, AudioLane can switch to the Mac’s speakers.

<p align="center">
  <img src="docs/screenshots/cycle.png" width="334" alt="AudioLane highlights the MacBook Pro speakers as the next output. The headphones are the active input and output.">
</p>

*The screenshots show sample devices and settings.*

## Install the public beta

You need a Mac with Apple silicon and macOS 14 or later.

1. Quit AudioLane if it is open.
2. Use Safari to [download AudioLane 0.6.7 for Apple silicon](https://github.com/Tsuga-Digital/AudioLane/releases/download/v0.6.7/AudioLane-0.6.7-arm64.dmg).
3. Open the disk image (`.dmg`).
4. Drag **AudioLane** to **Applications**.
5. Eject the disk image.
6. Open **AudioLane** from **Applications**.
7. Click the headphones icon in the menu bar.

AudioLane opens in the menu bar. It does not open a separate window. If the app does not start, see [Troubleshooting](#troubleshooting).

[Release notes and checksums](https://github.com/Tsuga-Digital/AudioLane/releases/tag/v0.6.7) · [ZIP download](https://github.com/Tsuga-Digital/AudioLane/releases/download/v0.6.7/AudioLane-0.6.7-arm64-notarized.zip)

## Choose your devices

### Set the role of each device

If a device supports input and output, click its role beside its name in the menu bar. Select **Use Microphone Now** to switch to the microphone and keep the headphones available for playback.

For a Bluetooth headset, select **Output Only (Lock Hi-Fi)** to keep the microphone out of automatic switching and **Cycle**. If macOS still detects the microphone, it stays under **Input**. Click **Use Mic** to switch to it and save **Input & Output**. If macOS already uses the microphone, click **Include Mic** to save the same rule.

Connected devices stay in the menu even when marked **Ignored**. Click the device name under **Output** or **Input** to enable and use just that direction. Click **Ignored** to change the rule. Ignored devices stay out of automatic switching and **Cycle**.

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

Click the AudioLane icon in the menu bar. Use **Output** for playback and **Input** for the microphone. You can change each one separately.

Use the switch at the top right to turn automatic switching on or off for both input and output.

A checkmark shows the active device. Click a device name to select it. Move the pointer over **Cycle** to see the next device in blue. Click **Cycle** to switch to it.

With automatic switching on, AudioLane remembers your selection after a restart. To use the saved priorities again, click **Resume Auto**. AudioLane also uses the priorities again if the device disconnects.

### Set keyboard shortcuts

Version 0.6.7 uses **Control–Option–O** for output and **Control–Option–I** for input by default. It keeps your existing shortcuts.

1. Open **Settings → Shortcuts**.
2. Next to **Cycle output**, click the shortcut or **Record Shortcut**.
3. Press a key combination, for example **Control–Option–O**.
4. Next to **Cycle input**, click the shortcut or **Record Shortcut**.
5. Press a different key combination, for example **Control–Option–I**.
6. Select **Output** above the device list.
7. Select the devices to include in the output cycle.
8. Repeat steps 6 and 7 for **Input**.

The shortcuts work in other apps while AudioLane runs. Each key combination selects the next device in priority order. After the last device, the cycle starts again. By default, the cycle excludes virtual and aggregate devices.

<img src="docs/screenshots/shortcuts.png" width="680" alt="The Shortcuts tab shows two keyboard shortcuts and three selected output devices.">

## Follow changes in macOS

To keep an output selection that you make in Control Center or Sound settings, use these steps.

1. Open AudioLane in the menu bar.
2. Under **Device Rules**, turn on **Automatic Output**.
3. Turn on **Follow macOS Output** in the main menu.

This option is off by default. When it is on, AudioLane also follows changes that other apps make to the default output. Apps that select their own devices can bypass the macOS defaults.

To use the same output for system sounds, select **Keep macOS System Sounds on the allowed output device**.

## Control playback when the microphone is active

Use **When Mic Is in Use** in the menu bar to select an action. Adjust the volume and delay in **Settings → Media & Rules**.

| Action | Result |
| --- | --- |
| **Do Nothing** | AudioLane does not change the volume or playback. This is the default. |
| **Lower Volume** (previously **Duck Volume**) | AudioLane lowers the output to a percentage of its current volume. At 25%, a volume of 80% drops to 20%. Some devices do not support volume changes. |
| **Pause Music and Spotify** (direct download) | AudioLane pauses playback in Music and Spotify. macOS can ask for permission to control these apps. |

You can set the delay before AudioLane restores the volume or resumes playback after the microphone stops. If you adjust the volume yourself, AudioLane keeps your change.

If Bluetooth audio sounds muffled during a call, select the Mac microphone for input and the headphones for output. Check the input in the call app too. [Apple explains how the headset microphone affects Bluetooth sound quality.](https://support.apple.com/en-ca/102217)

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

If you received the app as an attachment, [download a fresh copy from GitHub](https://github.com/Tsuga-Digital/AudioLane/releases/download/v0.6.7/AudioLane-0.6.7-arm64.dmg) in Safari. Follow the installation steps above. Keep macOS security settings enabled.

Run these commands in Terminal. They show the macOS version and processor architecture, check the installed app and try to open it.

```sh
sw_vers -productVersion
uname -m
codesign --verify --deep --strict --verbose=2 /Applications/AudioLane.app
syspolicy_check distribution /Applications/AudioLane.app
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
