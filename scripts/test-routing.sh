#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

swiftc -parse-as-library Sources/AudioLane/{Models,RoutingPolicy}.swift Tests/PolicySmokeTest.swift -o "$scratch/policy"
"$scratch/policy"

swiftc -parse-as-library Sources/AudioLane/{Models,MediaController}.swift Tests/VolumeSmokeTest.swift -o "$scratch/volume"
"$scratch/volume"

swiftc -parse-as-library Sources/AudioLane/{Models,RouteShortcuts}.swift Tests/ShortcutSmokeTest.swift -o "$scratch/shortcut"
"$scratch/shortcut"

swiftc -parse-as-library Sources/AudioLane/{Models,RoutingPolicy,RoutingEngine,MediaController}.swift Tests/OutputFollowSmokeTest.swift -o "$scratch/follow"
"$scratch/follow"

swiftc -parse-as-library Sources/AudioLane/{Models,ProfileStore}.swift Tests/ProfileStoreSmokeTest.swift -o "$scratch/storage"
"$scratch/storage"

swiftc -D APP_STORE -parse-as-library Sources/AudioLane/Models.swift Tests/StoreMediaSmokeTest.swift -o "$scratch/store-media"
"$scratch/store-media"

swiftc -D APP_STORE -parse-as-library Sources/AudioLane/{Models,RoutingPolicy,RoutingEngine,MediaController}.swift Tests/OutputFollowSmokeTest.swift -o "$scratch/store-routing"
"$scratch/store-routing"
