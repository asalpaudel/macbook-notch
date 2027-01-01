<p align="center"><img src="Resources/Brand.svg" width="112" alt="MacBook Notch waveform icon"></p>

# MacBook Notch

MacBook Notch is a free, open-source macOS menu bar app that turns the camera notch into a Dynamic Island-style panel. Hover to control Spotify or Apple Music, drop files for later, take a quick note or check your next meeting. On a display without a camera cutout, the panel opens from the top center.

**[Download the latest DMG](https://github.com/asalpaudel/macbook-notch/releases/latest) · [User guide](docs/Guide.md) · [Report an issue](https://github.com/asalpaudel/macbook-notch/issues)**

Built with SwiftUI and AppKit. Runs on Apple silicon and Intel Macs with macOS 14 Sonoma or later. No subscription, analytics or account required.

<p align="center">
  <img src="docs/demos/music.gif" width="724" alt="Compact playback expands into Music and the next three songs, then collapses to a single timed lyric.">
</p>

**See it in action** · [File drops](docs/Guide.md#file-drops) · [Notifications and notes](docs/Guide.md#notifications-and-notes)

These previews show MacBook Notch 0.4.0 with fictional data.

<details>
<summary>Watch file drops, notifications and notes</summary>

**Drop an image and choose what happens next**

![The three drop targets and the image actions panel](docs/demos/drop.gif)

**Preview a notification and check off a task**

![A sample message and a checklist in Notes](docs/demos/notes.gif)

</details>

## Install

1. Download the **.dmg** under **Assets** on the [release page](https://github.com/asalpaudel/macbook-notch/releases/latest). Quit any older copy from its menu bar icon.
2. Open the disk image, drag **MacBook Notch** onto **Applications**, then eject the disk.
3. Open **MacBook Notch** from Applications. Look for the waveform in the menu bar. The app runs without a Dock icon.
4. Hover over the top center of your screen. Click the waveform for **Settings → General → Launch at login**.

**First launch** — The 0.4.1 community build is locally signed and has no Apple notarization. macOS may block it. Check the release and read [Apple’s guidance for your specific alert](https://support.apple.com/en-us/102445). Only proceed if you trust the source. Managed Macs may require administrator approval. For updates, quit the app and replace it with the latest download.

To check the downloaded disk image, save the matching `.sha256` file in the same directory and run `shasum -a 256 -c MacBook-Notch-0.4.1.dmg.sha256` there. This checks file integrity. It cannot verify publisher identity.

## Explore the notch

| Area | What you can do |
| --- | --- |
| **Music** | Detect Spotify or Apple Music, seek, swipe with two fingers to skip tracks, switch outputs, set a sleep timer, see album colors, click the song to open its player and follow timed lyrics. |
| **Shelf** | Drop files, folders, text or links. Drop on Actions to convert, compress, archive or copy files. Switch shelves, pin destinations, send via AirDrop and collect screenshots. Right-click for ZIP, image conversion, compression, background removal and text extraction. |
| **Notes** | Search, use checklists, float a sticky note, import or export an Apple Note, protect a note with Touch ID or read a script from the teleprompter. |
| **Clips** | Opt into temporary text and image clipboard history. Filter by type, search text in images, pin a clip or send an image to Shelf. |
| **Today** | Manage local to-dos or Apple Reminders, join a meeting and run focus or countdown timers. |
| **Live activities** | Check current playback, transfers, timers and meetings from the menu bar. Get an alert when charging reaches 100%. |

Press **⌘K** with the notch focused to search, run a quick action or convert units like `10 km to mi`. **⌘1–5** follow your tab order. **Escape** closes the panel. Set click and swipe actions in **Tabs & gestures**. Choose **Appearance** for draggable widgets, per-app rules, wallpaper accents, motion presets, the Minimal layout, full-screen hiding and per-display sizing.

**Switching Spaces** — The notch stays anchored while moving between desktops and full-screen apps. To use standard window behavior, turn off **Settings → Appearance → Keep notch visible when switching Spaces**. This feature uses an undocumented macOS API that may change in future versions.

**Volume and brightness** — In **Settings → General**, turn on **Show volume and brightness in the notch**. Supported keyboard presses include mute and Shift–Option fine adjustments. This optional feature requires Accessibility on earlier macOS versions. On macOS 27.3 and later, System & App Protection Override can grant control of the entire Mac and access to all data and keystrokes. Keep the default macOS indicators to avoid granting that access. See [supported devices and fallback behavior](docs/Guide.md#keyboard-indicators).

**Lyrics** follows playback with a local LRC file or optional [LRCLIB](https://lrclib.net/docs) lookup. Auto-sync for Spotify is off by default. When enabled, opening Lyrics or showing the optional compact lyric during playback sends the title and artist to LRCLIB for each song.

**Up Next** shows Apple Music playlist order or your signed-in Spotify queue. Click a playable row to start that song in the desktop player. For optional Spotify queue access, see [Settings → Advanced](docs/Guide.md#spotify-queue). The list icon beside the source picker stays available after setup. If prompted, sign in there and look for **Saved in Keychain** in Settings → Music before restarting. **Settings → Music → Disconnect Spotify** removes the saved session. Standard playback controls work without developer setup.

## Privacy and performance

- Notes, tasks and file references stay on your Mac. Clearing Shelf leaves original files in place. Clipboard history stays in memory until you turn it off or quit. Sensitive content can still be captured when collection is on.
- Desktop music control uses Automation. Calendar, Reminders, screen recording and experimental notification mirroring have separate permissions. Review **Settings → Permissions**. Optional services, data locations and protected-note recovery limits are covered in the [guide](docs/Guide.md).
- The default waveform uses Core Animation. Live frequency analysis and the experimental per-app volume mixer use system audio only when enabled or in use. Both require macOS 14.2 or later. The mixer needs a compatible stereo output. Use **Reset all** to restore normal routing.
- **Settings → General → Resource usage** shows CPU and memory while open. Idle mode slows background checks. Playback and audio device notifications reduce polling. Artwork uses small thumbnails, image history has a memory budget and Low Power Mode requests a lower waveform frame rate. Reduce Motion keeps the waveform still.

## Build from source

Use Swift 6 and a recent macOS SDK. No third-party packages are required.

```sh
./test.sh
./build.sh
open "dist/MacBook Notch.app"
```

`./build.sh` builds for the current Mac. `./release.sh` builds a universal DMG and checksum. Run `Scripts/VerifyRelease.sh` to mount the image read-only and check the package. See the [packaging instructions](docs/Guide.md#packaging) for Developer ID signing and notarization.

## License

[MIT](LICENSE). You can use, modify and redistribute MacBook Notch for free. Keep the copyright and license notice with copies.
