# Contributing to AudioLane

Use the [issue tracker](https://github.com/Tsuga-Digital/AudioLane/issues) to report problems or propose features. Search for an existing report first. For a launch problem, include the exact error, the version of macOS and AudioLane, the chip, and whether you launched the installed copy. For routing issues, include the connection order, device types, roles and priority values.

Do not post device identifiers, profile files, personal paths or credentials. Report security issues privately to Tsuga Digital via https://tsuga.digital/contact.

## Local checks

Use a Mac with Xcode installed. Quit other running copies before starting a local build. Development builds use the same preference location as the installed app and can change default audio devices.

```sh
./scripts/test-routing.sh
./scripts/test-icons.sh
./scripts/build-app.sh
codesign --verify --deep --strict --verbose=2 dist/AudioLane.app
```

The shortcut test needs a logged-in desktop session and free test key combinations. None of the tests should change your default devices. Include a regression test for a routing change. Describe any hardware tests you ran and leave unrelated changes out of the pull request.

## Release checks

For a release, use the signing steps in the README. Download the signed DMG onto a second Mac and test the copy installed in Applications. Check the oldest supported macOS version and the latest available version. Test Bluetooth reconnects, changing both shortcuts, switching outputs while ducked, sleep and wake, and denying Automation access. Verify the published SHA-256 checksum before distributing the link.
