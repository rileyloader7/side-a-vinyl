import SwiftUI
import UniformTypeIdentifiers

struct LyricsView: View {
    @ObservedObject var player: Player
    let song: SpotifyTrack
    let compact: Bool
    @State private var following = true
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
            header
            Group {
                if case .available(let sheet, _) = current {
                    if sheet.timed {
                        TimedLyrics(sheet: sheet, song: song, sample: player.sample,
                                    following: following, compact: compact)
                            .id(sheet.id)
                    } else {
                        ScrollView {
                            Text(verbatim: sheet.lines.map(\.text).joined(separator: "\n"))
                                .font(.title3.weight(.semibold)).lineSpacing(7)
                                .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 18)
                        }
                        .id(sheet.id)
                    }
                } else {
                    placeholder
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task(id: query) {
            let request = query
            following = true
            let result = await LyricsPage.load(song, online: request.online)
            guard !Task.isCancelled, player.track?.id == request.id, query == request else { return }
            page = result
            loaded = request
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
            Sleeve(player: player).frame(width: side, height: side)
                .padding(.trailing, 12)
            Button { player.showingDetails = true } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(song.title).font(.system(size: compact ? 17 : 20, weight: .semibold))
                        .tracking(-0.45).minimumScaleFactor(0.82)
                    Text(song.artist).font(.system(size: compact ? 13 : 15))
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
            Menu {
                if case .available(let sheet, _) = current, sheet.timed {
                    Toggle("Follow playback", isOn: $following)
                    Divider()
                }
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
            .menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("Lyrics options").help("Lyrics options")
            .padding(.trailing, -6)
        }.buttonStyle(.plain)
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

private struct TimedLyrics: View {
    let sheet: LyricSheet
    let song: SpotifyTrack
    let sample: Date
    let following: Bool
    let compact: Bool
    @Environment(\.accessibilityReduceMotion) private var reducedMotion

    var body: some View {
        GeometryReader { area in
            let height = area.size.height
            let spacing: CGFloat = compact ? 12 : 18
            TimelineView(.animation(minimumInterval: 0.15, paused: !song.isPlaying)) { clock in
                let elapsed = song.elapsed(since: sample, at: clock.date)
                let active = sheet.activeLine(at: elapsed)
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: spacing) {
                            ForEach(sheet.lines.indices, id: \.self) { index in
                                line(sheet.lines[index].text, highlighted: active == index)
                                    .id(index)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, max(18, height / 2 - 16))
                    }
                    .scrollIndicators(.hidden)
                    .onChange(of: following ? active : nil, initial: true) { old, index in
                        guard following else { return }
                        let animation: Animation? = old == nil || reducedMotion ? nil : .easeInOut(duration: 0.42)
                        withAnimation(animation) { proxy.scrollTo(index ?? 0, anchor: .center) }
                    }
                    .onChange(of: area.size) { _, _ in
                        if following { proxy.scrollTo(active ?? 0, anchor: .center) }
                    }
                    .mask(LinearGradient(stops: [
                        .init(color: .clear, location: 0), .init(color: .black, location: 0.16),
                        .init(color: .black, location: 0.84), .init(color: .clear, location: 1)
                    ], startPoint: .top, endPoint: .bottom))
                }
            }
        }
    }

    private func line(_ text: String, highlighted: Bool) -> some View {
        Text(verbatim: text.isEmpty ? "•••" : text)
            .font(.system(size: compact ? 20 : 24, weight: .bold))
            .tracking(-0.48).lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(Color.warmWhite.opacity(highlighted ? 1 : 0.49))
            .overlay(alignment: .leading) {
                Capsule().fill(Color.signal).frame(width: 3).offset(x: -12)
                    .opacity(highlighted ? 1 : 0)
            }
            .animation(reducedMotion ? nil : .easeInOut(duration: 0.26), value: highlighted)
            .accessibilityAddTraits(highlighted ? .isSelected : [])
    }
}
