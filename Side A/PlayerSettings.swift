import SwiftUI

struct PlayerSettings: View {
    @ObservedObject var player: Player
    var helpOnly = false
    @Environment(\.dismiss) private var dismiss
    @AppStorage("labelDesign") private var design: LabelDesign = .sunset
    @AppStorage("vinylFinish") private var finish: VinylFinish = .black
    @AppStorage("automaticLyrics") private var automatic = true
    @State private var reading = false

    private var help: Bool { reading || helpOnly }
    private var track: SpotifyTrack { player.track ?? .preview }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                if reading {
                    Button { reading = false } label: { icon("chevron.left") }
                        .accessibilityLabel("Back to settings")
                }
                Text(help ? "Help" : "Settings")
                    .font(.custom("Baskerville-BoldItalic", size: 34)).tracking(-1)
                    .padding(.leading, reading ? 0 : 10)
                Spacer()
                if !help {
                    Button { reading = true } label: { icon("questionmark") }
                        .accessibilityLabel("Help").help("Help")
                }
                Button { dismiss() } label: { icon("xmark") }
                    .accessibilityLabel("Done").keyboardShortcut(.cancelAction)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 14).padding(.vertical, 10)
            if !help {
                Picker("Settings section", selection: $player.settingsPage) {
                    ForEach(Player.SettingsPage.allCases, id: \.self) { page in
                        Text(page.rawValue).tag(page)
                    }
                }
                .labelsHidden().pickerStyle(.segmented).controlSize(.large)
                .padding(.horizontal, 24).padding(.bottom, 16)
            }
            ScrollView {
                Group {
                    if help {
                        instructions
                    } else {
                        switch player.settingsPage {
                        case .display: DisplaySettings(player: player)
                        case .record: controls
                        case .lyrics: lyrics
                        }
                    }
                }
                .padding(.horizontal, 24).padding(.bottom, 22)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }.id(help ? "help" : player.settingsPage.rawValue)
        }
        .foregroundStyle(Color.warmWhite).tint(.signal)
        .background {
            Color(white: 0.085).overlay {
                Image(decorative: "Paper").resizable().blendMode(.overlay).opacity(0.25)
            }.ignoresSafeArea()
        }
        .preferredColorScheme(.dark)
        #if os(macOS)
        .frame(width: 484, height: 572)
        #endif
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 14, weight: .semibold))
            .frame(width: 32, height: 32).background(.white.opacity(0.09), in: Circle())
            .frame(width: 44, height: 44).contentShape(Rectangle())
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 17) {
            preview
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Centre label").font(.headline)
                    Spacer()
                    Button("Reset record") {
                        design = .sunset
                        finish = .black
                    }.buttonStyle(.plain).font(.subheadline)
                        .disabled(design == .sunset && finish == .black)
                }
                HStack(spacing: 8) {
                    ForEach(LabelDesign.allCases) { style in
                        choice(style.title, selected: style == design) {
                            RecordLabel(song: track, palette: player.palette, size: 46, design: style)
                        } action: { design = style }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Vinyl colour").font(.headline)
                HStack(spacing: 8) {
                    ForEach(VinylFinish.allCases) { colour in
                        choice(colour.title, selected: colour == finish) {
                            Circle().fill(colour.swatch.gradient)
                                .overlay { Circle().stroke(.white.opacity(0.3), lineWidth: 1) }
                                .frame(width: 22, height: 22)
                        } action: { finish = colour }
                    }
                }
            }
            Text("Select a vinyl layout in Display to see your record on the player.")
                .font(.subheadline).foregroundStyle(.white.opacity(0.68))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var lyrics: some View {
        VStack(alignment: .leading, spacing: 14) {
            if player.showingLyrics, let song = player.track {
                LyricsView(player: player, song: song, compact: true, showInfo: false, monitor: true)
                    .padding(.horizontal, 18)
                    .frame(height: 128)
                    .background(LinearGradient(colors: [player.palette.shade.opacity(0.67),
                                                       player.palette.light.opacity(0.22)],
                                               startPoint: .leading, endPoint: .trailing))
                    .clipShape(RoundedRectangle(cornerRadius: 15))
            } else if player.track != nil {
                Button { player.showingLyrics = true } label: {
                    Label("Show lyrics to check timing", systemImage: "quote.bubble")
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                }.buttonStyle(.plain)
            }
            LyricTimingEditor()
            Divider()
            VStack(alignment: .leading, spacing: 5) {
                Toggle("Automatic lyrics", isOn: $automatic).font(.headline).toggleStyle(.switch)
                Text("When you open Lyrics, Side A sends the song title, artist, album and duration to LRCLIB. Saved files take priority.")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.68))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var preview: some View {
        GeometryReader { area in
            let size = min(260, area.size.width * 0.63)
            ZStack(alignment: .leading) {
                Color(white: 0.14)
                LinearGradient(colors: [player.palette.accent.opacity(0.15), player.palette.paper.opacity(0.32)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                VinylDisc(finish: finish)
                    .frame(width: size, height: size)
                    .clipShape(Circle().scale(0.951))
                    .shadow(color: .black.opacity(0.72), radius: 11, x: -4, y: 8)
                    .overlay {
                        RecordLabel(song: track, palette: player.palette, size: size * 0.335, design: design)
                        Image("Spindle").resizable().frame(width: size * 0.024, height: size * 0.024)
                    }
                    .position(x: area.size.width - size * 0.335, y: area.size.height / 2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(design.title).font(.custom("Baskerville-BoldItalic", size: 31))
                    Text("\(finish.title) vinyl").font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.81))
                }.lineLimit(1).minimumScaleFactor(0.65)
                    .frame(width: area.size.width * 0.4, alignment: .leading).padding(.leading, 16)
            }
        }
        .frame(height: 119)
        .clipShape(RoundedRectangle(cornerRadius: 15))
        .accessibilityHidden(true)
    }

    private func choice<Content: View>(_ title: String, selected: Bool, @ViewBuilder content: () -> Content,
                                       action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                content()
                Text(title).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.vertical, 8).frame(maxWidth: .infinity)
            .background(.white.opacity(selected ? 0.12 : 0.045), in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(selected ? Color.signal : .clear, lineWidth: 1.7)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var instructions: some View {
        VStack(alignment: .leading, spacing: 20) {
            #if os(macOS)
            tip("music.note", "Connect Spotify", "Play a track in the Spotify desktop app, then return here. If access is blocked, open System Settings → Privacy & Security → Automation and allow Side A to control Spotify.")
            tip("playpause.fill", "Move the needle", "Drag the end of the arm over the grooves to play. Return it to the rest to pause. You can also click the record or press Space. The silent preview lets you try this without music.")
            #else
            tip("music.note", "Connect Spotify", "Tap Connect Spotify and follow the setup steps. Play a song in Spotify, then come back here. Spotify requires Premium and an active device for playback controls.")
            tip("playpause.fill", "Move the needle", "Drag the end of the arm over the grooves to play. Return it to the rest to pause. You can also tap the record. The preview is silent.")
            #endif
            tip("rectangle.split.2x1", "Choose a layout", "Open Settings → Display. Cover + lyrics leaves just the sleeve and words. Pick any preset, then change the title, progress, controls or background. Tap or move the pointer to reveal hidden controls.")
            tip("waveform", "Match your speakers", "In Settings → Lyrics, select Sonos. If you hear the words first, choose Earlier. If you see them first, choose Later. Adjustments affect lyrics alone. Choose Standard when you switch back. Each profile is saved on this device.")
            tip("opticaldisc", "Change the record", "Open the sliders at the top left and select Record to pick a label and vinyl colour. Your choices stay on this device. Each label takes its colours from the album cover.")
            tip("metronome", "Set the speed", "The record aims for 12 turns per song. Select RPM and tap four beats to match the music. This changes the animation only. A new track restores automatic speed.")
            tip("quote.bubble", "Follow the words", "Select the speech bubble to read lyrics beside the record or below it in portrait. Each line lifts into focus as the song plays. For plain text, Side A estimates the timing. Pause to hold a line or select the bubble again to see the cover.")
            tip("doc", "Use your own lyrics", "Choose Import lyrics to add a timed .lrc or plain .txt file. Use the ••• menu in Lyrics to replace or remove a saved copy. Files stay on this device.")
            tip("hand.raised", "Your privacy", "Automatic lookup sends song details to LRCLIB only while Lyrics is open. Your Spotify login and saved files stay private. Turn off Automatic lyrics in Settings to use local files alone.")
            Divider()
            Link(destination: URL(string: "https://github.com/rileyloader7/side-a-vinyl")!) {
                Label("Side A on GitHub", systemImage: "arrow.up.right.square")
                    .font(.headline).foregroundStyle(Color.warmWhite)
            }
        }.padding(.top, 8)
    }

    private func tip(_ icon: String, _ title: String, _ body: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon).font(.system(size: 17)).foregroundStyle(Color.signal)
                .frame(width: 24, height: 21).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(body).font(.body).lineSpacing(2).foregroundStyle(.white.opacity(0.74))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
