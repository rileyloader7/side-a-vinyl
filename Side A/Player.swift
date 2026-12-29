import SwiftUI
import ImageIO

extension SpotifyTrack {
    static let preview = SpotifyTrack(
        id: "preview", title: "Pacific Light", artist: "The Tidelines", album: "Pacific Light",
        artworkURL: nil, position: 47, duration: 222, isPlaying: false
    )

    var spotifyID: String? {
        let parts = id.components(separatedBy: ":")
        guard parts.count == 3, parts[0] == "spotify", parts[1] == "track",
              !parts[2].isEmpty, parts[2].allSatisfy({ $0.isLetter || $0.isNumber }) else { return nil }
        return parts[2]
    }

    func elapsed(since sample: Date, at now: Date) -> TimeInterval {
        let time = max(0, position + (isPlaying ? now.timeIntervalSince(sample) : 0))
        guard duration > 0 else { return time }
        return id == "preview" ? time.truncatingRemainder(dividingBy: duration) : min(time, duration)
    }
}

@MainActor
final class Player: ObservableObject {
    @Published private(set) var track: SpotifyTrack? = .preview
    @Published private(set) var headline = "Play a song in Spotify"
    @Published private(set) var detail = "Your record will appear here."
    @Published private(set) var cover: CGImage?
    @Published private(set) var palette = PressingPalette.preview
    @Published private(set) var commanding = false
    @Published var message: String?
    @Published var showingLyrics = false
    @Published var showingSpeed = false
    @Published var tapTempo: Double?
    private var change = UUID()
    @Published private(set) var sample = Date.now
    @Published private(set) var needsPermission = false
    @Published private(set) var connected = false
    @Published var refreshKey = UUID()
    @Published var showingConnection = false
    @Published var showingDetails = false
    private var artTask: Task<Void, Never>?
    private var lastArt: URL?
    private var nextAttempt = Date.distantPast
    private let loader = URLSession(configuration: .ephemeral)

    #if os(macOS)
    private let spotify = SpotifyBridge()
    #else
    let spotify = SpotifyPhone()
    #endif

    var preview: Bool { track?.id == "preview" }
    var playing: Bool { track?.isPlaying == true }
    var activeSong: Bool { track != nil && !preview }
    var rpm: Double { RecordSpeed.rpm(duration: track?.duration ?? 0, tempo: tapTempo) }

    var canControl: Bool {
        if commanding || track == nil { return false }
        #if os(iOS)
        if !preview { return spotify.canSetPlaying(!playing) }
        #endif
        return true
    }

    var spotifyInstalled: Bool {
        #if os(macOS)
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.spotify.client") != nil
        #else
        return UIApplication.shared.canOpenURL(URL(string: "spotify:")!)
        #endif
    }

    init() {
        #if os(iOS)
        connected = spotify.connected
        if connected { track = nil }
        #endif
    }

    func setPlaying(_ target: Bool) {
        guard target != playing, canControl else { return }
        if preview { togglePreview(); return }
        let request = UUID()
        change = request
        commanding = true
        Task {
            defer {
                if change == request {
                    commanding = false
                    refreshKey = UUID()
                }
            }
            do {
                try await spotify.setPlaying(target)
                guard change == request, var song = track else { return }
                let now = Date.now
                song.position = song.elapsed(since: sample, at: now)
                song.isPlaying = target
                sample = now
                track = song
                // Spotify accepts the command before all clients see its effect.
                try await Task.sleep(for: .milliseconds(550))
            } catch is CancellationError {
                return
            } catch {
                guard request == change else { return }
                #if os(iOS)
                if !spotify.connected {
                    connected = false
                    wait("Reconnect Spotify", error.localizedDescription)
                    return
                }
                #endif
                message = error.localizedDescription
            }
        }
    }

    func togglePreview() {
        guard preview, var demo = track else { return }
        let now = Date.now
        demo.position = demo.elapsed(since: sample, at: now)
        demo.isPlaying.toggle()
        sample = now
        track = demo
    }

    func observePlayback() async {
        #if os(iOS)
        guard spotify.connected else { return }
        spotify.resume()
        #endif
        while !Task.isCancelled {
            if commanding {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                continue
            }
            let observedChange = change
            let delay: Double
            #if os(macOS)
            let response = await spotify.read()
            guard !Task.isCancelled, observedChange == change else { return }
            needsPermission = response == .denied
            switch response {
            case .track(let song):
                accept(song)
                delay = 1
            case .denied:
                wait("Allow Spotify access", "In Privacy & Security → Automation, enable Spotify for Side A.")
                delay = 6
            case .idle, .notRunning:
                if !preview {
                    wait("Ready when you are", "Play a song in Spotify, then come back here.")
                }
                delay = 2
            case .unavailable:
                wait("Waiting for Spotify", "Open the Spotify desktop app and play a song. Side A will retry.")
                delay = 4
            }
            #else
            do {
                let song = try await spotify.read()
                guard !Task.isCancelled, observedChange == change else { return }
                if let song {
                    objectWillChange.send()
                    accept(song)
                    let remaining = song.duration - song.position
                    delay = song.isPlaying && remaining > 0 ? min(5, max(1, remaining + 0.3)) : 6
                } else {
                    wait("Ready when you are", "Play a song in Spotify, then come back here.")
                    delay = 6
                }
            } catch is CancellationError { return } catch {
                guard !Task.isCancelled, observedChange == change else { return }
                connected = spotify.connected
                wait(connected ? "Spotify is unavailable" : "Reconnect Spotify", error.localizedDescription)
                if !connected { return }
                delay = 15
            }
            #endif
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
        }
    }

    private func wait(_ title: String, _ message: String) {
        headline = title
        detail = message
        track = nil
        tapTempo = nil
        loadArt(nil)
    }

    private func accept(_ song: SpotifyTrack) {
        // Let the local clock run between samples. Correct it after seeking,
        // on a play/pause transition, and when the track changes.
        let now = Date.now
        if let previous = track, previous.id == song.id,
           previous.title == song.title, previous.artist == song.artist,
           previous.duration == song.duration, previous.artworkURL == song.artworkURL,
           previous.isPlaying == song.isPlaying,
           abs(previous.elapsed(since: sample, at: now) - song.position) < 0.55 {
            loadArt(song.artworkURL)
            return
        }
        if track?.id != song.id { tapTempo = nil }
        sample = now
        track = song
        loadArt(song.artworkURL)
    }

    private func loadArt(_ url: URL?) {
        if url == nil && lastArt == nil { palette = .neutral; return }
        if url == lastArt, cover != nil || artTask != nil || nextAttempt > .now { return }
        artTask?.cancel()
        artTask = nil
        lastArt = url
        cover = nil
        palette = .neutral
        guard let url, url.scheme == "https" else { return }
        nextAttempt = Date.now.addingTimeInterval(20)
        artTask = Task { [weak self, loader] in
            defer { if !Task.isCancelled { self?.artTask = nil } }
            do {
                var request = URLRequest(url: url)
                request.timeoutInterval = 12
                let (data, response) = try await loader.data(for: request)
                guard !Task.isCancelled, (response as? HTTPURLResponse)?.statusCode == 200,
                      let source = CGImageSourceCreateWithData(data as CFData, nil),
                      let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                      self?.lastArt == url else { return }
                self?.cover = image
                self?.palette = PressingPalette.pick(from: image)
            } catch { /* The track and player still work if its artwork is offline. */ }
        }
    }

    func primaryAction() {
        #if os(macOS)
        if needsPermission {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
            return
        }
        #else
        if !connected {
            showingConnection = true
            return
        }
        #endif
        openSpotify()
    }

    /// Use a track URI to show the song in Spotify without issuing a play command.
    func openSpotify() {
        let id = track?.spotifyID
        let link = URL(string: id.map { "https://open.spotify.com/track/" + $0 } ?? "https://www.spotify.com/download/")!
        let uri = URL(string: id.map { "spotify:track:" + $0 } ?? "spotify:")!
        #if os(macOS)
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.spotify.client") {
            if id != nil { NSWorkspace.shared.open(uri) }
            else { NSWorkspace.shared.openApplication(at: app, configuration: .init()) }
        } else { NSWorkspace.shared.open(link) }
        #else
        UIApplication.shared.open(spotifyInstalled ? uri : link)
        #endif
    }

    #if os(iOS)
    func connect(clientID: String) async throws {
        try await spotify.connect(clientID: clientID)
        connected = true
        wait("Checking Spotify", "Looking for your current song…")
        showingConnection = false
        refreshKey = UUID()
    }

    func disconnect() {
        change = UUID()
        commanding = false
        spotify.disconnect()
        connected = false
        refreshKey = UUID()
        loadArt(nil)
        sample = .now
        tapTempo = nil
        palette = .preview
        track = .preview
        showingConnection = false
    }
    #endif
}

extension Color {
    static let signal = Color(red: 0.96, green: 0.287, blue: 0.108)
    static let warmWhite = Color(red: 0.97, green: 0.951, blue: 0.904)
}
