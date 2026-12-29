#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${CODESIGN_IDENTITY:?Set CODESIGN_IDENTITY}"
: "${NOTARY_PROFILE:?Set NOTARY_PROFILE}"

app=dist/AudioLane.app
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
arch=$(lipo -archs "$app/Contents/MacOS/AudioLane" | tr ' ' '-')
name="AudioLane-$version-$arch"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
image="$scratch/$name.dmg"

codesign --verify --deep --strict "$app"
xcrun stapler validate "$app"
mkdir "$scratch/stage"
ditto "$app" "$scratch/stage/AudioLane.app"
ln -s /Applications "$scratch/stage/Applications"
hdiutil create -volname AudioLane -srcfolder "$scratch/stage" -format UDZO -fs HFS+ "$image"

codesign --sign "$CODESIGN_IDENTITY" --timestamp --identifier digital.tsuga.audiolane.dmg "$image"
xcrun notarytool submit "$image" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$image"
xcrun stapler validate "$image"
codesign --verify --verbose=2 "$image"
spctl --assess --type open --context context:primary-signature --verbose=4 "$image"

mv "$image" "dist/$name.dmg"
echo "Ready to share: dist/$name.dmg"
