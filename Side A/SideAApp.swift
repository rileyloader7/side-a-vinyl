import SwiftUI

@main
struct SideAApp: App {
    @StateObject private var player = Player()

    var body: some Scene {
        #if os(macOS)
        Window("Side A", id: "turntable") {
            PlayerView(player: player)
                .frame(minWidth: 720, minHeight: 460)
                .ignoresSafeArea()
                .background(WindowDrag())
        }
        .defaultSize(width: 976, height: 590)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { player.showingSettings = true }
                    .keyboardShortcut(",", modifiers: .command)
            }
            CommandGroup(after: .toolbar) {
                Button("Customise Record…") { player.showingSettings = true }
            }
            CommandGroup(replacing: .help) {
                Button("Side A Help") { player.showingHelp = true }
                    .keyboardShortcut("?", modifiers: .command)
            }
        }
        #else
        WindowGroup { PlayerView(player: player) }
        #endif
    }
}

#if os(macOS)
private struct WindowDrag: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            view.window?.isMovableByWindowBackground = true
            view.window?.titlebarAppearsTransparent = true
        }
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}
#endif

struct PlayerView: View {
    @ObservedObject var player: Player
    @Environment(\.scenePhase) private var phase

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            if size.width > size.height * 1.08 {
                let panelWidth = max(min(size.width * 0.38, 520), min(300, size.width * 0.5))
                HStack(spacing: 0) {
                    Turntable(player: player)
                    TrackPanel(player: player, horizontal: true)
                        .frame(width: panelWidth)
                }
            } else {
                let panelHeight = max(size.height * 0.40, min(size.height * 0.48, 320))
                VStack(spacing: 0) {
                    Turntable(player: player)
                    TrackPanel(player: player, horizontal: false)
                        .frame(height: panelHeight)
                }
            }
        }
        .overlay(alignment: .topLeading) {
            Button { player.showingSettings = true } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Color.warmWhite.opacity(0.88))
                    .frame(width: 34, height: 34)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay { Circle().stroke(.white.opacity(0.1), lineWidth: 0.8) }
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("Settings").help("Settings")
            #if os(macOS)
            .padding(.leading, 12).padding(.top, 32)
            #else
            .padding(.leading, 12).padding(.top, 2)
            #endif
        }
        .background { RoomLight(palette: player.palette) }
        .preferredColorScheme(.dark)
        .task(id: player.refreshKey) {
            #if os(macOS)
            if CommandLine.arguments.contains("--preview") { return }
            #else
            guard phase == .active else { return }
            #endif
            await player.observePlayback()
        }
        .onChange(of: phase) { _, state in
            #if os(iOS)
            player.refreshKey = UUID()
            #else
            if state == .active { player.refreshKey = UUID() }
            #endif
        }
        #if os(iOS)
        .sheet(isPresented: $player.showingConnection) { ConnectionView(player: player) }
        #endif
        .sheet(isPresented: $player.showingSettings) { PlayerSettings(player: player) }
        .sheet(isPresented: $player.showingHelp) { PlayerSettings(player: player, helpOnly: true) }
        .sheet(isPresented: $player.showingLyrics) { LyricsView(player: player) }
        .sheet(isPresented: $player.showingSpeed) { SpeedView(player: player) }
        .alert("Playback", isPresented: Binding(get: { player.message != nil }, set: { if !$0 { player.message = nil } })) {
            Button("OK", role: .cancel) { player.message = nil }
        } message: { Text(player.message ?? "") }
        .sheet(isPresented: $player.showingDetails) { TrackDetails(player: player) }
    }
}
