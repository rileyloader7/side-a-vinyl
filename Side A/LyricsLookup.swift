import Foundation

/// Anonymous text lookup. Spotify credentials, IDs and audio stay out of requests.
/// API contract and client identification: https://lrclib.net/docs.txt
actor LyricsLookup {
    static let shared = LyricsLookup()

    enum Result: Sendable, Equatable {
        case text(synced: String?, plain: String?)
        case instrumental
        case missing
    }

    private enum Issue: LocalizedError {
        case offline, unavailable, limited(Date)

        var errorDescription: String? {
            switch self {
            case .offline: return "Check your internet connection and try again."
            case .unavailable: return "LRCLIB couldn’t return lyrics right now. Please try again later."
            case .limited(let date):
                return "LRCLIB is busy. Try again after \(date.formatted(date: .omitted, time: .standard))."
            }
        }
    }

    typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)
    private let send: Transport
    private var cache = [Signature: (result: Result, expiry: Date)]()
    private var busy = false
    private var lastRequest = Date.distantPast
    private var blockedUntil = Date.distantPast

    init(transport: Transport? = nil) {
        if let transport {
            send = transport
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.urlCache = nil
            config.httpCookieStorage = nil
            config.urlCredentialStorage = nil
            config.timeoutIntervalForRequest = 8
            config.timeoutIntervalForResource = 12
            let session = URLSession(configuration: config)
            send = { try await session.data(for: $0) }
        }
    }

    func find(_ song: SpotifyTrack) async throws -> Result {
        try Task.checkCancellation()
        guard let signature = Signature(song) else { return .missing }
        // Actor calls can interleave at await. Serialize lookups so rapidly
        // opening multiple views doesn't start duplicate requests.
        while busy { try await Task.sleep(for: .milliseconds(100)) }
        if let cached = cache[signature], cached.expiry > .now { return cached.result }
        busy = true
        defer { busy = false }
        let result = try await lookup(signature)
        try Task.checkCancellation()
        if cache.count >= 24, let oldest = cache.min(by: { $0.value.expiry < $1.value.expiry }) {
            cache[oldest.key] = nil
        }
        cache[signature] = (result, Date.now.addingTimeInterval(result == .missing ? 60 : 1800))
        return result
    }

    /// A manual retry can bypass a recent miss, but never a provider cooldown.
    func invalidate(_ song: SpotifyTrack) {
        if let key = Signature(song) { cache[key] = nil }
    }

    private func lookup(_ key: Signature) async throws -> Result {
        var plainMatch: Result?
        if let data = try await request("get", items: key.query(exact: true)) {
            guard let record = try? JSONDecoder().decode(Record.self, from: data) else { throw Issue.unavailable }
            if record.score(for: key) != nil {
                if case .text(nil, _) = record.result { plainMatch = record.result }
                else { return record.result }
            }
        }
        // Another edition can have timings for the same recording. Preserve an
        // exact plain-text match if no timed alternative can be confirmed.
        do {
            guard let data = try await request("search", items: key.query(exact: false)) else {
                return plainMatch ?? .missing
            }
            guard let hits = try? JSONDecoder().decode([Record].self, from: data) else { throw Issue.unavailable }
            let best = hits.compactMap { hit -> (Double, Record)? in
                if plainMatch != nil && (hit.instrumental || hit.syncedLyrics?.usableLyrics == nil) { return nil }
                return hit.score(for: key).map { ($0, hit) }
            }.max(by: { $0.0 < $1.0 })?.1
            if let best { return best.result }
            return plainMatch ?? .missing
        } catch {
            try Task.checkCancellation()
            if let plainMatch { return plainMatch }
            throw error
        }
    }

    private func request(_ path: String, items: [URLQueryItem]) async throws -> Data? {
        try Task.checkCancellation()
        if blockedUntil > .now { throw Issue.limited(blockedUntil) }
        let delay = 0.25 + lastRequest.timeIntervalSinceNow
        if delay > 0 { try await Task.sleep(for: .seconds(min(delay, 0.25))) }
        var parts = URLComponents(string: "https://lrclib.net/api/" + path)!
        parts.queryItems = items
        // Form decoders otherwise treat the literal plus in an artist name as a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = parts.url else { throw Issue.unavailable }
        var request = URLRequest(url: url)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        request.setValue("Side A v\(version) (https://github.com/rileyloader7/side-a-vinyl)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let data: Data
        let response: URLResponse
        defer { lastRequest = .now }
        do {
            (data, response) = try await send(request)
        } catch {
            if Task.isCancelled || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            throw Issue.offline
        }
        guard let http = response as? HTTPURLResponse else { throw Issue.unavailable }
        switch http.statusCode {
        case 404: return nil
        case 429, 503:
            let seconds = http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init)
            let wait = max(1, seconds ?? (http.statusCode == 429 ? 60 : 2))
            blockedUntil = Date.now.addingTimeInterval(wait * Double.random(in: 1.01...1.2))
            throw Issue.limited(blockedUntil)
        case 200:
            try Task.checkCancellation()
            guard http.mimeType == "application/json", data.count <= 4_194_304 else { throw Issue.unavailable }
            return data
        default: throw Issue.unavailable
        }
    }
}

private extension LyricsLookup {
    struct Signature: Hashable {
        let title, artist, album: String
        let duration: Int

        init?(_ song: SpotifyTrack) {
            title = song.title.trimmingCharacters(in: .whitespacesAndNewlines)
            artist = song.artist.trimmingCharacters(in: .whitespacesAndNewlines)
            album = song.album.trimmingCharacters(in: .whitespacesAndNewlines)
            guard song.id != "preview", !title.isEmpty, !artist.isEmpty,
                  !song.id.hasPrefix("spotify:") || song.id.hasPrefix("spotify:track:"),
                  song.duration.isFinite, (0...3600).contains(song.duration) else { return nil }
            duration = Int(song.duration.rounded())
        }

        func query(exact: Bool) -> [URLQueryItem] {
            var items = [
                URLQueryItem(name: "track_name", value: exact ? title : title.recordingTitle),
                URLQueryItem(name: "artist_name", value: exact ? artist : artist.leadArtist)
            ]
            if exact && !album.isEmpty { items.append(URLQueryItem(name: "album_name", value: album)) }
            if exact && duration > 0 { items.append(URLQueryItem(name: "duration", value: String(duration))) }
            return items
        }
    }

    struct Record: Decodable {
        let trackName, artistName: String
        let albumName: String?
        let duration: Double
        let instrumental: Bool
        let syncedLyrics, plainLyrics: String?

        var result: Result {
            if instrumental { return .instrumental }
            let timed = syncedLyrics?.usableLyrics
            let plain = plainLyrics?.usableLyrics
            return timed == nil && plain == nil ? .missing : .text(synced: timed, plain: plain)
        }

        func score(for key: Signature) -> Double? {
            let sameAlbum = !key.album.isEmpty && key.album.normalized == albumName?.normalized
            let gap = abs(duration - Double(key.duration))
            let exactArtist = artistName.credits == key.artist.credits
            let lead = key.artist.leadArtist.normalized
            let sameLead = artistName.leadArtist.normalized == lead &&
                (artistName.normalized == lead || key.artist.normalized == lead)
            guard key.duration > 0 ? gap <= 3 : sameAlbum,
                  trackName.recordingTitle.normalized == key.title.recordingTitle.normalized,
                  exactArtist || sameLead, result != .missing else { return nil }
            var score: Double = sameAlbum ? 5 : 0
            if trackName.normalized == key.title.normalized { score += 3 }
            if exactArtist { score += 3 }
            if syncedLyrics?.usableLyrics != nil { score += 6 }
            return score - (key.duration > 0 ? gap : 0)
        }
    }
}

private extension String {
    var usableLyrics: String? {
        let text = trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty || text.utf8.count > 524_288 ? nil : text
    }

    var normalized: String {
        let folded = folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                             locale: Locale(identifier: "en_US_POSIX"))
        let letters = folded.components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
        return letters.isEmpty ? folded : letters
    }

    /// Retain live, acoustic, remix and radio edit designations.
    var recordingTitle: String {
        replacingOccurrences(of: #"(?i)\s*[\[(](?:feat(?:uring)?\.?|ft\.?|with)\s+[^\])]+[\])]"#,
                             with: "", options: .regularExpression)
        .replacingOccurrences(of: #"(?i)\s+[-–—(\[]\s*(?:\d{4}\s+)?remaster(?:ed)?(?:\s+\d{4})?[\])]?$"#,
                              with: "", options: .regularExpression)
        .replacingOccurrences(of: #"(?i)\s+(?:feat(?:uring)?\.?|ft\.?)\s+[^()\[\]–—-]+$"#,
                              with: "", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // Spotify lists all contributors with commas. Keep the names when
    // comparing a catalog that spells out the same featured credit.
    var credits: String {
        replacingOccurrences(of: #"(?i)\s+(?:feat(?:uring)?\.?|ft\.?)\s+"#,
                             with: ", ", options: .regularExpression).normalized
    }

    var leadArtist: String {
        guard let split = range(of: #"(?i),\s+|;\s*|\s+(?:feat(?:uring)?\.?|ft\.?)\s+"#, options: .regularExpression),
              split.lowerBound > startIndex else { return self }
        return String(self[..<split.lowerBound])
    }
}
