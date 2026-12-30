import SwiftUI
import UniformTypeIdentifiers

struct LyricsView: View {
    @ObservedObject var player: Player
    @Environment(\.dismiss) private var dismiss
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
    private var query: Query? {
        guard let song = player.track else { return nil }
        return Query(id: song.id, title: song.title, artist: song.artist, album: song.album,
                     duration: song.duration, online: automatic, refresh: refresh)
    }
    private var current: LyricsPage { loaded == query ? page : .loading }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text("Lyrics").font(.custom("Baskerville-BoldItalic", size: 34)).tracking(-1)
                Spacer()
                if let track = player.track {
                    if current.online {
                        Link("LRCLIB ↗", destination: URL(string: "https://lrclib.net")!)
                            .font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.78))
                            .padding(.trailing, 4).accessibilityLabel("Lyrics from LRCLIB")
                    } else if player.preview || current.imported {
                        Text(current.imported ? "SAVED" : "PREVIEW")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .tracking(1.3).foregroundStyle(.white.opacity(0.66))
                            .padding(.trailing, 6)
                    }
                    Menu {
                        Button(current.imported ? "Replace lyrics…" : "Import lyrics…", systemImage: "doc.badge.plus") {
                            chooseFile(for: track.id)
                        }
                        if current.imported {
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
                    if player.canControl {
                        Button { player.setPlaying(!player.playing) } label: {
                            icon(song.isPlaying ? "pause.fill" : "play.fill")
                        }.buttonStyle(.plain).padding(.trailing, -10)
                            .accessibilityLabel(song.isPlaying ? "Pause" : "Play")
                    }
                    if !player.preview {
                        Button { player.openSpotify() } label: {
                            Image("SpotifyMark").resizable().scaledToFit().frame(width: 26)
                                .frame(width: 44, height: 44).contentShape(Rectangle())
                        }.buttonStyle(.plain).padding(.trailing, -10).accessibilityLabel("Open Spotify")
                    }
                }.padding(.horizontal, 24).padding(.vertical, 12)
            }
            Divider()
            if case .available(let sheet, _) = current, let song = player.track {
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
                placeholder(for: track)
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
        .task(id: query) {
            guard let song = player.track, let request = query else {
                loaded = nil
                page = .loading
                return
            }
            let result = await LyricsPage.load(song, online: request.online)
            guard !Task.isCancelled, query == request else { return }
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

    @ViewBuilder private func placeholder(for song: SpotifyTrack) -> some View {
        switch current {
        case .loading:
            ProgressView(automatic && !player.preview ? "Looking for lyrics…" : "Loading lyrics…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .available: EmptyView()
        default:
            ContentUnavailableView {
                Label(current.title, systemImage: "text.quote")
            } description: {
                Text(current.explanation)
            } actions: {
                if current.retryable {
                    Button("Try again") {
                        Task {
                            await LyricsLookup.shared.invalidate(song)
                            if player.track?.id == song.id { refresh = UUID() }
                        }
                    }
                }
                if case .disabled = current {
                    Button("Turn on automatic lyrics") { automatic = true }
                }
                Button("Import lyrics…") { chooseFile(for: song.id) }
            }
            .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large)
        }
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
