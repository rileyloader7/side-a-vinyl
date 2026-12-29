import Foundation

/// Run with Tests/check.sh from the project root. These checks do not
/// connect to Spotify or read any account information.
@main
struct PlayerChecks {
    @MainActor
    static func main() {
        let parked = CGPoint(x: 896, y: 725)
        let dropped = CGPoint(x: 672, y: 659)
        precondition(Tonearm.hit(parked, angle: Tonearm.rest, tolerance: 45))
        precondition(!Tonearm.hit(Tonearm.record, angle: Tonearm.rest, tolerance: 70))
        precondition(!Tonearm.overRecord(Tonearm.rest))
        let start = Tonearm.drag(from: parked, to: dropped, angle: Tonearm.rest)
        precondition(Tonearm.overRecord(start))
        precondition(!Tonearm.overRecord(Tonearm.drag(from: dropped, to: parked, angle: start)))
        for percent in 0...100 {
            precondition(Tonearm.overRecord(Tonearm.playbackAngle(Double(percent)/100)))
        }

        precondition(RecordSpeed.rpm(duration: 180, tempo: nil) == 4)
        precondition(RecordSpeed.rpm(duration: 20, tempo: nil) == 5)
        precondition(RecordSpeed.rpm(duration: 1800, tempo: nil) == 2)
        var taps = BeatCounter()
        for beat in 0...2 { precondition(taps.add(Double(beat)/2) == nil) }
        let bpm = taps.add(1.5)
        precondition(bpm == 120)
        precondition(RecordSpeed.rpm(duration: 180, tempo: bpm) == 3.75)
        precondition(taps.add(10) == nil && taps.count == 1)

        let transport = Player()
        precondition(transport.preview && !transport.playing)
        transport.setPlaying(true)
        precondition(transport.playing)
        transport.setPlaying(false)
        let now = transport.sample
        let later = now.addingTimeInterval(20)
        precondition(transport.track?.elapsed(since: now, at: later) == transport.track?.position)
        let song = SpotifyTrack(id: "spotify:track:sample", title: "Song", artist: "Artist",
            album: "Album", artworkURL: nil, position: 170, duration: 180, isPlaying: true)
        precondition(song.spotifyID == "sample" && song.elapsed(since: now, at: later) == 180)
        print("Passed tonearm, speed, tap tempo, clock and playback checks.")
    }
}
