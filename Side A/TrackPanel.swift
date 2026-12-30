import SwiftUI

struct TrackPanel: View {
    @ObservedObject var player: Player
    let horizontal: Bool
    var revealed = false
    private var display = DisplayPreferences()

    var body: some View {
        GeometryReader { geometry in
            let h = geometry.size.height
            let w = geometry.size.width
            if player.showingLyrics, let song = player.track {
                let short = h < 400
                let inset = display.artwork == .words ? max(w * 0.08, (w - 790) / 2) : min(52, max(18, w * 0.069))
                VStack(spacing: 0) {
                    LyricsView(player: player, song: song, compact: short,
                               showInfo: display.info, showSleeve: display.artwork == .record,
                               showOptions: revealed || display.controls)
                    if display.timeline {
                        TimeDisplay(track: song, sample: player.sample)
                            .padding(.top, short ? 4 : 10)
                    }
                    if display.controls {
                        transport(compact: true)
                            .padding(.top, short ? 3 : 10)
                    }
                }
                .padding(.horizontal, inset)
                .padding(.top, horizontal ? min(42, h * 0.064) : 6)
                .padding(.bottom, horizontal ? min(38, h * 0.052) : 8)
                .frame(width: w, height: h)
            } else if display.artwork != .record && player.track != nil {
                album(width: min(w, 540), height: h)
                    .frame(width: w, height: h)
            } else {
                album(width: w, height: h)
            }
        }
        .foregroundStyle(Color.warmWhite)
    }

    private func album(width w: CGFloat, height h: CGFloat) -> some View {
        let featuredCover = display.artwork != .record && player.track != nil && h >= 420
        let stacked = (horizontal && h >= 450) || featuredCover
        let short = h < 300
        let margin = min(49, w * (stacked ? 0.085 : 0.078))
        let width = w - 2*margin
        let reserved: CGFloat = (display.info ? 74 : 0) + (display.timeline ? 42 : 0)
            + (display.controls ? 140 : 0) + 48
        let art = featuredCover ? min(width, max(60, h - reserved))
            : min(width * 0.9, max(124, h * 0.45 - 13))
        let compactArt = min(width*0.28, h*0.30)
        return VStack(spacing: 0) {
            Spacer(minLength: 4)
            if stacked {
                Sleeve(player: player).frame(width: art, height: art)
                if display.info || player.track == nil {
                    Spacer(minLength: 10)
                    trackText(centered: true, small: h < 510)
                }
            } else if !display.info && player.track != nil {
                Sleeve(player: player).frame(width: compactArt, height: compactArt)
            } else {
                HStack(spacing: width*0.05) {
                    Sleeve(player: player).frame(width: compactArt, height: compactArt)
                    trackText(centered: false, small: short || width < 290)
                }
            }
            Spacer(minLength: 10)
            if let track = player.track {
                if display.timeline {
                    TimeDisplay(track: track, sample: player.sample)
                    Spacer(minLength: 6)
                }
                if display.controls {
                    transport(compact: short || h < 505 && stacked)
                    Spacer(minLength: 8)
                    source(compact: short || h < 450)
                }
            } else {
                Button { player.primaryAction() } label: {
                    Label(player.needsPermission ? "Automation settings" : "Choose music",
                          systemImage: player.needsPermission ? "gearshape" : "music.note")
                        .font(.headline).padding(.horizontal, 20).frame(height: 44)
                        .background(.white.opacity(0.12), in: Capsule())
                }.buttonStyle(.plain)
                #if os(iOS)
                if player.connected {
                    Button("Connection options") { player.showingConnection = true }
                        .buttonStyle(.plain).padding(.top)
                }
                #endif
            }
            Spacer(minLength: 5)
        }
        .padding(.horizontal, margin)
        .padding(.vertical, min(18, h*0.025))
        .frame(width: w,height: h)
    }

    @ViewBuilder private func trackText(centered: Bool, small: Bool) -> some View {
        let titleSize: CGFloat = small ? 22 : (centered ? 32 : 26)
        let alignment: HorizontalAlignment = centered ? .center : .leading
        if let song = player.track {
            Button { player.showingDetails = true } label: {
                VStack(alignment: alignment, spacing: 4) {
                    Text(song.title).font(.system(size: titleSize, weight: .semibold))
                        .tracking(-0.9).lineLimit(centered ? 1 : 2).minimumScaleFactor(0.77)
                    Text(song.artist).font(.system(size: small ? 15 : 18))
                        .foregroundStyle(.white.opacity(0.68)).lineLimit(1).minimumScaleFactor(0.87)
                }
                .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
                .contentShape(Rectangle()).multilineTextAlignment(centered ? .center : .leading)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Show full song and album details")
            .help(song.title + " — " + song.artist + "\n" + song.album)
        } else {
            VStack(alignment: alignment, spacing: 6) {
                Text(player.headline).font(.system(size: small ? 19 : 25, weight: .semibold))
                    .tracking(-0.55).lineLimit(2).minimumScaleFactor(0.77)
                Text(player.detail).font(.system(size: 14)).foregroundStyle(.white.opacity(0.76))
                    .lineLimit(5).minimumScaleFactor(0.87)
            }.frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
                .multilineTextAlignment(centered ? .center : .leading)
        }
    }

    private func transport(compact: Bool) -> some View {
        HStack(spacing: 0) {
            Button { player.showingLyrics.toggle() } label: {
                Image(systemName: player.showingLyrics ? "quote.bubble.fill" : "quote.bubble")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(player.showingLyrics ? Color.signal : .warmWhite)
                    .frame(width: 56, height: 46)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(player.showingLyrics ? "Hide lyrics" : "Lyrics")
            .help(player.showingLyrics ? "Hide lyrics" : "Show lyrics")
            .keyboardShortcut(player.showingLyrics ? .cancelAction : nil)
            Spacer()
            Button { player.setPlaying(!player.playing) } label: {
                ZStack {
                    Circle().fill(Color.warmWhite)
                        .shadow(color: .black.opacity(0.3), radius: 9, y: 5)
                    Image(systemName: player.playing ? "pause.fill" : "play.fill")
                        .foregroundStyle(Color(white: 0.11))
                        .font(.system(size: compact ? 22 : 26,weight: .bold))
                        .offset(x: player.playing ? 0 : 2)
                }.frame(width: compact ? 56 : 66, height: compact ? 56 : 66)
                    .contentShape(Circle())
            }.disabled(!player.canControl)
                .accessibilityLabel(player.playing ? "Pause" : "Play")
                .help(player.playing ? "Pause" : "Play")
                .keyboardShortcut(.space, modifiers: [])
            Spacer()
            Button { player.showingSpeed = true } label: {
                VStack(spacing: 1) {
                    Text(String(format: "%.1f",player.rpm))
                        .font(.system(size: 18, weight: .semibold, design: .rounded))
                    Text("RPM").font(.system(size: 10, weight: .semibold, design: .rounded))
                        .tracking(1.0).foregroundStyle(.white.opacity(0.73))
                }.frame(width: 56, height: 46).contentShape(Rectangle())
            }.accessibilityLabel("Record speed").accessibilityValue(String(format: "%.2f RPM",player.rpm))
                .help("Record speed and tap tempo")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, compact ? 4 : 12)
    }

    @ViewBuilder private func source(compact: Bool) -> some View {
        if player.preview {
            VStack(spacing: compact ? 0 : 4) {
                if display.artwork == .record {
                    Text(player.playing ? "Return the arm to pause" : "Drag the tonearm onto the record")
                        .font(.system(size: compact ? 12 : 13)).foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1).minimumScaleFactor(0.78)
                }
                Button { player.primaryAction() } label: {
                    HStack(spacing: 7) {
                        Text("Silent preview").foregroundStyle(.white.opacity(0.58))
                        Circle().frame(width: 2, height: 2)
                        #if os(iOS)
                        Text("Connect Spotify")
                        #else
                        Text("Use Spotify")
                        #endif
                        Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .bold))
                    }
                    .font(.system(size: 12,weight: .medium))
                    .frame(height: compact ? 27 : 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } else {
            HStack(spacing: 12) {
                Button { player.openSpotify() } label: {
                    Image("SpotifyMark").resizable().scaledToFit().frame(width: 23)
                        .frame(width: 46,height: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("View song in Spotify")
                if !player.canControl && !player.commanding {
                    Text("Controls unavailable").font(.footnote).foregroundStyle(.secondary)
                }
                #if os(iOS)
                Button { player.showingConnection = true } label: {
                    Image(systemName: "ellipsis").font(.system(size: 17,weight: .bold))
                        .frame(width: 44,height: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Spotify connection")
                #endif
            }
        }
    }
}

private struct TimeDisplay: View {
    let track: SpotifyTrack
    let sample: Date
    @AppStorage("showTimeLabels") private var showLabels = true
    var body: some View {
        TimelineView(.animation(minimumInterval: 0.25, paused: !track.isPlaying)) { time in
            let elapsed = track.elapsed(since: sample, at: time.date)
            let fraction = track.duration > 0 ? min(1, elapsed/track.duration) : 0
            VStack(spacing: 7) {
                GeometryReader { area in
                    Capsule().fill(.white.opacity(0.21))
                        .overlay(alignment: .leading) {
                            Capsule().fill(Color.warmWhite).frame(width: max(0, area.size.width * fraction))
                        }
                }.frame(height: 4)
                if showLabels {
                    HStack {
                        Text(timestamp(elapsed))
                        Spacer()
                        Text(track.duration > 0 ? timestamp(track.duration) : "–:––")
                    }
                    .font(.system(size: 12, weight: .medium, design: .rounded)).monospacedDigit()
                    .foregroundStyle(.white.opacity(0.63))
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Playback progress")
            .accessibilityValue(timestamp(elapsed) + " of " + timestamp(track.duration))
        }
    }
    private func timestamp(_ value: Double) -> String {
        let seconds = Int(max(0, value))
        return String(format: "%d:%02d", seconds/60, seconds%60)
    }
}

struct SleeveArt: View {
    @ObservedObject var player: Player
    var body: some View {
        Group {
            if player.preview {
                Image("Preview").resizable().interpolation(.high).scaledToFit()
            } else if let art = player.cover {
                Image(decorative: art, scale: 1).resizable().interpolation(.high).scaledToFit()
            } else {
                ZStack {
                    LinearGradient(colors: [Color(white: 0.21), Color(white: 0.114)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note").font(.largeTitle).foregroundStyle(.secondary)
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

struct Sleeve: View {
    @ObservedObject var player: Player
    #if os(macOS)
    private let corners: CGFloat = 8
    #else
    private let corners: CGFloat = 4
    #endif

    var body: some View {
        Button {
            if player.activeSong { player.openSpotify() }
            else if player.preview { player.showingDetails = true }
            else { player.primaryAction() }
        } label: {
            SleeveArt(player: player)
            .clipShape(RoundedRectangle(cornerRadius: corners))
            .shadow(color: .black.opacity(0.45), radius: 14, x: 0, y: 9)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(player.preview ? "About the silent preview" : "View in Spotify")
    }
}

struct TrackDetails: View {
    @ObservedObject var player: Player
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                HStack {
                    Text(player.preview ? "Silent preview" : "Now playing").font(.headline)
                    Spacer()
                    Button("Done") { dismiss() }.buttonStyle(.bordered)
                }
                if let track = player.track {
                    Sleeve(player: player).frame(width: 235, height: 235).padding(.vertical)
                        .allowsHitTesting(!player.preview)
                    Text(track.title).font(.title2.bold()).textSelection(.enabled)
                    Text(track.artist).font(.title3).foregroundStyle(.secondary)
                    if player.preview {
                        Text("Move the arm to try the silent turntable. Start a song in Spotify to see your own music here.")
                            .foregroundStyle(.secondary).frame(maxWidth: 315).padding(.top, 4)
                    } else {
                        Text(track.album).textSelection(.enabled)
                        Button { player.openSpotify() } label: {
                            Image("SpotifyMark").resizable().scaledToFit().frame(width: 28).padding()
                        }.buttonStyle(.plain).accessibilityLabel("View song in Spotify")
                    }
                } else { Text(player.headline) }
            }.multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(24)
        }
        #if os(macOS)
        .frame(width: 412, height: 540)
        #endif
    }
}
