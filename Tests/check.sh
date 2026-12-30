#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
build=$(mktemp -d)
trap 'rm -f "$build/checks" "$build/playback" "$build/lookup" "$build/timing"; rmdir "$build"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library \
    "Side A/Player.swift" "Side A/PlaybackSync.swift" "Side A/SpotifyBridge.swift" "Side A/SpotifyTrack.swift" \
    "Side A/Tonearm.swift" "Side A/RecordStyle.swift" Tests/PlayerChecks.swift \
    -o "$build/checks"
"$build/checks"
# Exercise the same Player against a controllable bridge, with no Apple events.
xcrun swiftc -swift-version 5 -parse-as-library \
    "Side A/Player.swift" "Side A/PlaybackSync.swift" "Side A/SpotifyTrack.swift" \
    "Side A/RecordStyle.swift" Tests/PlaybackChecks.swift -o "$build/playback"
"$build/playback"
xcrun swiftc -swift-version 5 -parse-as-library \
    "Side A/SpotifyTrack.swift" "Side A/LyricsLookup.swift" "Side A/LyricSheet.swift" "Side A/LyricSequence.swift" \
    "Side A/LyricMotion.swift" Tests/LyricsLookupChecks.swift \
    -o "$build/lookup"
"$build/lookup"
xcrun swiftc -swift-version 5 -parse-as-library \
    "Side A/LyricTiming.swift" Tests/LyricTimingChecks.swift -o "$build/timing"
"$build/timing"
