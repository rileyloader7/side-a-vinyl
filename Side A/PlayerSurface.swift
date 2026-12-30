import SwiftUI

struct PlayerSurface: View {
    @ObservedObject var player: Player
    private var display = DisplayPreferences()
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @State private var revealed = true
    @State private var activity = Date.now

    private var lyrics: Bool { player.showingLyrics && player.track != nil }
    private var temporary: Bool { !display.controls && player.track != nil }
    private var toolbarVisible: Bool { !temporary || revealed || voiceOver }

    var body: some View {
        GeometryReader { area in
            content(area.size)
        }
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture().onEnded { reveal() })
        #if os(macOS)
        .onContinuousHover { state in
            if case .active = state, !revealed || activity.timeIntervalSinceNow < -0.22 {
                reveal()
            }
        }
        .onExitCommand { if lyrics { player.showingLyrics = false } }
        #endif
        .overlay(alignment: .topLeading) { toolbar }
        .background {
            if display.room == .black {
                Color.black.ignoresSafeArea()
            } else {
                RoomLight(palette: player.palette)
                if lyrics, let song = player.track {
                    LyricLight(palette: player.palette, song: song, sample: player.sample)
                        .transition(.opacity)
                }
                if display.room == .dim {
                    Color.black.opacity(0.5).ignoresSafeArea()
                }
            }
        }
        .animation(reducedMotion ? nil : .easeInOut(duration: 0.42), value: lyrics)
        .onChange(of: player.showingSettings) { _, open in if !open { reveal() } }
        .onChange(of: temporary) { _, _ in reveal() }
        .task(id: activity) {
            guard temporary else { return }
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            withAnimation(reducedMotion ? nil : .easeOut(duration: 0.32)) { revealed = false }
        }
    }

    private func reveal() {
        guard temporary else { return }
        activity = .now
        revealed = true
    }

    @ViewBuilder private func content(_ size: CGSize) -> some View {
        let horizontal = size.width > size.height * 1.08 ||
            (lyrics && size.width >= 700 && size.width >= size.height * 0.9)
        let layout = horizontal ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        let artwork = player.track == nil ? MainArtwork.record : display.visibleArtwork(lyrics: lyrics)
        let details = player.track == nil || display.hasDetails
        let split = artwork == .record || (artwork == .cover && lyrics)
        let solo = !lyrics && !details
        let width = lyrics
            ? max(min(size.width * (artwork == .cover ? 0.49 : 0.43), 700), min(330, size.width * 0.5))
            : max(min(size.width * 0.38, 520), min(300, size.width * 0.5))
        let height = lyrics
            ? max(size.height * 0.54, min(size.height * 0.60, 370))
            : max(size.height * 0.40, min(size.height * 0.48, 320))
        // Keep the same turntable and its current angle as lyrics open and close.
        layout {
            if artwork == .record {
                Turntable(player: player)
            } else if solo || (lyrics && artwork == .cover) {
                GeometryReader { area in
                    let side = min(area.size.width, area.size.height) * (solo ? 0.88 : 0.84)
                    Sleeve(player: player)
                        .frame(width: side, height: side)
                        .allowsHitTesting(toolbarVisible)
                        .position(x: area.size.width / 2, y: area.size.height / 2)
                }
            }
            if !solo {
                TrackPanel(player: player, horizontal: horizontal, revealed: toolbarVisible)
                    .frame(width: split && horizontal ? width : nil,
                           height: split && !horizontal ? height : nil)
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 0) {
            tool("slider.horizontal.3", "Settings") { player.openSettings() }
            if temporary {
                Button { player.setPlaying(!player.playing) } label: {
                    label(player.playing ? "pause.fill" : "play.fill")
                }
                .disabled(!player.canControl)
                .accessibilityLabel(player.playing ? "Pause" : "Play")
                .keyboardShortcut(.space, modifiers: [])
                tool(lyrics ? "quote.bubble.fill" : "quote.bubble", lyrics ? "Hide lyrics" : "Lyrics") {
                    player.showingLyrics.toggle()
                }
                if lyrics {
                    tool("waveform", "Lyric timing") { player.openSettings(.lyrics) }
                }
                if player.preview {
                    tool("link", "Connect Spotify") { player.primaryAction() }
                } else {
                    Button { player.openSpotify() } label: {
                        Image("SpotifyMark").resizable().scaledToFit().frame(width: 22)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }.accessibilityLabel("View song in Spotify")
                }
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.warmWhite)
        .background(.ultraThinMaterial, in: Capsule().inset(by: temporary ? 0 : 5))
        .overlay { Capsule().inset(by: temporary ? 0 : 5).stroke(.white.opacity(0.13), lineWidth: 0.8) }
        .opacity(toolbarVisible ? 1 : 0)
        .allowsHitTesting(toolbarVisible)
        .accessibilityHidden(!toolbarVisible)
        .padding(.leading, 12)
        #if os(macOS)
        .padding(.top, 32)
        #else
        .padding(.top, 2)
        #endif
    }

    private func tool(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { label(symbol) }.accessibilityLabel(title).help(title)
    }

    private func label(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 16, weight: .medium))
            .frame(width: 44, height: 44).contentShape(Rectangle())
    }
}
