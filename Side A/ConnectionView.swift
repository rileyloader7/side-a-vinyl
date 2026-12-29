#if os(iOS)
import SwiftUI

struct ConnectionView: View {
    @ObservedObject var player: Player
    @State private var client = ""
    @State private var copied = false
    @State private var signingIn = false
    @State private var issue: String?
    @Environment(\.dismiss) private var dismiss
    private let redirect = "sidea-vinyl-login://callback"

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Image("SpotifyMark").resizable().scaledToFit().frame(width: 34)
                        .padding(.vertical, 6).accessibilityLabel("Spotify")
                    if player.connected {
                        Text("Connected").font(.title.bold())
                        Text("Play a song in Spotify and return to Side A. Move the tonearm to resume or pause music on your active device.")
                            .foregroundStyle(.secondary)
                        Button("Open Spotify") { player.openSpotify() }
                            .buttonStyle(.borderedProminent).tint(.white).foregroundStyle(.black)
                        Button("Disconnect on this iPhone", role: .destructive) { player.disconnect() }
                        Link("Manage Spotify access ↗", destination: URL(string: "https://www.spotify.com/account/apps/")!)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Connect your player").font(.title.bold())
                        Text("See the current song and cover, then drag the tonearm to play or pause Spotify on your active device.")
                            .foregroundStyle(.secondary)
                        Divider()
                        Text("One-time setup").font(.title3.bold())
                        VStack(alignment: .leading, spacing: 8) {
                            Text("1. Open the Spotify dashboard with a Premium account. Create a personal app named Side A and select Web API.")
                            Link("Open developer dashboard ↗", destination: URL(string: "https://developer.spotify.com/dashboard")!)
                                .foregroundStyle(.orange)
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            Text("2. Add this redirect URI to the app and save it.")
                            Button {
                                UIPasteboard.general.string = redirect
                                copied = true
                            } label: {
                                HStack {
                                    Text(redirect).font(.system(.subheadline, design: .monospaced))
                                        .lineLimit(1).minimumScaleFactor(0.75)
                                    Spacer()
                                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                }
                                .foregroundStyle(.white).padding(14).background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                            }
                            .accessibilityLabel(copied ? "Redirect URI copied" : "Copy redirect URI")
                        }
                        VStack(alignment: .leading, spacing: 10) {
                            Text("3. Paste the Client ID from the app overview.")
                            TextField("Spotify Client ID", text: $client)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                                .font(.system(.body, design: .monospaced))
                                .keyboardType(.asciiCapable).submitLabel(.done)
                                .padding(13).background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
                            Text("Keep your client secret private. Side A never needs it.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        if let issue { Text(issue).font(.callout).foregroundStyle(.orange) }
                        Button {
                            issue = nil
                            signingIn = true
                            Task {
                                defer { signingIn = false }
                                do { try await player.connect(clientID: client) }
                                catch { issue = error.localizedDescription }
                            }
                        } label: {
                            Text(signingIn ? "Connecting…" : "Continue with Spotify")
                                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 7)
                        }
                        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                        .tint(.white).foregroundStyle(.black)
                        .disabled(signingIn || client.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(24)
            }
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.disabled(signingIn)
                }
            }
        }
        .onAppear { client = player.spotify.clientID }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(signingIn)
    }
}
#endif
