# Notch integrations

All processing described here happens on your Mac. FluxBar does not upload notification, calendar, reminder or download data.

## Notification Center

In the notch’s Notifications tab, enable **Read Notification Center on this Mac**. Grant FluxBar **Full Disk Access** in System Settings → Privacy & Security, then click **Retry**. macOS may require restarting FluxBar after granting access.

The reader opens Notification Center’s SQLite database read-only. It supports the `record`/`app` schema and notification `req` payload used by recent macOS versions, checking both the per-user Darwin directory and `~/Library/Group Containers/group.com.apple.usernoted/db2/db`. This is a private macOS storage format, not a supported notification listener API. If macOS changes it or denies access, FluxBar displays a failure instead of claiming monitoring works.

The initial read loads up to 100 recent notifications without replaying historical banners. Later reads every five seconds queue new banners in delivery order. Each banner stays for five seconds; the panel can display that same banner while open. Clear/Remove affect FluxBar’s list only, never Notification Center or another app’s messages. Read and dismissed identifiers persist locally, bounded to 500 each. Notification message contents are held in memory, not copied to a second database. The originating app opens when its notification is clicked; deep links into individual messages are not available.

For alerts only in the notch, set an app’s alert style to **None** in System Settings → Notifications, leaving **Show in Notification Center** enabled. Individual apps and macOS versions may limit what is stored.

## Meetings and reminders

Click **Connect Calendars** and **Connect Reminders** separately. EventKit reads accounts already configured in macOS Calendar/Reminders; FluxBar does not connect directly to Google or Microsoft. It requests full read access on macOS 14 and later and the legacy read permission on macOS 13. It never edits an event or marks a reminder complete.

The agenda includes remaining events today and tomorrow, plus incomplete reminders due through tomorrow (including overdue reminders). Join recognizes HTTPS/HTTP meeting links in an event’s URL, location or notes for Zoom, Google Meet, Microsoft Teams and Webex. It validates host boundaries before offering Join.

When FluxBar is running, events receive a local heads-up within five minutes of their start and timed reminders within one minute of becoming due. All-day items remain in the list but do not generate an arbitrary midnight alarm. macOS sleep or a closed app can delay or miss these transient heads-up windows. Calendar changes and a 30-second refresh update the agenda.

## Progress from scripts and apps

Any script or app can report progress via URL scheme or by writing an atomic JSON file:

```bash
open -g "auvylet://progress?id=export&title=Video%20export&value=42"   # 42%
open -g "auvylet://progress?id=export&done=1"                            # finished
# or use the helper:
scripts/auvylet-progress export "Video export" 42
scripts/auvylet-progress export done
```

(`notchall://progress?...` and `scripts/notchall-progress` are also supported as aliases.)

Alternatively, write one JSON file per task in:

```
~/Library/Application Support/FluxBar/Progress/<task>.json
```

Example:

```json
{
  "id": "video-export",
  "title": "Exporting holiday video",
  "fraction": 0.42,
  "detail": "Frame 420 of 1000",
  "status": "running",
  "updatedAt": "2026-12-19T10:00:00Z"
}
```

`id`, `title` and `status` are required. `status` is `running`, `completed`, `failed` or `cancelled`. `fraction` is a number from 0 to 1, or omitted/null for an indeterminate task. `detail`, ISO 8601 `updatedAt` and `filePath` are optional. A file path enables **Show in Finder**.

Use atomic writes: write a temporary file in the same directory, then rename over the JSON file, so FluxBar cannot read a partially written document. Files are checked every two seconds, limited to 100 files and 64 KB per file. Files last modified over a day ago are ignored. Producers remove their file when the task no longer needs to appear. The panel’s hide button hides a task for the current FluxBar session without deleting the producer’s file.

## Browser downloads

**Watch browser downloads in Downloads** is enabled by default and can be turned off in the panel. It scans the current user’s Downloads folder. FluxBar detects recent `.crdownload` (Chromium), `.download` (Safari) and `.part` (Firefox) entries and shows their current on-disk size with indeterminate progress. It does not read browsers’ private histories, know the total size, control a download or inspect alternate download directories. Safari package size may reflect only the package entry, not the complete partial download. Completed entries disappear when the browser removes or renames the temporary file; screenshot/files support lives in the separate shelf.

## Menu bar icons

Click **Enable Accessibility**, approve FluxBar, and refresh. FluxBar reads exposed AX extras menu bars for running apps, SystemUIServer and Control Center and sends AXPress to a selected item. Only icons exposed by their app can be discovered; hidden icons may still refuse clicks. Errors appear in the panel. FluxBar does not reposition or remove another app’s icons.

## Implementation hooks

The notch controller starts `NotchNotificationStore.shared.start()`, `NotchEventsStore.shared.start()` and `NotchProgressStore.shared.start()` once. Starting services never asks for calendar or Accessibility access. Notification reading remains opt-in. Browser download scanning is enabled by default and can be disabled in Progress. SwiftUI pages can start them idempotently when opened.

`NotchNotificationStore.shared.banner` publishes the current notification (`id`, `bundleID`, `title`, `message`, `date`). Hover can navigate to Notifications; click can call `open(_:)`. `dismissBanner()` advances the queue. Local event alerts use `post(id:title:message:bundleID:)` and share the same banner queue. `unreadCount`, `notifications` and `markRead()` power the panel’s bell.

Platform references: [Apple’s EventKit access migration](https://developer.apple.com/documentation/technotes/tn3153-adopting-api-changes-for-eventkit-in-ios-macos-and-watchos), [Notification Center database locations](https://www.macforensics.app/en/artifacts/notification-center-db).
