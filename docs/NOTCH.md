# Auvylet notch workspace

Hover at the top center of your display to open Auvylet. Move away to close it, pin it to keep it open, or press Escape to close. The default global shortcut, **⌘⌥Space**, opens Clipboard with keyboard focus. Finder, Spotlight and `flux open` open Home. On a Mac without a camera notch, the workspace sits at the top center of the first display. On multiple displays, it prefers the display with a camera housing and follows display configuration changes.

The panel uses a black surface, camera-safe compact indicators, and reduced-motion support. Leaving its bounds closes the panel after 350 ms, even while the pointer keeps moving; keyboard opens wait for the pointer to enter before applying this rule. Clipboard, Battery and Keep Awake have moved into its tabs. **Internet speed is the only Auvylet menu bar item**, and has a separate visibility preference. The existing Control Center remains available for advanced preferences and inspection.

## Tabs

| Tab | Behavior |
| --- | --- |
| Home | Media, live CPU/RAM/battery and quick actions |
| Clipboard | Existing searchable history, previews, pinning, filtering, selection and pasting |
| Media | Per-source slides, arrows/trackpad swipe, artwork, playback and seeking where supported |
| Notifications | Queued app banners, app icons, two-line messages, unread count, copy/remove/clear |
| Shelf | File drops, screenshots, thumbnail grid, Quick Look, multiple selection, AirDrop and folders |
| Note | Automatically saved scratchpad and optional Apple Notes sync |
| Timer | Custom timers, Pomodoro, named tasks, looping sounds, custom audio, stop and snooze |
| Favorites | Drop apps, folders or files; open with one click |
| Agenda | Today/tomorrow calendars, reminders and meeting Join links |
| Progress | Browser partial downloads and local script/app progress |
| Battery | Existing battery information, helper setup and charge limits |
| Keep Awake | 30 min, 1 h, 2 h, 5 h or until stopped, with existing battery safeguard |
| Menu Bar | Accessibility-exposed menu icons and actions |
| Settings | Hover, advanced preferences, clipboard permissions and existing GitHub updater |

Compact mode shows media artwork/playback animation, a timer countdown, active Keep Awake and camera/microphone indicators. Volume changes show a transient bar. Hardware brightness keys show increase/decrease feedback. Alarms open the Timer tab; only the Pin button keeps the panel pinned. File drags keep the source view alive until the drag finishes.

## Permissions and support

Connect integrations inside their tabs when needed. Media and Apple Notes need Automation; browser scripting may need its own JavaScript setting. Notifications need Full Disk Access. Calendars and Reminders each request access. Hidden menu icons and direct clipboard pasting need Accessibility. Screenshot collection needs access to the screenshot destination.

**Media support:** Music, Spotify, VLC and browser audio/video in Chrome, Safari and Arc have direct integrations. Firefox uses the included browser add-on and a local Native Messaging connection. Choose **Set up Firefox** in Media and load the revealed add-on through Firefox’s developer page; the development add-on must be loaded again after Firefox restarts. Each supported Firefox tab/frame gets its own source and playback controls. VLC exposes fewer metadata fields.

Notification Center uses a private read-only database format that macOS can change. Clear/Remove affect Auvylet's list. Browser downloads expose partial files, not reliable total sizes. Brightness feedback observes hardware keys, does not know the exact brightness and does not replace the macOS HUD. Privacy indicators are best-effort device/process observations, not a replacement for macOS's own indicators.

Detailed behavior and the script JSON protocol: [integrations](NOTCH_INTEGRATIONS.md), [media and system controls](NOTCH_MEDIA.md), [Shelf, notes and timers](NOTCH_PRODUCTIVITY.md).

## Local verification

Run `make test` and `make dev`. The development bundle opens the notch and lives in `.build/dev/Auvylet.app`. `FLUXBAR_NOTCH_CAPTURE_DIR=/tmp/fluxbar-notch-review make dev` captures every notch tab to local PNGs and exits the development app. Use a packaged, signed bundle to verify Automation and macOS privacy grants. Visual captures cover the current display; physical notch placement, trackpad gestures, file drops into other apps and permission-dependent integrations need interactive hardware verification.

## Rename compatibility

Auvylet is the product name starting with version 2.0. The bundle identifier, internal FluxBar executable, `flux` / `clip` commands, storage paths and battery helper retain their existing identifiers to preserve history, settings, permissions and installed controls. Network details open from the menu bar meter in the separate Control Center; no network meter or Network tab is shown in the notch.
