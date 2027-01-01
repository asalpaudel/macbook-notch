# MacBook Notch

A native SwiftUI and AppKit menu bar app for macOS 14 and later. It expands from the camera housing on hover. On other displays it draws a small black notch at the top center.

## Run locally

Use a Mac with Swift 6.0 or newer and the macOS SDK. The project uses only system frameworks.

```sh
./build.sh
open "dist/MacBook Notch.app"
```

The build script signs the app locally. This is a development build for your own Mac. There is no Developer ID signature or notarization.

Hover for 200 ms to expand. Move away for 400 ms to collapse, or click outside. Editing a note keeps the panel open. Use the menu bar rectangle to open the panel, start a note, preview an alert, change settings or quit. With the panel focused, use ⌘1 through ⌘5 to switch tabs, ⌘N for a note, and Escape to close. Settings can enable a global Control–Option–N shortcut.

## Features

- **Music** — Select Music or Spotify, or choose a browser from the source menu. The app stays connected to that source until you disconnect. The heart stores a local favorite. The waveform indicates playback and does not record audio. Artwork depends on the player. Spotify artwork loads from the URL supplied by Spotify.
- **Shelf** — Drag files, folders, images, links or text to the notch. Release on the left to keep them or on the right to open AirDrop. Drag a tile out to reuse it. Select a tile and press Space for Quick Look. Right-click for pinning and removal. Shake a Finder drag to open a floating basket with the same shelf.
- **Notes** — Write and search local notes. The formatting actions insert Markdown markers, checklist rows and file links. Click a checklist circle to toggle it. Use the corner arrows to expand the editor.
- **Clips** — Optional, memory-only clipboard history with search, pinning and one-click copying. The app skips common concealed and transient types. Other sensitive data can still be captured. Turning history off or quitting clears it.
- **Today** — See the next meeting, manage local tasks and run a focus timer. Scroll the task row to see additional tasks. A running timer can share the compact view with playback.

## Permissions and data

Music control uses macOS Automation. Browser support targets the first video or audio element in the active tab of Safari or Chrome and requires the browser to permit JavaScript from Apple Events. This browser capability has broader permissions than playback alone. Leave it disabled if you prefer to use a desktop player. Some sites restrict controls or lack a next button.

Calendar access is requested when you connect Calendar. The app reads today's non-all-day events and recognizes selected meeting links. It does not edit calendar events or sync local tasks to Reminders.

Battery, volume, output device, meeting and timer indicators run locally. Message previews are experimental and off by default. With Accessibility permission, the app checks visible Notification Center banners and filters for the enabled apps. It does not access message databases. Banner structure and localization vary. Some banners cannot be detected. Opening an alert launches the source app. Dismiss only hides the island preview. Native banners remain enabled. The menu's preview uses a sample message.

Notes, local favorites, shelf references, tasks and timer state live in `~/Library/Application Support/MacBook Notch/library.json`. This is a local, unencrypted file. File drops reference the originals. Raw text and image drops create files in the adjacent `Drops` directory. Clearing the shelf removes references and leaves files on disk. Use Settings → Show local files to manage them. No account, analytics or cloud sync is included.

## Development

- `Application` owns the menu bar lifecycle, settings and global shortcut.
- `Island` owns screen geometry, pointer timing, surface transitions and the nonactivating panel.
- `Core` holds the domain models and local state. Writes are debounced and atomic.
- `Features` contains the tab views and native note editor.
- `Integrations` isolates EventKit, Core Audio, IOKit, pasteboard, Apple Events and optional banner access.

Run `./test.sh` for Swift Testing checks. To render the actual views with fixture data, run the following in a logged-in macOS desktop session.

```sh
mkdir -p .build/previews
NOTCH_RENDER="$PWD/.build/previews" ./test.sh
```

## License

[MIT](LICENSE). You may use, change, sell and redistribute the software with the copyright and license notice included.
