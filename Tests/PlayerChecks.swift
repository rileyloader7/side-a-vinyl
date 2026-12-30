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

        let timing = PositionTiming(requested: 10, received: 10.2)
        let received = timing.estimate(song, at: 10.2)
        precondition(abs(received.position - 170.1) < 1e-8)
        // The local clock should include the correction just once.
        precondition(abs(received.elapsed(since: now, at: now.addingTimeInterval(1)) - 171.1) < 1e-8)
        precondition(abs(timing.estimate(song, at: 10.24).position - 170.14) < 1e-8)
        precondition(PositionTiming(requested: 0, received: 10).estimate(song, at: 10).position == 170.25)
        precondition(timing.estimate(song, at: 20).position == 170.25)
        precondition(timing.estimate(song, at: 9) == song)
        var ending = song
        ending.position = 179.95
        precondition(timing.estimate(ending, at: 10.2).position == 180)
        ending.isPlaying = false
        precondition(timing.estimate(ending, at: 10.2) == ending)
        print("Passed tonearm, speed, tap tempo, clock, position timing and playback checks.")
    }
}
