# MacBook Notch guide

[Download and install](../README.md#install)

Hover for 200 ms to expand. Move away for 400 ms to collapse, or click outside. Editing a note keeps the panel open. Use the waveform in the menu bar to open the panel, start a note, preview an alert, change settings or quit. With the panel focused, use ⌘1 through ⌘5 to switch tabs, ⌘N for a note, and Escape to close. Settings can enable a global Control–Option–N shortcut.

## File drops

![An image moves between three drop zones. Actions offers conversion, compression and folders, then the image appears on Shelf.](demos/drop.gif)

Drag a file to the top center. Drop in the middle to keep it on **Shelf**, on the right for **AirDrop**, or on the left for **Actions**. Copy to a pinned destination or choose a folder. ZIP creates one archive per item. An all-image drop also offers JPEG compression and conversion. Batches run one item at a time and stop on the first error. If a copy would overwrite a file, choose another destination. Earlier copies stay in place.

## Notifications and notes

![A sample message preview, a Friday review checklist and a completed item in Notes.](demos/notes.gif)

The sample notification and checklist are separate actions. Open **Notes** or press ⌘N to create a note. Click a checklist marker to mark that task done. The demo uses fictional data.

## Settings and quick actions

- **Menu bar fit** follows the selected screen’s visible frame, safe area and pixel scale. The camera has a reserved center region. Compact playback, idle, charging and timer views stay within the bar. On a hidden menu bar the app falls back to the safe area or system status bar thickness. The optional lyric line adds 28 points below the bar during synced playback.
- **Settings → Appearance** saves a layout per display. Preview the notch, change its minimum width and expanded panel height, adjust spring speed and bounce, pick a waveform and choose a color. Minimal, Standard and Expanded are starting points. The notch can grow wider to fit the camera and indicators.
- **Keep notch visible when switching Spaces** in Appearance uses an undocumented macOS window grouping API for the notch and recording strip. It requires no new permission and does not monitor gestures. The app releases the group when the panel hides. If macOS changes the behavior, turn the option off to use standard AppKit windows. When the required functions are unavailable the app falls back automatically. Per-app hiding, privacy mode and the full-screen hide option still apply.
- **Notch editor** in Appearance lets you drag widgets onto either side of the preview or use the menus below. Use Gestures to assign actions, or Shortcuts to reorder the visible ⌘1–5 destinations. These choices apply across displays.
- **Motion** offers Subtle, Responsive and Springy with manual speed and bounce controls. Wallpaper color uses a 32-pixel thumbnail of the local desktop image on display or Space changes. Unavailable images fall back to Sky. No screen capture is needed.
- **Per-app behavior** in Appearance follows the frontmost app. Pick an app to start with Click only. Minimal hides compact widgets, Hide suppresses the panel, and Default removes the rule. Rules use local bundle identifiers.
- **Tabs & gestures** lets you hide tabs and assign single clicks, double clicks and music swipes. Keep at least one tab visible. Hiding a tab removes it from navigation. Explicit actions like creating a note can still reach it.
- **Quick actions** opens from the menu bar, the magnifier in Today or ⌘K while the notch has keyboard focus. Search notes, clips and Shelf files or type arithmetic using parentheses, percentages, +, −, × and ÷. Convert units with expressions like `5 km to mi`, `32 °F in C` or `2 h to min`. Press Return to execute a result or copy an answer. Protected notes are excluded.
- **Timers** are independent of the focus timer. Add, pause or remove them from Today or the menu bar. The meeting card shows a countdown and a join button for recognized links.
- **Clips** filters text, web links and images. Search terms can appear in any order. Choose **Recognize text in images on this Mac** from the filter menu to index current images locally. Recognized text stays in memory with the clip. Right-click an image to save a PNG to Shelf. Image history is kept in memory with size limits. An image must be smaller than 48 MB encoded. The total budget for encoded data plus estimated decoded pixels is 64 MB. New images may be skipped when pinned clips fill that budget.
- **Notification controls** let you expand a message, open its app or close the preview. “Dismiss on Mac” appears only for a recognized close button on a supported banner. The app checks the banner again before sending a click.
- **Privacy mode** hides the notch, basket and sticky notes and pauses clipboard and screenshot collection. Turn it on from the menu bar before presenting. You can opt into automatic privacy for display mirroring. Other apps can share windows or displays without notifying MacBook Notch.
- **Record main display** starts a silent video only after confirmation. The main display is captured at up to 1920 × 1080 and 24 fps. Pause, resume or stop from the recording strip or menu bar. Pausing stops the capture stream. The app excludes its windows and hides personal content while recording. Other apps and system notifications can still appear. Videos save in Movies. Completed recordings are added to Shelf. Check Settings → Permissions if macOS blocks access.
- **Browser detection** is optional. Choose Automatic as the source and enable Safari and Chrome under Settings → Music to include media in their active tabs.
- **Updates** can check GitHub releases daily when enabled. On a Developer ID build, optionally allow installation and relaunch after five minutes without input. Recording, playback, timers, transfers, open windows, clipboard history and Low Power Mode can defer installation. The app checks again before replacing the bundle. The installer checks the signed disk image and app, the signer’s Team ID, bundle identity, Gatekeeper assessment and expected version. Local ad-hoc builds use manual installation.
- **Resource usage** in General shows CPU as a percentage of one core and the app’s physical memory footprint. Sampling runs every two seconds while expanded. Background checks slow to once every five seconds when idle. Active timers, clipboard collection and banner monitoring can require faster checks.
- **Music** has a system output picker and a sleep timer in the source menu and Quick actions. Switching outputs resets mixer levels. The timer pauses the current source once and is canceled when the source changes or the app quits.
- **Settings → Music → Show a lyric below the compact notch** follows the current timed line. Import a local LRC file or opt into Spotify auto-sync. With both toggles on, the compact notch can send the current title and artist to LRCLIB without opening Lyrics. Timers and transfers take priority.

## Keyboard indicators

**macOS 27.3 and later** — [System & App Protection Override](https://support.apple.com/en-us/149699) can grant control of your entire Mac, all of your data and everything you type. The media key feature only uses system-defined events, but the permission grants much broader powers. Leave this feature off to keep native indicators. Turning the feature off stops its key filter. To revoke an existing grant, remove MacBook Notch under **System Settings → Privacy & Security → System & App Protection Override**.

**Earlier macOS versions**

1. Open **Settings → General** and turn on **Show volume and brightness in the notch**. This is off by default.
2. If prompted, choose **Open Accessibility** and allow MacBook Notch in System Settings. Return to the app and check that **Media keys** says **Active**. If needed, quit and reopen the app. Updates to locally signed builds can require renewed permission.
3. Use the volume, mute or brightness keys. Hold **Shift–Option** for smaller steps. A percentage and level bar appear beside the camera, then fade after the last press. Turn off the setting or quit the app to restore normal system handling.

The app filters system-defined media events and does not request ordinary typing events for this feature. It sends a supported adjustment directly to the default audio output or the built-in display hosting the notch. It consumes that key press so macOS does not also draw a second indicator. No background polling of levels is needed.

Unsupported devices, other shortcuts, unavailable permissions, a hidden notch and failed adjustments leave the keys with macOS. The app briefly keeps macOS in control after a fallback to avoid overlapping indicators. Control Center changes and keys handled by other utilities are outside this feature. For best results, use only one media key utility at a time.

Built-in brightness uses the private DisplayServices interface when available. A macOS update can change or remove it. External displays and fixed-volume outputs such as some HDMI devices use system handling.

## Spotify queue

- **First setup** — Open Settings → Advanced. Register `http://127.0.0.1:43821/callback` as a redirect URI in the [Spotify dashboard](https://developer.spotify.com/dashboard). Paste the public client ID into Advanced and choose **Sign in with Spotify**. Never enter a client secret.
- **Returning users** — Upgrading from 0.3.2 or earlier requires one more sign-in under Settings → Music. The existing public client ID stays on this Mac. [Spotify sign-in uses PKCE](https://developer.spotify.com/documentation/web-api/tutorials/code-pkce-flow). The app stores the refresh token in the macOS login keychain, tied to that client ID. Short-lived access tokens stay in memory. Opening Up Next renews access when needed, without a background timer.
- **Reconnecting** — Temporary network failures leave the saved session intact. If [Spotify access expires](https://developer.spotify.com/blog/2026-06-18-refresh-token-expiration) or you revoke it, sign in again. macOS may request Keychain permission after an app update. Check the app identity before approving access. If Keychain is locked, unlock it and retry in Settings → Music.
- **Disconnect Spotify** — Use this button in Settings → Music to remove the saved session from this Mac. If removal fails, unlock Keychain and retry. Disconnect player in the playback menu only stops desktop playback monitoring.
- **Up Next** — With Spotify selected and a client ID configured, click the music list icon just left of the source picker. If there is no saved session, sign in there. If the keychain is locked, unlock it and choose **Retry Keychain**. In Settings → Music, **Saved in Keychain** means the app read back the saved session. If saving fails, choose **Retry saving to Keychain** before quitting. The first row highlights the next track. Click a playable row to start it directly in the desktop app. Spotify may change what plays next when starting a track directly. The app uses the existing Automation permission. Items without a supported identifier are disabled. Scroll for more tracks or refresh after changing the queue in Spotify. Spotify receives a queue request when you open or refresh the list or the song changes while it is visible. Cover thumbnails load from Spotify as needed. Apple Music uses local playlist order independently of Spotify.

## Packaging

Run `./release.sh` to create the app, a drag-to-Applications DMG and a SHA-256 checksum in `dist/`. The release script combines arm64 and x86_64. Without a signing identity, the app is signed locally. Keep one installed copy to avoid duplicate login items.

To prepare a distributable build, set `SIGN_IDENTITY` to a Developer ID Application certificate and `NOTARY_PROFILE` to a previously configured notarytool Keychain profile. The script signs with hardened runtime and notarizes and staples the app and disk image. See [Apple’s notarization guide](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution). Publishing is separate. The updater looks for a stable tag like `v0.3.0` with an asset named `MacBook-Notch-0.3.0.dmg` in this project’s GitHub releases.

## New in 0.3

- **Appearance** lets you show the time, battery, to-do count or file count on either side of the camera. Automatic follows activity. Notifications includes a charging completion alert.
- **Live activities** lists active transfers, playback, timers, tasks and upcoming meetings inside the notch. Open a row to go straight to the relevant tool.
- **Shelf** opens a menu from its title. Add named shelves and pin destination folders there. Right-click a tile for actions. Image conversion creates a copy of the first frame at up to 6,000 pixels on the longest side. Choose PNG, JPEG, HEIC or TIFF. ZIP extraction checks the listing for regular files and directories, up to 10,000 entries and 2 GB of declared contents. Links are unsupported. Only extract archives from trusted sources.
- **Teleprompter** opens from Quick actions. Choose a nonempty, unprotected note, adjust size and speed and press Play. Pause or leave the prompter to stop scrolling.
- **App volume mixer** opens from the Music source menu or Quick actions. Play sound first. On macOS 14.2 or later, lowering an app below 100% routes its audio through a private Core Audio tap to a compatible stereo output. This experimental feature requires System Audio Recording access. It can add latency. If sound drops out, choose **Reset all** or quit the utility. Setting a slider back to 100% releases that route. Routing is temporary and can reset on silence, device changes, privacy mode or screen lock.

## Controls

- **Settings → General** lets you enable launch at login or change the hover delay. Drag tabs in Tabs & gestures. Use Appearance for the Minimal layout and full-screen hiding. Full-screen detection compares the frontmost window with the chosen display. It can also hide over borderless windows that cover the display.
- **Music** opens the active player or browser when you click the cover, song title or artist. Playback continues. The player supports two-finger horizontal swipes. Swipe left over the player for the next track and right for the previous one. Swipe across the tab bar to change tabs. Keyboard shortcuts follow your chosen tab order. Use the source menu for Automatic, a specific app or Disconnect. Automatic checks running Spotify and Apple Music instances. An existing manual choice stays selected.
- **Playback details** use cover colors when available. Click the speech bubble to import a UTF-8 LRC file or send the track name and artist to [LRCLIB](https://lrclib.net/docs) for a one-time search. For automatic lookup, enable **Settings → Music → Auto-sync lyrics for Spotify**. This is off by default. With auto-sync on, LRCLIB receives the title and artist as songs change while Lyrics is open or the compact lyric is active. The app matches timing against the track length locally. Spotify credentials are never included in lyric requests. Timed lyrics may be unavailable or differ by recording. For offline use leave auto-sync off and import a local file. Click a timed line to seek. Lyrics last until the track changes. The list button shows Apple Music playlist order, which may differ from shuffle or manual queue edits. The [Spotify queue](https://developer.spotify.com/personal/documentation/web-api/reference/get-queue) uses the user-read-playback-state permission. Desktop playback controls work without signing in.
- **Waveform** uses a playback animation by default. On macOS 14.2 or later, opt into [Core Audio capture](https://developer.apple.com/documentation/CoreAudio/capturing-system-audio-with-core-audio-taps) for six frequency bands while playing. The tap analyzes system output, including other apps. Audio samples are discarded. The notch stops the tap on pause, hide or screen lock.
- **Shelf** accepts files, folders, images, links and text. Drop on the right for AirDrop. Drag a tile out, double-click for Quick Look or right-click to pin, copy to a folder, compress an image to JPEG, remove its background or extract text. Image tools save new files and use local frameworks. The down arrow downloads a direct HTTPS link. Progress covers downloads and copies started here. Folders and unknown download sizes show an activity indicator. Shake a Finder drag for the floating basket. Screenshot collection uses Spotlight to watch for new, indexed screenshots after you enable it.
- **Notes** supports search, checklists, file links and basic syntax highlighting in backticks and fenced code. Float an editable sticky note with the window button. The import button copies the selected unprotected Apple Note as plain text. The export button creates a new Apple Note. Changes to these copies are independent.
- **Protected notes** use Touch ID in the app and AES-GCM for the saved title and body. The key is in the login Keychain. You need that key and working Touch ID to reopen the note. Closing the notch or switching tabs relocks it. Remove protection in the editor before exporting, floating or deleting a protected note. Protection cannot recall earlier plaintext copies or backups.
- **Clips** stores optional clipboard history in memory. The app skips common concealed and transient types. Other sensitive data can still be captured. Turning history off or quitting clears it.
- **Today** shows the next meeting and a focus timer. To include Google Calendar, [connect the account in macOS](https://support.apple.com/guide/calendar/add-calendars-and-calendar-accounts-icl4308d6701/mac), enable Calendars, then choose a calendar in Settings. The list button switches between local tasks and Apple Reminders. In Reminders mode, adding writes to your default list and completing an item updates Reminders. Existing local tasks stay local. Scroll the task row to see more items.
- **AirPods** battery reporting is optional. Settings displays the levels macOS publishes for connected headphones. Some devices omit individual earbuds or the case. A connection can show a brief battery readout.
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

Automatic source detection can request Automation access when a supported player is already running. Choose Disconnect in the Music source menu to stop checking. Browser support targets the first video or audio element in the active tab of Safari or Chrome and requires the browser to permit JavaScript from Apple Events. This browser capability has broader permissions than playback alone. Leave it disabled if you prefer to use a desktop player. Some sites restrict controls or lack a next button.

Calendar access is requested when you connect Calendar. The app reads today's non-all-day events and recognizes selected meeting links. Calendar events are read-only. Apple Reminders uses separate permission.

Battery, output device, meeting and timer indicators run locally. The Music tab controls the selected player’s volume. Message previews are experimental and off by default. With Accessibility permission, the app checks visible Notification Center banners and filters for the enabled apps. It does not access message databases. Banner structure and localization vary. Some banners cannot be detected. Opening an alert launches the source app. The X closes only the island preview. Native banners remain enabled. The menu's preview uses a sample message.

Notes, local favorites, shelf references, tasks and timer state live in `~/Library/Application Support/MacBook Notch/library.json`. Only protected note contents are encrypted. File drops reference the originals. Raw text and image drops create files in the adjacent `Drops` directory. Clearing the shelf removes references and leaves files on disk. Use Settings → Show local files to manage them. Downloads and generated files stay in `Shelf output`. Auto-clear applies only to unpinned items in the Tray. Removing a named shelf moves its items back to the Tray. The app has no analytics or account of its own.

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

[MIT](../LICENSE). You may use, change, sell and redistribute the software with the copyright and license notice included.
