import Foundation

/// Offline fixtures only. No account, tokens or external service required.
@main
struct LyricsLookupChecks {
    static func main() async throws {
        try sequenceChecks()
        try motionChecks()
        let song = SpotifyTrack(id: "spotify:track:fixture", title: "Sample + Test (feat. Guest)",
                                artist: "Årtist, Guest", album: "Fixture & Demo (Deluxe)",
                                artworkURL: nil, position: 0, duration: 120.2, isPlaying: true)
        let preview = SpotifyTrack(id: "preview", title: "Demo", artist: "Preview", album: "Test",
                                   artworkURL: nil, position: 0, duration: 111, isPlaying: false)
        let timed = #"{"trackName":"Sample + Test","artistName":"Artist","albumName":"Fixture","duration":120,"instrumental":false,"syncedLyrics":"[00:01]Sample","plainLyrics":"Sample"}"#
        let plain = timed.replacingOccurrences(of: #""[00:01]Sample""#, with: "null")
        let instrumental = #"{"trackName":"Sample + Test","artistName":"Artist","duration":122,"instrumental":true}"#
        let unrelated = [
            timed.replacingOccurrences(of: "Sample + Test", with: "Sample + Test (Live)"),
            timed.replacingOccurrences(of: "Sample + Test", with: "Sample + Test - DJ Remix"),
            timed.replacingOccurrences(of: "Artist", with: "Other"),
            timed.replacingOccurrences(of: "Artist", with: "Artist, Wrong feature"),
            timed.replacingOccurrences(of: "120", with: "240")
        ].joined(separator: ",")

        let service = Fixtures([(404, ""), (200, "[\(unrelated),\(plain),\(timed)]"), (200, plain), (200, "[]"), (200, instrumental)])
        let api = LyricsLookup { try await service.send($0) }
        let ignored = try await api.find(preview)
        precondition(ignored == .missing)
        let first = try await api.find(song)
        precondition(first == .text(synced: "[00:01]Sample", plain: "Sample"))
        let repeatResult = try await api.find(song)
        precondition(repeatResult == first)
        let requests = await service.requests
        precondition(requests.count == 2)
        let exact = requests[0], fallback = requests[1]
        precondition(exact.url?.path == "/api/get" && fallback.url?.path == "/api/search")
        precondition(exact.value(forHTTPHeaderField: "User-Agent")?.contains("github.com/rileyloader7/side-a-vinyl") == true)
        precondition(exact.value(forHTTPHeaderField: "Authorization") == nil)
        precondition(exact.url!.absoluteString.contains("%2B"))
        precondition(query(exact) == ["track_name": song.title, "artist_name": song.artist,
                                      "album_name": song.album, "duration": "120"])
        precondition(query(fallback) == ["track_name": "Sample + Test", "artist_name": "Årtist"])

        await api.invalidate(song)
        let plainResult = try await api.find(song)
        precondition(plainResult == .text(synced: nil, plain: "Sample"))
        await api.invalidate(song)
        let instrumentalResult = try await api.find(song)
        precondition(instrumentalResult == .instrumental)

        let featured = timed.replacingOccurrences(of: "Artist", with: "Artist feat. Guest")
        let editions = Fixtures([(200, plain), (200, "[\(featured)]")])
        let editionService = LyricsLookup { try await editions.send($0) }
        let improved = try await editionService.find(song)
        precondition(improved == first, "An alternate edition has matching timed lyrics")

        let absent = Fixtures([(404, ""), (200, "[\(unrelated)]")])
        let miss = LyricsLookup { try await absent.send($0) }
        let noResult = try await miss.find(song)
        let cachedMiss = try await miss.find(song)
        precondition(noResult == .missing && cachedMiss == .missing)

        for status in [429, 503] {
            let cooled = Fixtures([(status, "")])
            let throttled = LyricsLookup { try await cooled.send($0) }
            for _ in 0..<2 {
                do {
                    _ = try await throttled.find(song)
                    preconditionFailure("Expected HTTP cooldown")
                } catch { precondition(error.localizedDescription.contains("LRCLIB")) }
            }
            let count = await cooled.requests.count
            precondition(count == 1)
        }

        let cancelled = LyricsLookup { _ in throw URLError(.cancelled) }
        do {
            _ = try await cancelled.find(song)
            preconditionFailure("Expected task cancellation")
        } catch is CancellationError {}

        let invalid = Fixtures([(200, "{}"), (200, plain), (503, "")])
        let retry = LyricsLookup { try await invalid.send($0) }
        do {
            _ = try await retry.find(song)
            preconditionFailure("Unexpected JSON should not count as a cacheable miss")
        } catch { precondition(error.localizedDescription.contains("LRCLIB")) }
        let recovered = try await retry.find(song)
        precondition(recovered == plainResult)
        // Exercise the same resolution and timestamp logic as the Lyrics view.
        // All file operations are confined to a temporary fixture directory.
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = LyricFiles(directory: folder.appending(path: "store"))
        let invalidTime = timed.replacingOccurrences(of: "[00:01]Sample", with: "[bad]Sample")
        let pages = Fixtures([(200, timed), (200, invalidTime)])
        let fake = LyricsLookup { try await pages.send($0) }
        func page(_ track: SpotifyTrack, online: Bool = true) async -> LyricsPage {
            await LyricsPage.load(track, online: online, lookup: fake, files: files)
        }
        guard case .disabled = await page(song, online: false),
              case .available(_, .preview) = await page(preview) else {
            preconditionFailure("Disabled lookup and the preview should stay offline")
        }
        let local = folder.appending(path: "sample.lrc")
        try "[offset:500]\n[00:01][00:05]Local text".write(to: local, atomically: true, encoding: .utf8)
        _ = try await files.store(local, for: song.id)
        guard case .available(let saved, .file) = await page(song) else {
            preconditionFailure("Local copy should take precedence")
        }
        precondition(saved.activeLine(at: 0.4) == nil && saved.activeLine(at: 4.5) == 1)
        let priorRequests = await pages.requests
        precondition(priorRequests.isEmpty)
        try await files.remove(for: song.id)
        guard case .available(let found, .lrclib) = await page(song) else {
            preconditionFailure("Automatic lookup should resume when a saved copy is removed")
        }
        precondition(found.timed && found.activeLine(at: 1) == 0 && found.lines[0].text == "Sample")
        await fake.invalidate(song)
        guard case .available(let untimed, .lrclib) = await page(song) else {
            preconditionFailure("Malformed timestamps should fall back to plain text")
        }
        precondition(!untimed.timed && untimed.lines[0].text == "Sample")
        print("Passed saved file priority, offline mode, timing and plain text recovery checks.")
        print("Passed automatic lyrics matching, cache, fallback, cooldown, cancellation and retry checks.")
    }

    private static func motionChecks() throws {
        let sheet = try LyricSheet(text: "[00:00]First\n[00:03]Second\n[00:03.20]Third\n[00:08]Fourth", timed: true)
        let sequence = LyricSequence(sheet: sheet, duration: 12)
        func frame(_ time: Double) -> LyricMotion {
            LyricMotion(sequence, at: time, reducedMotion: false)
        }
        var position = 0.0
        for tick in 0...1200 {
            let state = frame(Double(tick) / 100)
            let lift = state.lift(relativeRow: 0)
            let next = Double(state.target) + lift - 1
            precondition(next >= position - 1e-9 && (0...1).contains(state.focus))
            precondition(state.lift(relativeRow: -1) >= lift && state.lift(relativeRow: 1) <= lift)
            position = next
        }
        let still = frame(8.1)
        precondition(still.travel > 0 && still.travel < 1)
        precondition(frame(3.15).focus == 1 && frame(3.4).target == 2)
        precondition(frame(0.3).target == 0 && still == frame(8.1))
        let reduced = LyricMotion(sequence, at: 3.2, reducedMotion: true)
        precondition(reduced.target == 2 && reduced.focus == 1 && reduced.lift(relativeRow: 1) == 1)
        print("Passed lyric motion, stagger, rapid cues, seek, pause and Reduce Motion checks.")
    }

    private static func sequenceChecks() throws {
        let timed = try LyricSheet(text: """
        [00:05.25]First
        [00:05.25]First
        [00:05.25]
        [00:05.25]Second
        [00:07.50]♪
        [00:08]
        [00:09][Instrumental]
        [00:12][00:14]Repeat
        [00:15]
        """, timed: true)
        let sequence = LyricSequence(sheet: timed, duration: 18)
        precondition(!sequence.estimated)
        precondition(sequence.cues.map(\.start) == [0, 5.25, 7.5, 12, 14, 15])
        precondition(sequence.cues.map(\.text) == ["", "First\nSecond", "", "Repeat", "Repeat", ""])
        for (position, index) in [(5.249, 0), (14, 4), (5.25, 1), (99, 5), (-1, 0), (7.5, 2), (12, 3)] {
            precondition(sequence.index(at: position) == index)
        }

        let long = Array(repeating: "example", count: 22).joined(separator: " ")
        let wide = String(repeating: "例", count: 80)
        let split = try LyricSheet(text: "[00:00]\(long)\n[00:10]\(wide)\n[00:18]End", timed: true)
        let cues = LyricSequence(sheet: split, duration: 20).cues
        precondition(cues.count == 5 && cues[0].start == 0 && cues[2].start == 10 && cues[4].start == 18)
        precondition(zip(cues, cues.dropFirst()).allSatisfy { $0.start < $1.start })
        precondition(cues.prefix(2).map(\.text).joined(separator: " ") == long)
        precondition(cues[2...3].map(\.text).joined() == wide)
        let boundary = try LyricSheet(text: "[offset:500]\n[00:00]Early\n[00:12.5]\(long)", timed: true)
        let atEnd = LyricSequence(sheet: boundary, duration: 12)
        precondition(atEnd.cues.map(\.start) == [-0.5, 12] && atEnd.cues.last?.text == long)

        let paragraphs = try LyricSheet(text: "Short\r\n \n\(long)\n\nLast", timed: false)
        let paced = LyricSequence(sheet: paragraphs, duration: 90)
        precondition(paced.estimated && paced.cues.first?.start == 0)
        precondition(paced.cues.count > 3 && paced.cues.allSatisfy { !$0.text.isEmpty && $0.start < 90 })
        precondition(paced.cues.map(\.text).joined(separator: " ") == "Short \(long) Last")
        precondition(paced.cues[1].start < paced.cues[2].start - paced.cues[1].start)
        precondition(paced.index(at: 90) == paced.cues.count - 1)
        let plain = try LyricSheet(text: "A\nB\nC", timed: false)
        for duration in [0, -1, .nan, .infinity] as [Double] {
            precondition(LyricSequence(sheet: plain, duration: duration).cues.map(\.start) == [0, 4, 8])
        }
        print("Passed lyric cue timing, gaps, simultaneous lines, seeks and plain text pacing checks.")
    }

    private static func query(_ request: URLRequest) -> [String: String] {
        let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value!) })
    }
}

private actor Fixtures {
    private var replies: [(Int, String)]
    private(set) var requests = [URLRequest]()

    init(_ replies: [(Int, String)]) { self.replies = replies }

    func send(_ request: URLRequest) throws -> (Data, URLResponse) {
        precondition(!replies.isEmpty, "Unexpected HTTP request")
        requests.append(request)
        let (status, body) = replies.removeFirst()
        let headers = ["Content-Type": "application/json; charset=utf-8", "Retry-After": "60"]
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status,
                                               httpVersion: nil, headerFields: headers)!)
    }
}
