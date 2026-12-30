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
                Button("Settings…") { player.openSettings() }
                    .keyboardShortcut(",", modifiers: .command)
            }
            CommandGroup(after: .toolbar) {
                Button(player.showingLyrics ? "Hide Lyrics" : "Show Lyrics") {
                    player.showingLyrics.toggle()
                }
                .keyboardShortcut("l", modifiers: .command)
                .disabled(player.track == nil && !player.showingLyrics)
                Button("Customise Display…") { player.openSettings() }
                Button("Customise Record…") { player.openSettings(.record) }
                Button("Lyric Timing…") { player.openSettings(.lyrics) }
                    .keyboardShortcut("t", modifiers: [.command, .shift])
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
        PlayerSurface(player: player)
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
        .sheet(isPresented: $player.showingSpeed) { SpeedView(player: player) }
        .alert("Playback", isPresented: Binding(get: { player.message != nil }, set: { if !$0 { player.message = nil } })) {
            Button("OK", role: .cancel) { player.message = nil }
        } message: { Text(player.message ?? "") }
        .sheet(isPresented: $player.showingDetails) { TrackDetails(player: player) }
    }
}
