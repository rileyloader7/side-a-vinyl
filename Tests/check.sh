#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
build=$(mktemp -d)
trap 'rm -f "$build/checks"; rmdir "$build"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library \
    "Side A/Player.swift" "Side A/SpotifyBridge.swift" "Side A/SpotifyTrack.swift" \
    "Side A/Tonearm.swift" "Side A/RecordStyle.swift" Tests/PlayerChecks.swift \
    -o "$build/checks"
"$build/checks"
