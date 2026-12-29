import SwiftUI
import UniformTypeIdentifiers
import CryptoKit

struct LyricsView: View {
    @ObservedObject var player: Player
    @Environment(\.dismiss) private var dismiss
    @State private var document: LyricSheet?
    @State private var loadedID: String?
    @State private var selectedID = ""
    @State private var importing = false
    @State private var removing = false
    @State private var issue: String?

    private var imported: Bool { loadedID == player.track?.id && document != nil }
    private var sheet: LyricSheet? {
        if imported { return document }
        return player.preview ? .preview : nil
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text("Lyrics").font(.custom("Baskerville-BoldItalic", size: 34)).tracking(-1)
                Spacer()
                if player.preview {
                    Text("PREVIEW").font(.system(size: 11, weight: .medium, design: .monospaced))
                        .tracking(1.3).foregroundStyle(.white.opacity(0.66))
                        .padding(.trailing, 6)
                }
                if let track = player.track, sheet != nil {
                    Menu {
                        Button(imported ? "Replace lyrics…" : "Import lyrics…", systemImage: "doc.badge.plus") {
                            chooseFile(for: track.id)
                        }
                        if imported {
                            Button("Remove lyrics", systemImage: "trash", role: .destructive) {
                                selectedID = track.id
                                removing = true
                            }
                        }
                    } label: { icon("ellipsis") }
                    .menuIndicator(.hidden).buttonStyle(.plain).fixedSize()
                    .accessibilityLabel("Manage lyrics")
                }
                Button { dismiss() } label: { icon("xmark") }
                    .buttonStyle(.plain).accessibilityLabel("Close lyrics")
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.leading, 24).padding(.trailing, 14).padding(.top, 14)
            if let song = player.track {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(song.title).font(.headline)
                        Text(song.artist).font(.subheadline).foregroundStyle(.white.opacity(0.66))
                    }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    if player.preview {
                        Button { player.togglePreview() } label: {
                            icon(song.isPlaying ? "pause.fill" : "play.fill")
                        }.buttonStyle(.plain).padding(.trailing, -10)
                            .accessibilityLabel(song.isPlaying ? "Pause silent preview" : "Play silent preview")
                    } else {
                        Button { player.openSpotify() } label: {
                            Image("SpotifyMark").resizable().scaledToFit().frame(width: 26)
                                .frame(width: 44, height: 44).contentShape(Rectangle())
                        }.buttonStyle(.plain).padding(.trailing, -10).accessibilityLabel("Open Spotify")
                    }
                }.padding(.horizontal, 24).padding(.vertical, 12)
            }
            Divider()
            if let sheet, let song = player.track {
                if sheet.timed {
                    TimedLyrics(sheet: sheet, song: song, sample: player.sample)
                        .id(sheet.id)
                } else {
                    ScrollView {
                        Text(verbatim: sheet.lines.map(\.text).joined(separator: "\n"))
                            .font(.title2.weight(.semibold)).lineSpacing(9)
                            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                            .padding(24)
                    }.id(sheet.id)
                }
            } else if let track = player.track {
                if loadedID == track.id {
                    ContentUnavailableView {
                        Label("Add lyrics for this song", systemImage: "text.quote")
                    } description: {
                        Text("Choose a timed .lrc file to follow along or a plain .txt file to read at your own pace. Side A saves a copy on this device.")
                    } actions: {
                        Button("Import lyrics…") { chooseFile(for: track.id) }
                            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                            .tint(Color.warmWhite).foregroundStyle(.black)
                            .controlSize(.large)
                    }
                } else { ProgressView().frame(maxHeight: .infinity) }
            } else {
                ContentUnavailableView("No song playing", systemImage: "music.note",
                                       description: Text("Start a song in Spotify to see or add its lyrics."))
            }
        }
        .foregroundStyle(Color.warmWhite)
        .background {
            Color(white: 0.085).overlay {
                Image(decorative: "Paper").resizable().blendMode(.overlay).opacity(0.25)
            }.ignoresSafeArea()
        }
        .preferredColorScheme(.dark)
        #if os(macOS)
        .frame(width: 450, height: 540)
        #endif
        .task(id: player.track?.id) {
            loadedID = nil
            document = nil
            guard let id = player.track?.id else { return }
            do {
                let saved = try await LyricFiles.shared.load(for: id)
                guard !Task.isCancelled else { return }
                document = saved
            } catch {
                guard !Task.isCancelled else { return }
                issue = error.localizedDescription
            }
            loadedID = id
        }
        // Some providers give .lrc files a dynamic type that does not conform to plain text.
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            let id = selectedID
            Task {
                do {
                    let replacement = try await LyricFiles.shared.store(result.get(), for: id)
                    if player.track?.id == id { document = replacement; loadedID = id }
                } catch { issue = error.localizedDescription }
            }
        }
        .confirmationDialog("Remove saved lyrics?", isPresented: $removing, titleVisibility: .visible) {
            Button("Remove lyrics", role: .destructive) {
                let id = selectedID
                Task {
                    do {
                        try await LyricFiles.shared.remove(for: id)
                        if player.track?.id == id { document = nil }
                    } catch { issue = error.localizedDescription }
                }
            }
        } message: {
            Text("Only the copy saved in Side A will be removed. Your original file stays where it is.")
        }
        .alert("Lyrics", isPresented: Binding(get: { issue != nil }, set: { if !$0 { issue = nil } })) {
            Button("OK") { issue = nil }
        } message: { Text(issue ?? "") }
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 14, weight: .semibold))
            .frame(width: 32, height: 32).background(.white.opacity(0.09), in: Circle())
            .frame(width: 44, height: 44).contentShape(Rectangle())
    }

    private func chooseFile(for id: String) {
        selectedID = id
        importing = true
    }
}

private struct TimedLyrics: View {
    let sheet: LyricSheet
    let song: SpotifyTrack
    let sample: Date
    @State private var following = true
    @Environment(\.accessibilityReduceMotion) private var reducedMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.15, paused: !song.isPlaying)) { clock in
            let elapsed = song.elapsed(since: sample, at: clock.date)
            let active = sheet.activeLine(at: elapsed)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(sheet.lines.indices, id: \.self) { index in
                            let highlighted = active == index
                            Text(verbatim: sheet.lines[index].text)
                                .font(.title2.weight(.bold)).lineSpacing(3)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .foregroundStyle(Color.warmWhite.opacity(highlighted ? 1 : 0.52))
                                .overlay(alignment: .leading) {
                                    if highlighted {
                                        Capsule().fill(Color.signal).frame(width: 3).offset(x: -12)
                                    }
                                }
                                .id(index)
                        }
                    }.padding(.horizontal, 28).padding(.vertical, 28)
                }
                .onChange(of: following ? active : nil, initial: true) { old, index in
                    guard following else { return }
                    let animation: Animation? = old == nil || reducedMotion ? nil : .easeInOut(duration: 0.3)
                    withAnimation(animation) { proxy.scrollTo(index ?? 0, anchor: .center) }
                }
                .mask(LinearGradient(stops: [
                    .init(color: .clear, location: 0), .init(color: .black, location: 0.06),
                    .init(color: .black, location: 0.94), .init(color: .clear, location: 1)
                ], startPoint: .top, endPoint: .bottom))
            }
        }
        Divider()
        Toggle("Follow playback", isOn: $following)
            .font(.subheadline.weight(.medium)).toggleStyle(.switch).tint(.signal)
            .padding(.horizontal, 24).padding(.vertical, 12)
    }
}

// Store only the user's own file, independently for each song on this device.
private actor LyricFiles {
    static let shared = LyricFiles()

    private func file(for id: String) -> URL {
        let key = SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
        return URL.applicationSupportDirectory.appending(path: "Side A/Lyrics/\(key).json")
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

private struct LyricSheet: Codable {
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
