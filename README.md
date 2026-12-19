<div align="center">

<img src="Resources/AppIcon.png" width="108" alt="Auvylet icon">

# Auvylet

---

**The macOS notch workspace that stays out of your way.**

Media controls, encrypted clipboard history, live transfer rings, notes, timers, calendar agenda, and battery limits inside the notch, with only network speed in your menu bar.

<p>
  <a href="https://github.com/rimu-7/fluxbar/releases/latest"><img src="https://img.shields.io/github/v/release/rimu-7/fluxbar?style=flat-square&sort=semver&label=release&color=38ebc0&labelColor=11151d" alt="Release"></a>
  <a href="https://github.com/rimu-7/fluxbar/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/rimu-7/fluxbar/ci.yml?style=flat-square&label=CI&labelColor=11151d" alt="CI"></a>
  <a href="https://github.com/rimu-7/fluxbar/actions/workflows/extensions.yml"><img src="https://img.shields.io/github/actions/workflow/status/rimu-7/fluxbar/extensions.yml?style=flat-square&label=extensions&labelColor=11151d" alt="Extensions"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-11151d?style=flat-square&labelColor=11151d" alt="macOS 13+">
  <img src="https://img.shields.io/badge/Silicon_%26_Intel-supported-38ebc0?style=flat-square&labelColor=11151d" alt="Apple Silicon and Intel">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-3dccfa.svg?style=flat-square&labelColor=11151d" alt="MIT License"></a>
</p>

<p>
  <a href="#install">Install</a> ·
  <a href="https://github.com/rimu-7/fluxbar/releases/latest">GitHub Releases</a> ·
  <a href="setup/README.md">Browser Setup</a> ·
  <a href="#features">Features</a> ·
  <a href="#shortcuts">Shortcuts</a> ·
  <a href="#development">Development</a>
</p>

<br>

<img src="docs/screenshots/notch-Home.png" width="760" alt="Auvylet Home">

<br><br>

<table>
  <tr>
    <td align="center" valign="middle">
      <img src="docs/screenshots/notch-Media.png" height="245" alt="Media Controls">
    </td>
    <td align="center" valign="middle">
      <img src="docs/screenshots/notch-Battery.png" height="245" alt="Battery Cap and Telemetry">
    </td>
  </tr>
</table>

</div>

---

## Install

Requires macOS 13 Ventura or later (Apple Silicon and Intel).

Download **Auvylet** from the **Auvylet website** or **[GitHub Releases](https://github.com/rimu-7/fluxbar/releases/latest)** (`Auvylet.dmg`, `Auvylet.zip`, and browser extension packages).

1. Open **Auvylet.dmg**, drag **Auvylet.app** into **Applications**, and eject the disk image.
2. Launch **Auvylet** from Applications.
3. Hover over or click the notch to expand. Press `Cmd+Option+Space` to toggle Clipboard from any app.

If macOS blocks the first launch of an unnotarized build, open **System Settings > Privacy & Security > Open Anyway** and confirm.

---

## Browser Media Setup

Auvylet detects **Spotify**, **Apple Music**, and **VLC** automatically, and falls back to active system audio on macOS 14.2+. For full track metadata, thumbnails, seek bars, and per-tab switching in browsers, follow your browser's guide:

| Browser | Setup | Guide |
| :-- | :-- | :-- |
| **Safari** | Native macOS Apple Events (no extension) | [Safari Setup](setup/safari/README.md) |
| **Firefox / Zen** | WebExtension (`about:debugging#/runtime/this-firefox` & AMO) | [Firefox Setup](setup/firefox/README.md) |
| **Chrome, Brave, Edge, Arc, Vivaldi, Opera** | Chromium MV3 extension (`setup/chromium/extension/`) | [Chromium Setup](setup/chromium/README.md) |

---

## Features

- **Media**: Auto-switches to whichever app or browser tab is actively playing, with thumbnails, seek bar, multi-source pills, and system volume control.
- **Live Transfers & Progress**: Displays a circular progress ring in the notch wings for browser downloads (`.crdownload`, `.download`, `.part`), Shelf AirDrop transfers, and custom script/app tasks with speed and ETA.
  ```sh
  open -g "auvylet://progress?id=export&title=Video%20export&value=42&kind=upload"
  open -g "auvylet://progress?id=export&done=1"
  # or:
  scripts/auvylet-progress export "Video export" 42 "420 / 1000 frames" upload
  scripts/auvylet-progress export done
  ```
- **Clipboard**: Encrypted history for text, rich text, images, and files; Recent/Pinned tabs, type and size filters, bulk selection, and password-manager exclusion.
- **Notifications**: Local, opt-in Notification Center reader (requires **Full Disk Access** in System Settings > Privacy & Security).
- **Shelf & Favorites**: Drag files onto the notch, auto-collect recent screenshots, organize into folders, and AirDrop with live transfer progress.
- **Quick Note & Timer**: Local scratchpad with optional Apple Notes sync, plus named timers and Pomodoro sessions.
- **Agenda, Battery & Keep Awake**: Calendar events and reminders with meeting join links, native/helper charge limits, and idle display-sleep prevention.

---

## Shortcuts

Enable Accessibility for Auvylet in System Settings to paste directly with `Return`.

| Key | Action |
| :-- | :-- |
| `Cmd+Option+Space` | Toggle notch Clipboard from any app |
| `Up` / `Down` | Move selection |
| `Return` | Paste into the previous app |
| `Cmd+P` | Pin or unpin |
| `Cmd+Backspace` | Delete selected clip(s) |
| `Space` | Preview focused clip |
| `Cmd+A` | Select all matching clips |
| `Cmd+1` .. `Cmd+9` | Copy one of the first nine clips |
| `Esc` | Clear selection, or close notch |

---

## Development

```sh
make dev                            # build debug Auvylet.app and launch in notch preview mode
make test                           # run all Swift test suites
node --test Tests/BrowserAddonTests/browser-media.test.cjs
bash scripts/package-extensions.sh  # package Firefox & Chromium extensions into dist/
```

GitHub Actions workflows:
- `ci.yml`: macOS build, Swift/JS/Python test suites, and universal DMG/ZIP packaging.
- `extensions.yml`: Browser extension validation, JS tests, and downloadable extension artifacts.
- `release.yml`: Tagged releases (`v*`) publishing `Auvylet.dmg`, `Auvylet.zip`, and both browser extension packages.

See [docs/NOTCH.md](docs/NOTCH.md), [docs/NOTCH_INTEGRATIONS.md](docs/NOTCH_INTEGRATIONS.md), [docs/COMMAND_LINE.md](docs/COMMAND_LINE.md), and [CONTRIBUTING.md](CONTRIBUTING.md) for more details.

## License

[MIT](LICENSE)
