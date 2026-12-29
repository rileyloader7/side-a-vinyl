# Side A

A SwiftUI turntable for macOS and iPhone that follows Spotify. Start a song in Spotify, switch to Side A and watch the tonearm travel across the record. Each track gets its own printed label and a color palette drawn from its album cover.

<img src="Docs/Preview.png" alt="The silent preview on iPhone with Pacific Light on the player and the tonearm parked" width="265" align="right">

### Use the turntable

- **Drop the needle.** Drag the cartridge onto the record to resume the active song. Return it to the rest to pause. Dropping the needle preserves the current playback position.
- **Choose a speed.** Tap the RPM readout. Automatic speed aims for twelve rotations over the length of the song. Tap along to four beats to set a tempo for the current song. The animation makes one turn every 32 beats, with both modes limited to 2–5 RPM. Audio speed never changes.
- **Read along.** Tap the speech bubble to import timed lyrics from an LRC file or plain text from a TXT file. The current line follows playback. Use the menu to replace or remove the local copy. Bring your own lyrics. Side A doesn't retrieve them from Spotify.
- **Try it offline.** The silent preview includes a fictional sleeve and sample lyrics for “Pacific Light”. Drag the arm or press Play to start its clock. On Mac, launch with the argument `--preview` to keep Spotify disconnected.

<br clear="right">

## Build

Open `Side A.xcodeproj` in Xcode. Choose the **Side A** scheme and a Mac or iPhone destination, then press **⌘R**. The deployment targets are macOS 14 and iOS 17. The project uses Apple frameworks with no package dependencies. Built with Xcode 27.2.

### Mac

Use **Spotify Desktop** on the same Mac. Grant Automation access when macOS asks. Side A uses Spotify’s scripting dictionary for the current track, position, play and pause. The web player alone won't work. If needed, review **System Settings → Privacy & Security → Automation**.

### iPhone

1. In **Signing & Capabilities**, select your own team. Use a unique bundle ID if the default is unavailable. Pick your paired phone and run the app. See [Apple’s device guide](https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices).
2. In the [Spotify Developer Dashboard](https://developer.spotify.com/dashboard), create a personal Web API app. Register the exact redirect URI `sidea-vinyl-login://callback`. Add your iOS bundle ID if prompted.
3. Tap **Connect Spotify** on iPhone, paste the **Client ID** and authorize your account. Keep the client secret private. Use the same account to start a song on an active Spotify device.
4. Return to Side A. The app checks the current song while in the foreground. A change can take a few seconds to appear.

Spotify requires [Premium for personal app owners](https://developer.spotify.com/personal/documentation/web-api/concepts/access-tiers) and for [remote playback control](https://developer.spotify.com/personal/documentation/web-api/reference/start-a-users-playback). A source checkout uses your own Spotify app registration. No shared client credentials are provided.

## Data and permissions

The iPhone app uses OAuth with PKCE. It requests `user-read-currently-playing` and `user-modify-playback-state`. The second permission lets the arm and play button pause and resume the active device. Tokens stay in Keychain. Use the ••• menu to disconnect. [Manage Spotify account permissions](https://www.spotify.com/account/apps/).

The player loads cover images directly from Spotify. Imported lyrics stay on the device and are associated with the current track. There is no backend or analytics service. Neither live music nor Spotify album covers are included in this repository.

## Tests

On a Mac with Xcode installed, run `Tests/check.sh` for offline checks of tonearm movement, speed limits, tap tempo, the playback clock and silent transport. To check lyrics, open the preview, start playback, tap the quotation mark and watch the active line move. Pause and verify that the highlighted line stops.

## License and attribution

The source is available under the [MIT License](LICENSE). The Spotify mark in `SpotifyMark.imageset` is an unmodified [Spotify brand asset](https://developer.spotify.com/images/guidelines/design/2024-spotify-logo-icon.zip) used for attribution. Spotify’s logo, service and catalog content remain subject to [Spotify’s guidelines](https://developer.spotify.com/personal/documentation/design) and their respective owners’ rights. The preview sleeve is an original AI-generated illustration. This project is independent of Spotify.
