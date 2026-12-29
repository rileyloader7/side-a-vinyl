import SwiftUI

@main
struct SideAApp: App {
    var body: some Scene {
        #if os(macOS)
        Window("Side A", id: "turntable") {
            PlayerView()
                .frame(minWidth: 720, minHeight: 460)
                .ignoresSafeArea()
                .background(WindowDrag())
        }
        .defaultSize(width: 976, height: 590)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        #else
        WindowGroup { PlayerView() }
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
    @StateObject private var player = Player()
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
        .sheet(isPresented: $player.showingLyrics) { LyricsView(player: player) }
        .sheet(isPresented: $player.showingSpeed) { SpeedView(player: player) }
        .alert("Playback", isPresented: Binding(get: { player.message != nil }, set: { if !$0 { player.message = nil } })) {
            Button("OK", role: .cancel) { player.message = nil }
        } message: { Text(player.message ?? "") }
        .sheet(isPresented: $player.showingDetails) { TrackDetails(player: player) }
    }
}
