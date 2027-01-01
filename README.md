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

## Controls

- **Settings → Island** lets you enable launch at login, drag the five tabs into a different order, change the hover delay, shrink the playback wings or hide the notch over full-screen windows. Full-screen detection compares the frontmost window with the chosen display. It can also hide over borderless windows that cover the display.
- **Music** supports two-finger horizontal swipes. Swipe left over the player for the next track and right for the previous one. Swipe across the tab bar to change tabs. Keyboard shortcuts follow your chosen tab order. Use the source menu for Automatic, a specific app or Disconnect. Automatic checks running Spotify and Apple Music instances. An existing manual choice stays selected.
- **Playback details** use cover colors when available. Click the speech bubble to import a UTF-8 LRC file or send the track name and artist to [LRCLIB](https://lrclib.net/docs) for a one-time search. Click a timed line to seek. Lyrics last until the track changes. The list button shows Apple Music playlist order, which may differ from shuffle or manual queue edits. The [Spotify queue](https://developer.spotify.com/personal/documentation/web-api/reference/get-queue) needs a current access token with user-read-playback-state in Settings → Music. It stays in memory for the session. Playback controls work without this token.
- **Waveform** uses a playback animation by default. On macOS 14.2 or later, opt into [Core Audio capture](https://developer.apple.com/documentation/CoreAudio/capturing-system-audio-with-core-audio-taps) for six frequency bands while playing. The tap analyzes system output, including other apps. Audio samples are discarded. The notch stops the tap on pause, hide or screen lock.
- **Shelf** accepts files, folders, images, links and text. Drop on the right for AirDrop. Drag a tile out, double-click for Quick Look or right-click to pin, copy to a folder, compress an image to JPEG, remove its background or extract text. Image tools save new files and use local frameworks. The down arrow downloads a direct HTTPS link. Progress covers downloads and copies started here. Folders and unknown download sizes show an activity indicator. Shake a Finder drag for the floating basket. Screenshot collection uses Spotlight to watch for new, indexed screenshots after you enable it.
- **Notes** supports search, checklists, file links and basic syntax highlighting in backticks and fenced code. Float an editable sticky note with the window button. The import button copies the selected unprotected Apple Note as plain text. The export button creates a new Apple Note. Changes to these copies are independent.
- **Protected notes** use Touch ID in the app and AES-GCM for the saved title and body. The key is in the login Keychain. You need that key and working Touch ID to reopen the note. Closing the notch or switching tabs relocks it. Remove protection in the editor before exporting, floating or deleting a protected note. Protection cannot recall earlier plaintext copies or backups.
- **Clips** stores optional clipboard history in memory. The app skips common concealed and transient types. Other sensitive data can still be captured. Turning history off or quitting clears it.
- **Today** shows the next meeting and a focus timer. To include Google Calendar, [connect the account in macOS](https://support.apple.com/guide/calendar/add-calendars-and-calendar-accounts-icl4308d6701/mac), enable Calendars, then choose a calendar in Settings. The list button switches between local tasks and Apple Reminders. In Reminders mode, adding writes to your default list and completing an item updates Reminders. Existing local tasks stay local. Scroll the task row to see more items.
- **AirPods** battery reporting is optional. Settings displays the levels macOS publishes for connected headphones. Some devices omit individual earbuds or the case. A connection can show a brief battery readout. The app leaves system volume feedback to macOS.
- **Incoming calls** are experimental. Enable the option under banner mirroring and grant Accessibility. The app looks for a small visible Notification Center window with English incoming-call labels and both call buttons. It checks the buttons again before sending your click. Unsupported calls must be handled in the original app.

## Developer activity

Open Developer activity from the menu bar or the terminal icon in Today. Refresh lists your local listening TCP ports. Copy an address or open a known HTTP server. No ports are probed or processes stopped.

The bundled helper reports the latest local state per tool. Run it from the project root as a wrapper, or use its absolute path in your own hooks.

```sh
activity="$PWD/dist/MacBook Notch.app/Contents/Resources/notch-activity"
"$activity" build swift build
"$activity" codex codex
"$activity" claude claude
```

The wrapper passes through the command’s output and exit status. Wrapping an interactive session tracks its lifetime. For task-level activity, invoke the helper with `codex start` or `claude start` at prompt submission and `done` or `fail` in place of `start` at completion. Build events accept the same verbs. Hook events without a process expire after one hour. The helper stores status and process ID under the app’s Activity folder. It does not store prompts or command arguments or edit any tool configuration.

## Permissions and data

Music control uses macOS Automation. Browser support targets the first video or audio element in the active tab of Safari or Chrome and requires the browser to permit JavaScript from Apple Events. This browser capability has broader permissions than playback alone. Leave it disabled if you prefer to use a desktop player. Some sites restrict controls or lack a next button.

Calendar access is requested when you connect Calendar. The app reads today's non-all-day events and recognizes selected meeting links. Calendar events are read-only. Apple Reminders uses separate permission.

Battery, output device, meeting and timer indicators run locally. macOS handles system volume feedback. The Music tab controls the selected player’s volume. Message previews are experimental and off by default. With Accessibility permission, the app checks visible Notification Center banners and filters for the enabled apps. It does not access message databases. Banner structure and localization vary. Some banners cannot be detected. Opening an alert launches the source app. Dismiss only hides the island preview. Native banners remain enabled. The menu's preview uses a sample message.

Notes, local favorites, shelf references, tasks and timer state live in `~/Library/Application Support/MacBook Notch/library.json`. Only protected note contents are encrypted. File drops reference the originals. Raw text and image drops create files in the adjacent `Drops` directory. Clearing the shelf removes references and leaves files on disk. Use Settings → Show local files to manage them. Downloads and generated files stay in `Shelf output`. The app has no analytics or account of its own.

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
