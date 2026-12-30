import SwiftUI

/// Positive offsets advance the lyric clock. The Spotify playhead stays unchanged.
struct LyricTiming: DynamicProperty {
    enum Profile: String, CaseIterable {
        case standard = "Standard"
        case sonos = "Sonos"

        var initialOffset: TimeInterval { self == .sonos ? 0.5 : 0 }
    }

    static let range: ClosedRange<TimeInterval> = -5...5
    static let step: TimeInterval = 0.1

    @AppStorage("lyricTiming.profile") var profile: Profile = .standard
    @AppStorage("lyricTiming.standard") private var standard = Profile.standard.initialOffset
    @AppStorage("lyricTiming.sonos") private var sonos = Profile.sonos.initialOffset

    var offset: TimeInterval {
        get { Self.snapped(profile == .sonos ? sonos : standard) }
        nonmutating set {
            let value = Self.snapped(newValue)
            if profile == .sonos { sonos = value }
            else { standard = value }
        }
    }

    var summary: String { Self.summary(for: offset) }

    func earlier() { offset += Self.step }
    func later() { offset -= Self.step }
    func reset() { offset = 0 }

    /// Store exact tenths so a series of nudges back to zero leaves no residual delay.
    static func snapped(_ value: TimeInterval) -> TimeInterval {
        guard value.isFinite else { return 0 }
        return (min(range.upperBound, max(range.lowerBound, value)) * 10).rounded() / 10
    }

    static func summary(for value: TimeInterval) -> String {
        let seconds = snapped(value)
        let amount = abs(seconds).formatted(.number.precision(.fractionLength(1)))
        if seconds == 0 { return "\(amount) s" }
        return "\(amount) s \(seconds > 0 ? "earlier" : "later")"
    }

    static func adjusted(_ elapsed: TimeInterval, offset: TimeInterval, duration: TimeInterval) -> TimeInterval {
        guard elapsed.isFinite else { return 0 }
        let shifted = elapsed + (offset.isFinite ? offset : 0)
        let end = duration.isFinite && duration > 0 ? duration : .greatestFiniteMagnitude
        return min(end, max(0, shifted))
    }
}
