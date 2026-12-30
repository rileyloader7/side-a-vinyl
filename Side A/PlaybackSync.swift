import Foundation

/// Spotify may acknowledge a command while another device still reports the
/// preceding state. Keep the local choice through short gaps and old replies.
/// An actual track change, including a skip, always wins immediately.
struct PlaybackSync {
    private struct Intent {
        let id: String
        let playing: Bool
        let until: TimeInterval
    }
    private var intent: Intent?
    private var oppositeSince: TimeInterval?
    private var missingSince: TimeInterval?

    mutating func acknowledged(_ track: SpotifyTrack, at time: TimeInterval) {
        intent = Intent(id: track.id, playing: track.isPlaying, until: time + 2.0)
        oppositeSince = nil
        missingSince = nil
    }

    mutating func accept(current: SpotifyTrack?, report: SpotifyTrack?, at time: TimeInterval) -> Bool {
        guard let current, current.id != "preview" else {
            self = PlaybackSync()
            return true
        }
        let protecting = intent.map {
            $0.id == current.id && $0.playing == current.isPlaying && time < $0.until
        } ?? false
        if !protecting { intent = nil }

        guard let report else {
            oppositeSince = nil
            let first = missingSince ?? time
            missingSince = first
            return !protecting && time - first >= 1.25
        }
        missingSince = nil
        if current.id != report.id {
            self = PlaybackSync()
            return true
        }
        if current.isPlaying == report.isPlaying {
            // One matching poll doesn't rule out an older reply arriving next.
            oppositeSince = nil
            return true
        }
        let first = oppositeSince ?? time
        oppositeSince = first
        guard !protecting, time - first >= 0.25 else { return false }
        oppositeSince = nil
        return true
    }
}
