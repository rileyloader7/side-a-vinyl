import Foundation

/// Pure calculations only. Leave the listener's profile and timings untouched.
@main
struct LyricTimingChecks {
    static func main() {
        let standard = LyricTiming.Profile.standard.initialOffset
        let sonos = LyricTiming.Profile.sonos.initialOffset
        precondition(standard == 0 && sonos == 0.5)
        precondition(LyricTiming.adjusted(3.5, offset: standard, duration: 60) == 3.5)
        precondition(LyricTiming.adjusted(3.5, offset: sonos, duration: 60) == 4)
        precondition(LyricTiming.adjusted(3.5, offset: -0.5, duration: 60) == 3)
        precondition(LyricTiming.adjusted(0.25, offset: -1, duration: 60) == 0)
        precondition(LyricTiming.adjusted(59.9, offset: 1, duration: 60) == 60)
        for unknown in [0, -1, .nan, .infinity] as [TimeInterval] {
            precondition(LyricTiming.adjusted(59.5, offset: sonos, duration: unknown) == 60)
        }
        precondition(LyricTiming.adjusted(.nan, offset: sonos, duration: 60) == 0)
        precondition(LyricTiming.adjusted(12, offset: .nan, duration: 60) == 12)

        var offset = 0.0
        for _ in 0..<60 { offset = LyricTiming.snapped(offset + LyricTiming.step) }
        precondition(offset == 5)
        for _ in 0..<50 { offset = LyricTiming.snapped(offset - LyricTiming.step) }
        precondition(offset == 0)
        for _ in 0..<60 { offset = LyricTiming.snapped(offset - LyricTiming.step) }
        precondition(offset == -5)
        precondition(LyricTiming.snapped(0.54) == 0.5 && LyricTiming.snapped(-1.49) == -1.5)
        precondition(LyricTiming.summary(for: sonos).hasSuffix(" s earlier"))
        precondition(LyricTiming.summary(for: -sonos).hasSuffix(" s later"))
        precondition(LyricTiming.summary(for: -0.01) == LyricTiming.summary(for: 0))
        print("Passed lyric profile defaults, timing direction, nudge precision and playhead bounds.")
    }
}
