import Foundation

/// HTTP fixtures only. No account, tokens or external service required.
@main
struct LyricsLookupChecks {
    static func main() async throws {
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
