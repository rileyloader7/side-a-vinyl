import SwiftUI

enum MainArtwork: String, CaseIterable { case record, cover, words }
enum RoomStyle: String, CaseIterable { case album, dim, black }
enum LyricSize: String, CaseIterable {
    case small, regular, large
    var scale: CGFloat {
        switch self {
        case .small: return 0.82
        case .regular: return 1
        case .large: return 1.18
        }
    }
}

/// All layouts share the same independent controls. Choosing a preset simply
/// applies its values, so users can start from any preset and edit it.
struct DisplayPreferences: DynamicProperty {
    @AppStorage("mainArtwork") var artwork: MainArtwork = .record
    @AppStorage("showTrackInfo") var info = true
    @AppStorage("showControls") var controls = true
    @AppStorage("showTimeline") var timeline = true
    @AppStorage("showTimeLabels") var timeLabels = true
    @AppStorage("roomStyle") var room: RoomStyle = .album
    @AppStorage("lyricSize") var typeSize: LyricSize = .regular

    var hasDetails: Bool { info || timeline || controls }

    // Hiding Lyrics from a lyrics-only layout shows the cover until the
    // listener brings the words back. Keep the stored artwork choice intact.
    func visibleArtwork(lyrics: Bool) -> MainArtwork {
        !lyrics && artwork == .words ? .cover : artwork
    }

    func apply(_ preset: DisplayPreset) {
        artwork = preset.artwork
        info = preset.details
        controls = preset.details
        timeline = preset.details
        timeLabels = true
    }
}

enum DisplayPreset: String, CaseIterable, Identifiable {
    case classic = "Classic"
    case singAlong = "Vinyl + lyrics"
    case sleeve = "Cover + lyrics"
    case vinyl = "Vinyl only"
    case cover = "Cover only"
    case words = "Lyrics only"

    var id: Self { self }
    var artwork: MainArtwork {
        switch self {
        case .classic, .singAlong, .vinyl: return .record
        case .sleeve, .cover: return .cover
        case .words: return .words
        }
    }
    var lyrics: Bool { self == .singAlong || self == .sleeve || self == .words }
    var details: Bool { self == .classic }
}

struct DisplaySettings: View {
    @ObservedObject var player: Player
    private var display = DisplayPreferences()

    private var artwork: Binding<MainArtwork> {
        Binding(get: { display.visibleArtwork(lyrics: player.showingLyrics) },
                set: { display.artwork = $0 })
    }

    private var progress: Binding<Int> {
        Binding(get: { display.timeline ? (display.timeLabels ? 2 : 1) : 0 }, set: { value in
            display.timeline = value != 0
            display.timeLabels = value == 2
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Layout").font(.headline)
                Spacer()
                Button("Reset display") {
                    choose(.classic)
                    display.room = .album
                    display.typeSize = .regular
                }.buttonStyle(.plain).font(.subheadline)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 9), count: 3), spacing: 9) {
                ForEach(DisplayPreset.allCases) { preset in
                    tile(preset)
                }
            }
            if !display.controls {
                #if os(macOS)
                hint("Move the pointer to reveal controls. Press ⌘, to open Settings.")
                #else
                hint("Tap the screen to reveal controls and Settings.")
                #endif
            }
            VStack(spacing: 10) {
                option("Lyrics", isOn: $player.showingLyrics)
                option("Song title and artist", isOn: display.$info)
                option("Playback controls", isOn: display.$controls)
            }
            .toggleStyle(.switch).font(.body.weight(.medium))
            row("Progress") {
                Picker("Progress", selection: progress) {
                    Text("Off").tag(0)
                    Text("Bar").tag(1)
                    Text("Bar + time").tag(2)
                }
            }
            row("Artwork") {
                Picker("Artwork", selection: artwork) {
                    Text("Vinyl").tag(MainArtwork.record)
                    Text("Cover").tag(MainArtwork.cover)
                    if player.showingLyrics { Text("None").tag(MainArtwork.words) }
                }
            }
            row("Background") {
                Picker("Background", selection: display.$room) {
                    Text("Album").tag(RoomStyle.album)
                    Text("Dim").tag(RoomStyle.dim)
                    Text("Black").tag(RoomStyle.black)
                }
            }
            row("Lyric size") {
                Picker("Lyric size", selection: display.$typeSize) {
                    Text("Small").tag(LyricSize.small)
                    Text("Regular").tag(LyricSize.regular)
                    Text("Large").tag(LyricSize.large)
                }
            }
            hint("Side A saves your layout on this device. Manage automatic lookup in Lyrics.")
        }
    }

    private func option(_ title: String, isOn: Binding<Bool>) -> some View {
        #if os(macOS)
        HStack {
            Text(title)
            Spacer()
            Toggle(title, isOn: isOn).labelsHidden()
        }
        #else
        Toggle(title, isOn: isOn)
        #endif
    }

    private func row<Content: View>(_ title: String, @ViewBuilder picker: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold))
            picker().pickerStyle(.segmented).labelsHidden().frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(.white.opacity(0.68))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func choose(_ preset: DisplayPreset) {
        display.apply(preset)
        player.showingLyrics = preset.lyrics
    }

    private func tile(_ preset: DisplayPreset) -> some View {
        let selected = artwork.wrappedValue == preset.artwork && player.showingLyrics == preset.lyrics &&
            display.info == preset.details && display.controls == preset.details &&
            display.timeline == preset.details && (!preset.details || display.timeLabels)
        return Button { choose(preset) } label: {
            VStack(spacing: 5) {
                PresetArt(player: player, preset: preset).frame(height: 56)
                Text(preset.rawValue).font(.caption.weight(.semibold))
                    .lineLimit(1).minimumScaleFactor(0.76)
                    .padding(.bottom, 8)
            }
            .frame(maxWidth: .infinity)
            .background(.white.opacity(selected ? 0.13 : 0.06))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(selected ? Color.signal : .clear, lineWidth: 1.8)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(preset.rawValue)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct PresetArt: View {
    @ObservedObject var player: Player
    let preset: DisplayPreset
    @AppStorage("vinylFinish") private var finish: VinylFinish = .black

    var body: some View {
        GeometryReader { area in
            let side = min(area.size.width * 0.40, 41)
            ZStack {
                LinearGradient(colors: [player.palette.light.opacity(0.62), player.palette.shade.opacity(0.75)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                HStack(spacing: 7) {
                    if preset.artwork == .record {
                        VinylDisc(finish: finish)
                            .frame(width: side, height: side)
                            .clipShape(Circle().scale(0.95))
                            .overlay {
                                Circle().fill(player.palette.paper).frame(width: side * 0.34)
                                Circle().fill(player.palette.accent).frame(width: side * 0.12)
                            }
                    } else if preset.artwork == .cover {
                        SleeveArt(player: player).frame(width: side, height: side)
                            .clipShape(RoundedRectangle(cornerRadius: 3))
                    }
                    if preset.lyrics {
                        let span = preset.artwork == .words ? side * 1.35 : side * 0.80
                        VStack(alignment: .leading, spacing: 4) {
                            Capsule().fill(.white.opacity(0.33)).frame(width: span * 0.8, height: 3)
                            Capsule().fill(.white).frame(width: span, height: 4)
                            Capsule().fill(.white.opacity(0.42)).frame(width: span * 0.65, height: 3)
                        }
                    } else if preset == .classic {
                        VStack(spacing: 4) {
                            SleeveArt(player: player).frame(width: side * 0.59, height: side * 0.59)
                                .clipShape(RoundedRectangle(cornerRadius: 3))
                            Capsule().fill(.white).frame(width: side * 0.68, height: 2)
                            Circle().fill(.white).frame(width: 5)
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
