#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
contents="$scratch/IconTest.app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
cp "${1:-Resources/Icons}"/*.icns "$contents/Resources/"
swiftc -parse-as-library Sources/AudioLane/WaveLock.swift Tests/IconSmokeTest.swift -o "$contents/MacOS/IconTest"
"$contents/MacOS/IconTest"
