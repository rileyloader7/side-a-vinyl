import Foundation

struct SpotifyTrack: Equatable, Sendable {
    let id: String
    let title: String
    let artist: String
    let album: String
    let artworkURL: URL?
    var position: TimeInterval
    let duration: TimeInterval
    var isPlaying: Bool
}

/// Spotify's playhead can be sampled anywhere during a position request.
/// Assume its midpoint, then include local work after the reply (e.g. fetching
/// desktop artwork metadata). Asymmetric latency and stalls make this an
/// estimate, so never advance a sample by more than a quarter second.
struct PositionTiming: Sendable {
    let requested: TimeInterval
    let received: TimeInterval

    func estimate(_ track: SpotifyTrack, at now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> SpotifyTrack {
        guard track.isPlaying, requested <= received, received <= now else { return track }
        let age = (received - requested) / 2 + (now - received)
        var result = track
        result.position += min(0.25, age)
        if track.duration > 0 { result.position = min(result.position, track.duration) }
        return result
    }
}
