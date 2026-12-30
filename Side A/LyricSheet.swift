import Foundation
import CryptoKit

enum LyricsPage {
    enum Source { case file, preview, lrclib }
    case loading, disabled, instrumental, missing
    case available(LyricSheet, Source)
    case failure(String)

    var imported: Bool { if case .available(_, .file) = self { return true }; return false }
    var online: Bool { if case .available(_, .lrclib) = self { return true }; return false }
    var retryable: Bool {
        switch self {
        case .missing, .failure: return true
        default: return false
        }
    }

    var title: String {
        switch self {
        case .disabled: return "Automatic lyrics are off"
        case .instrumental: return "Instrumental"
        case .failure: return "Couldn’t load lyrics"
        default: return "No matching lyrics"
        }
    }

    var explanation: String {
        switch self {
        case .failure(let reason): return reason
        case .disabled: return "Turn on lookup to send song details to LRCLIB while Lyrics is open, or import a .txt or .lrc file."
        case .instrumental: return "LRCLIB marks this recording as instrumental. You can still add your own file."
        default: return "LRCLIB didn’t have a match for this recording. You can add a timed .lrc or plain .txt file."
        }
    }

    static func load(_ song: SpotifyTrack, online: Bool, lookup: LyricsLookup = .shared,
                     files: LyricFiles = .shared) async -> LyricsPage {
        do {
            if let local = try await files.load(for: song.id) {
                return .available(local, .file)
            }
            if song.id == "preview" { return .available(.preview, .preview) }
            guard online else { return .disabled }
            switch try await lookup.find(song) {
            case .text(let synced, let plain):
                if let synced, let sheet = try? LyricSheet(text: synced, timed: true) {
                    return .available(sheet, .lrclib)
                }
                if let plain, let sheet = try? LyricSheet(text: plain, timed: false) {
                    return .available(sheet, .lrclib)
                }
                return .missing
            case .instrumental: return .instrumental
            case .missing: return .missing
            }
        } catch { return .failure(error.localizedDescription) }
    }
}

// Store only the user's own file, independently for each song on this device.
actor LyricFiles {
    static let shared = LyricFiles()

    private let directory: URL

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "Side A/Lyrics")) {
        self.directory = directory
    }

    private func file(for id: String) -> URL {
        let key = SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appending(path: "\(key).json")
    }

    func load(for id: String) throws -> LyricSheet? {
        let url = file(for: id)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(LyricSheet.self, from: Data(contentsOf: url))
    }

    func store(_ source: URL, for id: String) throws -> LyricSheet {
        let ext = source.pathExtension.lowercased()
        guard ext == "lrc" || ext == "txt" else { throw LyricError.type }
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let handle = try FileHandle(forReadingFrom: source)
        defer { try? handle.close() }
        let bytes = try handle.read(upToCount: 524_289) ?? Data()
        guard bytes.count <= 524_288 else { throw LyricError.large }
        let encoding: String.Encoding = bytes.starts(with: [0xff, 0xfe]) || bytes.starts(with: [0xfe, 0xff]) ? .utf16 : .utf8
        guard let text = String(data: bytes, encoding: encoding), !text.contains("\0") else { throw LyricError.encoding }
        let sheet = try LyricSheet(text: text, timed: ext == "lrc")
        let url = file(for: id)
        var folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        try JSONEncoder().encode(sheet).write(to: url, options: .atomic)
        return sheet
    }

    func remove(for id: String) throws {
        try FileManager.default.removeItem(at: file(for: id))
    }
}

private enum LyricError: LocalizedError {
    case type, large, empty, encoding, timing
    var errorDescription: String? {
        switch self {
        case .type: return "Choose a .txt or .lrc file."
        case .large: return "Choose a lyrics file up to 512 KB with fewer than 5,000 lines."
        case .empty: return "This file has no lyrics. Choose a file with text."
        case .encoding: return "Save your file as UTF-8 text and try again."
        case .timing: return "Start each .lrc line with a time such as [00:12.50], or use .txt for untimed lyrics."
        }
    }
}

struct LyricSheet: Codable {
    struct Line: Codable {
        let time: TimeInterval
        let text: String
    }
    let id: UUID
    let timed: Bool
    let lines: [Line]

    init(text: String, timed: Bool) throws {
        id = UUID()
        self.timed = timed
        let source = text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}")))
        guard !source.isEmpty else { throw LyricError.empty }
        guard timed else { lines = [Line(time: 0, text: source)]; return }
        var parsed: [Line] = []
        var offset = 0.0
        var expandedBytes = 0
        for line in source.split(whereSeparator: \.isNewline) {
            var value = line.trimmingCharacters(in: .whitespaces)[...]
            var stamps: [Double] = []
            while value.first == "[", let end = value.firstIndex(of: "]") {
                let tag = value[value.index(after: value.startIndex)..<end]
                let parts = tag.split(separator: ":", maxSplits: 1)
                guard parts.count == 2 else { break }
                if parts[0].lowercased() == "offset", let ms = Int(parts[1].trimmingCharacters(in: .whitespaces)) {
                    offset = Double(ms) / 1_000
                    break
                }
                guard let minutes = Int(parts[0]), minutes >= 0,
                      let seconds = Double(parts[1]), (0..<60).contains(seconds) else { break }
                stamps.append(Double(minutes) * 60 + seconds)
                value = value[value.index(after: end)...].drop(while: \.isWhitespace)
            }
            guard !stamps.isEmpty else { continue }
            let words = String(value).replacingOccurrences(of: #"<[0-9]+:[0-9]{2}(\.[0-9]+)?>"#,
                                                           with: "", options: .regularExpression)
            expandedBytes += stamps.count * words.utf8.count
            guard parsed.count + stamps.count < 5_000, expandedBytes <= 1_048_576 else { throw LyricError.large }
            for stamp in stamps { parsed.append(Line(time: stamp, text: words)) }
        }
        guard !parsed.isEmpty else { throw LyricError.timing }
        guard parsed.contains(where: { !$0.text.isEmpty }) else { throw LyricError.empty }
        // LRC positive offsets bring all lines forward. Repeated tags denote a repeated line.
        lines = parsed.sorted { $0.time < $1.time }.map { Line(time: $0.time - offset, text: $0.text) }
    }

    func activeLine(at elapsed: TimeInterval) -> Int? {
        var low = 0, high = lines.count
        while low < high {
            let mid = (low + high) / 2
            if lines[mid].time <= elapsed { low = mid + 1 }
            else { high = mid }
        }
        return low > 0 ? low - 1 : nil
    }

    // Original words for the silent, fictional record. No audio is bundled.
    static let preview = try! LyricSheet(text: """
    [00:07.00]We took the ferry out at five
    [00:14.00]The bakery was still asleep
    [00:21.00]You had a paper cup of stars
    [00:28.00]I had a coat that smelled of rain
    [00:35.00]We let the city slip away
    [00:41.00]One little window at a time
    [00:47.00][01:43.00][02:52.00]Pacific light
    [00:53.00][01:49.00][02:58.00]Come pouring through the glass
    [00:59.00][01:55.00][03:04.00]Turn all the tired faces gold
    [01:05.00][02:01.00][03:10.00]Before the morning passes
    [01:15.00]The gulls were riding on the wind
    [01:22.00]Your fingers drew a crooked shore
    [01:29.00]We could be anywhere by now
    [01:36.00]You said, then drew a little door
    [02:14.00]Beyond the harbour
    [02:21.00]Beyond the bell
    [02:28.00]A strip of silver on the swell
    [02:35.00]A dozen boats with folded wings
    [02:42.00]A thousand tiny waking things
    [03:18.00]We let the city slip away
    [03:26.00]One little window at a time
    [03:34.00]Pacific light
    """, timed: true)
}
