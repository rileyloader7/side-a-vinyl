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
