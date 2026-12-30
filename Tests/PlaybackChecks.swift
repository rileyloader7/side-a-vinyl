import Foundation

// Linked in place of the desktop bridge. Each reply waits for the test, so
// a tap can land precisely while a read or a command is in flight.
enum SpotifyState: Equatable {
    case notRunning, idle, denied, unavailable
    case track(SpotifyTrack)
}

@MainActor
struct SpotifyBridge {
    static var poll: CheckedContinuation<SpotifyState, Never>?
    static var command: CheckedContinuation<Void, Error>?
    static var sent = [Bool]()

    func read() async -> SpotifyState {
        precondition(Self.poll == nil)
        return await withCheckedContinuation { Self.poll = $0 }
    }

    static func reply(_ state: SpotifyState) {
        let waiting = poll!
        poll = nil
        waiting.resume(returning: state)
    }

    func setPlaying(_ target: Bool) async throws {
        precondition(Self.command == nil, "Concurrent playback commands")
        Self.sent.append(target)
        defer { Self.command = nil }
        try await withCheckedThrowingContinuation { Self.command = $0 }
    }
}

@main @MainActor
struct PlaybackChecks {
    static func song(_ playing: Bool, id: String = "fixture", position: Double = 10) -> SpotifyTrack {
        SpotifyTrack(id: id, title: "Test", artist: "Artist", album: "Album",
                     artworkURL: nil, position: position, duration: 180, isPlaying: playing)
    }

    static func checkReports() {
        for target in [true, false] {
            let current = song(target), old = song(!target)
            var sync = PlaybackSync()
            sync.acknowledged(current, at: 0)
            // A correct report can be followed by another stale one.
            precondition(!sync.accept(current: current, report: old, at: 0.1))
            precondition(sync.accept(current: current, report: current, at: 0.3))
            precondition(!sync.accept(current: current, report: nil, at: 0.5))
            precondition(!sync.accept(current: current, report: old, at: 0.8))
            precondition(!sync.accept(current: current, report: old, at: 1.9))
            precondition(sync.accept(current: current, report: old, at: 2.2))

            // Outside the command window, brief gaps and isolated flips
            // still shouldn't park the arm. Sustained silence should.
            precondition(!sync.accept(current: old, report: current, at: 3))
            precondition(sync.accept(current: old, report: old, at: 3.4))
            precondition(!sync.accept(current: old, report: nil, at: 4))
            precondition(sync.accept(current: old, report: old, at: 4.5))
            precondition(!sync.accept(current: old, report: nil, at: 5.5))
            precondition(sync.accept(current: old, report: nil, at: 7))

            sync.acknowledged(current, at: 8)
            precondition(sync.accept(current: current, report: song(!target, id: "next"), at: 8.1))
        }
    }

    static func until(_ condition: () -> Bool, line: UInt = #line) async throws {
        let limit = ContinuousClock.now + .seconds(4)
        while !condition() {
            precondition(ContinuousClock.now < limit, "Timed out at line \(line)")
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    static func main() async throws {
        checkReports()
        let player = Player()
        let key = player.refreshKey
        var finished = false
        Task { await player.observePlayback(); finished = true }
        try await until { SpotifyBridge.poll != nil }
        SpotifyBridge.reply(.track(song(false)))
        try await until { player.activeSong && SpotifyBridge.poll != nil }

        player.setPlaying(true)
        precondition(player.playing && player.commanding)
        try await until { SpotifyBridge.command != nil }
        player.setPlaying(false)
        player.setPlaying(true)
        player.setPlaying(false)
        precondition(!player.playing && player.canControl)
        SpotifyBridge.command!.resume()
        try await until { SpotifyBridge.sent.count == 2 }
        precondition(SpotifyBridge.sent == [true, false] && !player.playing)
        SpotifyBridge.command!.resume()
        try await until { !player.commanding }
        precondition(player.refreshKey != key && !player.playing)

        // A read started before those taps cannot replace the current song.
        SpotifyBridge.reply(.track(song(true, id: "stale")))
        try await until { finished }
        precondition(player.track?.id == "fixture")
        let observer = Task { await player.observePlayback() }
        for report in [SpotifyState.track(song(true)), .idle, .unavailable, .track(song(false, position: 77))] {
            try await until { SpotifyBridge.poll != nil }
            precondition(player.activeSong && !player.playing)
            SpotifyBridge.reply(report)
        }
        try await until { player.track == song(false, position: 77) }
        // A small paused correction is authoritative even inside the usual
        // playing-clock jitter tolerance.
        try await until { SpotifyBridge.poll != nil }
        SpotifyBridge.reply(.track(song(false, position: 77.13)))
        try await until { player.track == song(false, position: 77.13) }
        observer.cancel()
        if SpotifyBridge.poll != nil { SpotifyBridge.reply(.idle) }
        await observer.value

        // Two taps in the same turn cancel out before a command is sent.
        player.setPlaying(true)
        player.setPlaying(false)
        try await until { !player.commanding }
        precondition(!player.playing && SpotifyBridge.sent == [true, false])

        // A failed command rolls back, and the next tap can retry.
        player.setPlaying(true)
        try await until { SpotifyBridge.command != nil }
        SpotifyBridge.command!.resume(throwing: URLError(.timedOut))
        try await until { !player.commanding }
        precondition(!player.playing && player.message != nil)
        player.setPlaying(true)
        try await until { SpotifyBridge.command != nil }
        SpotifyBridge.command!.resume()
        try await until { !player.commanding }
        precondition(player.playing && SpotifyBridge.sent == [true, false, true, true])
        print("Passed rapid taps, delayed polls, transient gaps, rollback and retry checks.")
    }
}
