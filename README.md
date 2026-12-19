<div align="center">

<img src="Resources/AppIcon.png" width="112" alt="Auvylet icon">

# Auvylet

**Auvylet brings your clipboard, media, files, notes and timers to the macOS notch, with internet speed only in the menu bar.**

[![CI](https://github.com/rimu-7/fluxbar/actions/workflows/ci.yml/badge.svg)](https://github.com/rimu-7/fluxbar/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/rimu-7/fluxbar?sort=semver)](https://github.com/rimu-7/fluxbar/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![macOS 13+](https://img.shields.io/badge/macOS-13%2B-black?logo=apple)
![Apple Silicon & Intel](https://img.shields.io/badge/Apple%20Silicon%20%26%20Intel-supported-555)

[**Download FluxBar.dmg**](https://github.com/rimu-7/fluxbar/releases/latest/download/FluxBar.dmg)

[What's new in 2.0.0](docs/releases/v2.0.0.md)

</div>

## Install with Finder

Requires macOS 13 Ventura or newer. Release DMGs support Apple Silicon and Intel Macs.

1. Download **FluxBar.dmg** from [Releases](https://github.com/rimu-7/fluxbar/releases).
2. Open the disk image and drag **Auvylet.app** onto **Applications**.
3. Eject the disk image, then open **Auvylet** from Applications.
4. Hover over the notch (or top center of the display) to open Auvylet. Use **⌘⌥Space** for Clipboard or `flux open` for Home. The internet speed meter stays in your menu bar. Advanced preferences remain in **Settings → Appearance & preferences**.

**The DMG includes everything needed for graphical use. No Terminal, curl installer, Homebrew or separate helper download is required.**

If macOS blocks the first launch of an unnotarized release, open **System Settings → Privacy & Security → Open Anyway** for Auvylet, then confirm. Releases built without the project's Apple signing credentials require this graphical approval.

## Finish setup inside Auvylet

### Battery charge limit

Open the **Battery** tab or **Settings**. Battery setup is shown near the top of both.

- If **Enable** appears, choose it and approve the macOS administrator dialog. The battery controls are already included in the app.
- If **Update** appears after replacing Auvylet, choose it to update the installed battery controls too.
- Choose your charge limit using the slider or presets, then turn on the charge limit toggle.
- **Repair** reinstalls battery controls if charging stops following your limit. **Remove Battery Helper** restores normal charging and removes the helper.

On Macs that support the built-in macOS charge limit, Auvylet uses that setting directly and needs no helper setup. Available limits depend on your hardware and macOS: supported native limits are generally 80–100%; helper-based limits support 50–100%. The app shows when charging control is unavailable instead of claiming a limit is active.

A battery charge limit continues working when Auvylet is closed. Caffeine ends when you turn it off or quit Auvylet.

### Start at login

Open **Control Center → Appearance → Launch at Login**. The app shows the live macOS state, including pending approval and registration errors. **Open Login Items** goes directly to approval settings. If native registration is rejected in your environment, **Install LaunchAgent Fallback** creates an entry for the next login. `flux autostart on|off|status` uses the same app-owned manager.

## Features

### The notch workspace

A black panel expands from the notch when you hover. Pin it to stay open, move away to close it, or press Escape. The panel accounts for the camera housing and follows display changes; displays without a notch use the top center.

- Existing Clipboard, Battery and Caffeine controls now live in the notch. Only internet speed stays in the menu bar.
- Home shows media, live CPU/RAM/battery and quick actions. Internet speed appears only in the menu bar.
- Music, Spotify, VLC and browser audio/video have individual integrations. Firefox uses the bundled browser add-on after **Media → Set up Firefox**; Chrome, Safari and Arc can expose separate tabs through browser scripting.
- Notification Center reading is local and opt-in with Full Disk Access; its private database format can vary by macOS version. Clear/Remove dismiss Auvylet's copies.
- Drop files on the notch, collect screenshots, organize Shelf folders, select multiple files and drag them into other apps.
- Notes save locally as you type, with optional Apple Notes sync. Named timers and configurable Pomodoro sessions support looping system/custom audio, Stop and Snooze.
- Volume changes show a bar; brightness hardware keys show relative feedback. Camera/microphone indicators use available device/process information.
- The existing Control Center remains available for advanced preferences, battery helper setup and inspection. The updater still checks GitHub Releases and asks before installation.

See [the notch guide](docs/NOTCH.md) for permissions, platform limitations, progress scripting and verification steps.

### Clipboard

- Search your clipboard history instantly.
- Keep text, rich text, images and files.
- **Recent** contains only unpinned clips; **Pinned** contains only pinned clips. Pinning moves an item immediately between tabs without changing its timestamp.
- Filter by text, link, code, color, image or file, and by byte-size ranges. Each row shows its capture-time size.
- Select with checkboxes, ⌘-click, Shift-click or ⌘A. Quick selectors include type, >1 MB, >5 MB, largest ten and a custom KB/MB threshold. Selectors include every filtered match, beyond the loaded page.
- Bulk pin/unpin, delete or clear a selection with a combined-size readout. Large or pinned batches require confirmation. Large deletions reclaim database space automatically.
- Pinned clips survive all automatic retention and CLI pruning.
- Skip items marked as concealed by password managers, including passwords and one-time codes.
- Set age, size and history limits, configure ignored source bundle IDs, pause recording, and clear unpinned history from the clipboard cleanup menu. Concealed and transient markers are always excluded.

### Battery

- View battery, charger, health and power information.
- Choose a supported charge limit to reduce time spent at a full charge.
- Set up, update, repair and remove battery controls through the app.

### Speed

- See live upload and download rates in the menu bar, including a readable zero when idle.
- A paused monitor shows **Off** instead of disappearing; an offline connection shows a dash. Menu bar visibility is a separate setting.
- Use `flux net enable` to enable the monitor and show its menu bar item, or `flux net status` to inspect the running meter.
- View today's, this month's and the current session's data usage.
- Manage bandwidth history from Settings.

### Caffeine

- Find **Caffeine** immediately after **Speed**.
- Turn on **Keep awake** to prevent idle display sleep while reading, presenting or focusing.
- Set a default session duration and stop automatically at a configurable low battery threshold.
- Close the popover while Caffeine keeps running. Turn it off to restore normal display sleep.

## Update graphically

Auvylet checks GitHub Releases after an overdue launch check and daily thereafter, and asks before installation. Use **Appearance → Check for Updates** in the Control Center for a manual check. Release notes, download progress and errors are shown in a native update window.

Downloads use the ZIP release asset, falling back to DMG, with published checksums and bundle/version/signature validation. Replacement stages on the destination volume, preserves the old app until the swap succeeds, repairs existing CLI symlinks and relaunches. Your clipboard history and settings are kept. Failed installation diagnostics are retained at `~/Library/Logs/FluxBar/update.log`. See [architecture and verification notes](docs/OVERHAUL.md) for the reference updater adaptation and validation boundaries.

You can also download a newer DMG, quit Auvylet, and drag the new copy into Applications, choosing **Replace** in Finder. Reopen Auvylet and choose **Update** in Battery or Settings if battery controls need updating. If in-app updating is blocked by a read-only location or folder permissions, use this same Finder replacement flow.

## Keyboard shortcuts

In ClipBar (enable Accessibility in Appearance for direct pasting):

| Key | Action |
| :-- | :-- |
| `↑` `↓` | Move selection |
| `Return` | Paste into your last app (copies only until Accessibility is enabled) |
| `⌘P` | Pin or unpin |
| `⌘Backspace` | Delete the selected clip or selection |
| `Space` | Preview the focused clip |
| `⌘A` | Select every filtered clip (outside search editing) |
| `⌘Click` / `ShiftClick` | Toggle / range selection |
| `⌘1` … `⌘9` | Copy one of the first nine clips |
| `Esc` | Clear search, then close the popover |

## Troubleshooting

<details>
<summary><b>I opened Auvylet but cannot find it</b></summary>

Reopen Auvylet from Applications or Spotlight to bring the notch forward. `flux open` and the global shortcut work even when the internet speed meter is hidden. Advanced preferences are available in the notch’s Settings tab.

</details>

<details>
<summary><b>The battery limit is not working</b></summary>

1. Open **Battery** and check the setup message near the top. Choose **Enable**, **Update** or **Repair** if offered, and approve macOS authorization.
2. Check that the charge limit toggle is on and the selected limit is supported. A cancelled approval does not enable the limit.
3. If Auvylet uses the macOS charge limit, close System Settings before changing it in Auvylet; an open Battery settings window can save its old value back.
4. Quit other charge-limit apps so they do not compete for charging control.
5. A battery may settle a few percent above or below the selected limit. Unsupported hardware or macOS charging controls cannot be enabled by installing a different way.

</details>

<details>
<summary><b>An update will not install</b></summary>

Quit Auvylet and replace it from the latest DMG using Finder. Keep it in Applications, eject the disk image and reopen the installed copy. Your history and settings are stored separately from the app.

</details>

<details>
<summary><b>A copied item does not appear</b></summary>

Check that recording is not paused. Use the Pause/Resume control in Clipboard, and check type/size filters and the Pinned tab. Concealed items from password managers are intentionally skipped.

</details>

## Remove Auvylet with Finder

1. Turn off the battery charge limit in **Battery**.
2. In **Battery** or **Settings**, choose **Remove Battery Helper** if shown and approve the macOS dialog. If **Remove Old Battery Helper** appears, remove that too.
3. Turn off **Start at Login** in Settings.
4. Choose **Quit Auvylet** in Appearance, then move Auvylet from Applications to Trash.

Clipboard history and preferences are kept separately. To erase history, select all in Recent and Pinned in turn, then choose Delete before quitting.

## Privacy and efficiency

Auvylet has no analytics or telemetry. Clipboard history stays on your Mac; images and large attachments are stored encrypted using a key in Keychain. Update checks go to GitHub Releases and can be turned off in Settings.

The popover releases its view tree when closed. The Control Center also releases its content when closed, minimized or fully covered, restoring the selected page when visible again. Lists use paginated metadata, asynchronous bounded thumbnail caching and debounced indexed search. The live RAM badge reports physical footprint (including compressed memory); ~20 MB is a target, not a guarantee for debug builds or an open SwiftUI window. Network sampling slows down in the background and stops during sleep; battery readings use macOS power notifications. Caffeine uses a macOS power assertion, which is released when Auvylet exits.

## Data locations

| Data | Location |
| :-- | :-- |
| Clipboard history | `~/Library/Application Support/ClipSuite/clips.db` |
| Images, attachments, network usage | `~/Library/Application Support/FluxBar/` |
| Native charge limit | Managed by macOS; visible in System Settings → Battery |
| Helper-based charge settings | `/Library/Application Support/Auvylet/charge-limit.json` |
| Battery helper | `/Library/PrivilegedHelperTools/com.fluxbar.powerd` |

## Development

```sh
make dev                     # build an ad-hoc-signed DEBUG .app and open the notch
.build/debug/flux open       # open the running app’s notch
make test                    # run the discovered Swift Testing suite
```

The local app lives at `.build/dev/Auvylet.app`. No release is installed or published. Automatic update checks are disabled for the development launch; manual checks remain available. Development uses the same history and settings as your installed copy, so keep one Auvylet process running. See [command-line documentation](docs/COMMAND_LINE.md) and [audit notes](docs/OVERHAUL.md).

## Contributing

Read [CONTRIBUTING.md](CONTRIBUTING.md) for source builds, tests and release packaging. Bug reports and ideas are welcome in [Issues](https://github.com/rimu-7/fluxbar/issues).

Optional scripting tools remain bundled for advanced use; see [command-line documentation](docs/COMMAND_LINE.md). They are not needed for installation, setup or everyday use.

## License

[MIT](LICENSE)
