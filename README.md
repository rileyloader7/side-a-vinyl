# Side A

A SwiftUI turntable for macOS and iPhone that follows Spotify. Start a song in Spotify, switch to Side A and watch the tonearm travel across the record. Each track gets its own printed label and a color palette drawn from its album cover.

<p align="center">
  <img src="Docs/Lyrics.png" alt="A spinning record beside the current lyric in the silent preview" width="772">
</p>

## Choose what stays on screen

Open the sliders at the top left and choose **Display**. Try **Cover + lyrics** for an uninterrupted view of the album and words. Tap the screen on iPhone or move the pointer on Mac to show the controls for three seconds.

<p align="center">
  <img src="Docs/Cover-Lyrics.png" alt="Cover and lyrics in landscape, with the title, progress and controls hidden" width="772">
</p>

Start with **Classic**, **Vinyl + lyrics**, **Cover + lyrics**, **Vinyl only**, **Cover only** or **Lyrics only**. Then change the artwork, title and artist, lyrics or playback controls independently. Set **Progress** to **Off**, **Bar** or **Bar + time**. You can also change the background and lyric size. Side A saves the layout on this device. **Reset display** restores Classic and leaves your record design and lyric timing intact.

## Match the lyrics to your speakers

Open **Settings → Lyrics** (**⇧⌘T** on Mac). With lyrics visible, the preview follows the current song.

1. Choose **Sonos** when you play through those speakers. It starts the lyrics **0.5 seconds earlier**. This is a starting point to fine-tune by ear.
2. If you hear a line first, tap **Earlier**. If you see it first, tap **Later**. Each tap shifts the words by **0.1 seconds**. The slider spans five seconds in either direction. Only the displayed lyrics move.
3. Choose **Standard** when you switch back. Both profiles remember their own adjustment on this device. **Reset** sets the selected profile to zero.

Choose the profile manually. Side A estimates the age of Spotify’s position reports, but it can’t measure the sound reaching your speakers. Use a track with timed lyrics for calibration. Estimated lines may drift even after an adjustment.

<p align="center">
  <img src="Docs/Lyrics-Portrait.png" alt="The spinning record above the animated lyrics on iPhone" width="235">
  &nbsp;&nbsp;
  <img src="Docs/Display.png" alt="Display settings with Cover + lyrics selected" width="235">
  &nbsp;&nbsp;
  <img src="Docs/Timing.png" alt="A live lyric preview with Sonos set to half a second earlier" width="235">
</p>

### Use the turntable

- **Drop the needle.** Drag the cartridge onto the record to resume the active song. Return it to the rest to pause. Dropping the needle preserves the current playback position. You can also tap the record or press Space on Mac. If you tap rapidly, Side A follows your last choice and filters out delayed Spotify replies.
- **Choose a speed.** Tap the RPM readout. Automatic speed aims for twelve rotations over the length of the song. Tap along to four beats to set a tempo for the current song. The animation makes one turn every 32 beats, with both modes limited to 2–5 RPM. Audio speed never changes.
- **Read along.** Select the speech bubble to show lyrics beside the spinning record or below it in portrait. Each phrase lifts into focus as the previous one fades. Playback controls the words, so swiping and scrolling leave them in place. Pause to hold a phrase. With Reduce Motion enabled, the words change in place and the lighting stays still. Select the bubble again to bring back the large cover. On Mac, **⌘L** toggles lyrics and **Esc** hides them.
- **Find lyrics.** Side A looks for lyrics on [LRCLIB](https://lrclib.net/docs) and updates them as the song changes. When only plain text is available, **Estimated timing** means the app divides the song’s duration among the phrases by length. The words may drift from the vocals. Some recordings have no matching lyrics. Import a timed LRC or plain TXT file from the ••• menu if you have one. A saved copy always takes priority.
- **Make it yours.** Open **Settings → Record** to preview four centre labels and four vinyl colours. Your design is saved on this device. Select **?** for Help. On Mac, **⌘,** and **View → Customise Record** also open Settings.
- **Try it offline.** The silent preview includes a fictional sleeve and sample lyrics for “Pacific Light”. Drag the arm or press Play to start its clock. On Mac, launch with the argument `--preview` to keep Spotify disconnected.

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

The player loads cover images directly from Spotify. If you leave lyrics on, the layout reopens with lyrics visible. While the Lyrics view is open, automatic lookup sends the song title, artist, album and duration to [LRCLIB](https://lrclib.net/docs). No Spotify credentials or audio are sent to the lyrics service. Results are cached temporarily in memory. Turn off **Settings → Lyrics → Automatic lyrics** to use local files alone. Imported files stay on the device. The silent preview uses built-in text and skips online lookup.

Side A runs without its own server or analytics. No live music, Spotify album covers or third-party lyrics are bundled with the project.

## Tests

On a Mac with Xcode installed, run `Tests/check.sh` for offline checks of tonearm movement, speed, the playback clock, position report age, lyric timing profiles, offset limits, rapid commands, delayed Spotify replies and error recovery. The lyrics tests simulate HTTP replies and check matching, retry delays, local file priority, timestamps, rapid changes, seeks, estimated timing and Reduce Motion. To check the layout, start the silent preview and enable Lyrics while the record spins. Verify that the current line stays centred when the window changes size or the phone rotates. Return the arm to its rest and verify that the line, playback clock and record stop together. Try Cover + lyrics, let the controls fade, then reveal them and open Lyric Timing. Switch between Standard and Sonos to verify that adjustments persist independently.

## License and attribution

The source is available under the [MIT License](LICENSE). The Spotify mark in `SpotifyMark.imageset` is an unmodified [Spotify brand asset](https://developer.spotify.com/images/guidelines/design/2024-spotify-logo-icon.zip) used for attribution. Spotify’s logo, service and catalog content remain subject to [Spotify’s guidelines](https://developer.spotify.com/personal/documentation/design) and their respective owners’ rights. The preview sleeve is an original AI-generated illustration. This project is independent of Spotify.
