import SwiftUI
import UniformTypeIdentifiers

struct LyricsView: View {
    @ObservedObject var player: Player
    let song: SpotifyTrack
    let compact: Bool
    var showInfo = true
    var showSleeve = true
    var showOptions = false
    var monitor = false
    private var timing = LyricTiming()
    @State private var sequence: LyricSequence?
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @AppStorage("automaticLyrics") private var automatic = true
    @State private var page = LyricsPage.loading
    @State private var loaded: Query?
    @State private var refresh = UUID()
    @State private var selectedID = ""
    @State private var importing = false
    @State private var removing = false
    @State private var issue: String?

    // Playback ticks, seeks, pauses and artwork updates must not restart a lookup.
    private struct Query: Equatable {
        let id, title, artist, album: String
        let duration: TimeInterval
        let online: Bool
        let refresh: UUID
    }
    private var query: Query {
        Query(id: song.id, title: song.title, artist: song.artist, album: song.album,
              duration: song.duration, online: automatic, refresh: refresh)
    }
    private var current: LyricsPage { loaded == query ? page : .loading }

    var body: some View {
        VStack(spacing: compact ? 5 : 12) {
            if showInfo { header }
            Group {
                if case .available(let sheet, _) = current, let sequence {
                    LyricStage(sequence: sequence, song: song, sample: player.sample, monitor: monitor)
                        .id(sheet.id)
                        .transition(.opacity)
                } else if monitor {
                    if case .loading = current { ProgressView() }
                    else { Text(current.title).font(.headline) }
                } else {
                    placeholder
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .overlay(alignment: .topTrailing) {
            if !showInfo && !monitor {
                options
                    .opacity(showOptions ? 1 : 0).allowsHitTesting(showOptions)
                    .accessibilityHidden(!showOptions)
            }
        }
        .task(id: query) {
            let request = query
            let result = await LyricsPage.load(song, online: request.online)
            guard !Task.isCancelled, player.track?.id == request.id, query == request else { return }
            if case .available(let sheet, _) = result {
                sequence = LyricSequence(sheet: sheet, duration: song.duration)
            } else {
                sequence = nil
            }
            withAnimation(reducedMotion ? nil : .easeOut(duration: 0.36)) {
                page = result
                loaded = request
            }
        }
        // Some providers give .lrc files a dynamic type that does not conform to plain text.
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            let id = selectedID
            Task {
                do {
                    _ = try await LyricFiles.shared.store(result.get(), for: id)
                    if player.track?.id == id { refresh = UUID() }
                } catch { issue = error.localizedDescription }
            }
        }
        .confirmationDialog("Remove saved lyrics?", isPresented: $removing, titleVisibility: .visible) {
            Button("Remove lyrics", role: .destructive) {
                let id = selectedID
                Task {
                    do {
                        try await LyricFiles.shared.remove(for: id)
                        if player.track?.id == id { refresh = UUID() }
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

    private var header: some View {
        let side: CGFloat = compact ? 44 : 54
        return HStack(spacing: 0) {
            if showSleeve {
                Sleeve(player: player).frame(width: side, height: side)
                    .padding(.trailing, 12)
            }
            Button { player.showingDetails = true } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(song.title).font(.system(size: compact ? 17 : 20, weight: .semibold))
                        .tracking(-0.45).minimumScaleFactor(0.82)
                    HStack(spacing: 6) {
                        Text(song.artist)
                        if case .available = current, sequence?.estimated == true {
                            Text(compact ? "· Estimated" : "· Estimated timing")
                                .font(.caption).accessibilityLabel("Estimated lyric timing")
                        }
                    }
                    .font(.system(size: compact ? 13 : 15))
                    .foregroundStyle(.white.opacity(0.72))
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .help(song.title + " — " + song.artist)
            if !player.preview {
                Button { player.openSpotify() } label: {
                    Image("SpotifyMark").resizable().scaledToFit().frame(width: 23)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel("View song in Spotify")
            }
            options
        }.buttonStyle(.plain)
    }

    private var options: some View {
        Menu {
            Button("Lyric timing…", systemImage: "waveform") { player.openSettings(.lyrics) }
            Menu("\(timing.profile.rawValue) · \(timing.summary)") {
                Picker("Speakers", selection: timing.$profile) {
                    ForEach(LyricTiming.Profile.allCases, id: \.self) { profile in
                        Text(profile.rawValue).tag(profile)
                    }
                }
                Divider()
                Button("Earlier by 0.1 s") { timing.earlier() }
                Button("Later by 0.1 s") { timing.later() }
                Button("Reset timing") { timing.reset() }
            }
            Divider()
            if current.online {
                Link("Lyrics from LRCLIB ↗", destination: URL(string: "https://lrclib.net")!)
            }
            Button(current.imported ? "Replace lyrics…" : "Import lyrics…", systemImage: "doc.badge.plus") {
                chooseFile(for: song.id)
            }
            if current.imported {
                Button("Remove lyrics", systemImage: "trash", role: .destructive) {
                    selectedID = song.id
                    removing = true
                }
            }
            #if os(iOS)
            Button("Spotify connection", systemImage: "person.crop.circle") { player.showingConnection = true }
            #endif
            Divider()
            Button("Hide lyrics", systemImage: "quote.bubble") { player.showingLyrics = false }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 16, weight: .bold))
                .frame(width: 32, height: 32).background(.white.opacity(0.1), in: Circle())
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .menuIndicator(.hidden).buttonStyle(.plain).fixedSize()
        .accessibilityLabel("Lyrics options").help("Lyrics options")
        .padding(.trailing, -6)
    }

    @ViewBuilder private var placeholder: some View {
        switch current {
        case .loading:
            ProgressView(automatic && !player.preview ? "Looking for lyrics…" : "Loading lyrics…")
        case .available: EmptyView()
        default:
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(current.title).font(.title2.bold())
                    Text(current.explanation).font(.body).foregroundStyle(.white.opacity(0.74))
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        if current.retryable {
                            Button("Try again") {
                                Task {
                                    await LyricsLookup.shared.invalidate(song)
                                    if player.track?.id == song.id { refresh = UUID() }
                                }
                            }
                        }
                        if case .disabled = current {
                            Button("Turn on lookup") { automatic = true }
                        }
                        Button("Import lyrics…") { chooseFile(for: song.id) }
                    }.buttonStyle(.bordered).buttonBorderShape(.capsule)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, compact ? 8 : 22)
            }
        }
    }

    private func chooseFile(for id: String) {
        selectedID = id
        importing = true
    }
}
