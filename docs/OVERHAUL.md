# Overhaul architecture and verification

## Targets and ownership

- `ClipCore`: SQLite/GRDB migrations, metadata queries, grouped counts, bulk mutations, retention, clipboard privacy, encrypted external blobs, thumbnail generation, native login-item manager, GitHub update engine and app/CLI request-reply bridge.
- `NetCore`: interface byte sampling, adaptive timers, sleep/network observers and batched bandwidth accounting. One in-memory snapshot supplies each usage view.
- `PowerCore`: battery telemetry, supported native charge limits, SMC/helper charge-limit configuration and authorized helper installation/removal. Hardware controls continue using the established helper boundary.
- `FluxBar`: AppDelegate lifecycle, four menu bar items, disposable popover, Control Center NSWindow, settings, global Carbon hotkey, Caffeine IOKit assertions and observable updater UI.
- `flux`: clipboard, network, power, updates and app-control commands. App-owned operations use request/reply notifications so `SMAppService.mainApp` is evaluated inside the app, never inside the CLI.
- `clip`: compatibility clipboard CLI, sharing ClipCore storage and queries.
- `com.fluxbar.powerd`: privileged battery helper, independently installed only through the existing explicit authorization flow.

## Storage

`clip_items` remains the existing table; existing installations retain their data and identity. Migration v9 adds `byte_size INTEGER NOT NULL`, classifies old entries with two temporary scalar functions in a single backfill UPDATE, preserves rich representations and pins, and adds indexes on `(isPinned, createdAt DESC, id DESC)`, `(formatType, isPinned)` and `(byte_size)`. The existing `(isPinned DESC, updatedAt DESC, id DESC)` index serves recent-first keyset pagination. New behavior settings live in `app_settings`.

Recent always means `isPinned = 0`, including full-row queries, FTS search, observations, pagination and selectors. Pinned always means `isPinned = 1`. Pinning does not rewrite timestamps. Types are exactly text, link, code, color, image and file; RTF/HTML payloads remain available independently of type. Text retains the exact copied payload and UTF-8 size while retaining whitespace-normalized deduplication. Images are hashed by original binary bytes, avoiding collisions between equally sized images. File size is a capture-time snapshot; unavailable file references have a zero-byte size.

Lists fetch 50 metadata rows at a time. Full payloads load on copy/preview. A single grouped statement supplies tab/type counts and logical byte totals. Selectors query all filtered metadata, including rows outside loaded pages. Bulk pin/delete chunks 400 IDs per `IN` statement inside one transaction; deletions totaling at least 5 MB checkpoint and VACUUM on the worker queue. Orphan files receive a ten-minute capture grace period. Retention never deletes pinned rows.

Capture writes, hashing, blob encryption and thumbnail generation run on a serial utility queue; paginated queries and bulk mutations use a separate serial queue. Search debounces 150 ms. Thumbnail decoding uses a 100-entry / 2 MB NSCache released when the surfaces close. The window and popover release their view trees on close. Physical RAM is displayed as a measured value; 20 MB remains an optimization target, not a guarantee for a live SwiftUI window or a debug build.

Concealed/transient markers are always excluded. Ignored source bundle IDs are configurable. New large payloads fail capture if encryption is unavailable; they are never silently written as plaintext. New blobs include a format header so decryption failure cannot be mistaken for a legacy raw attachment.

## Launch at Login diagnosis

Previously `.requiresApproval` was reported as enabled, registration errors were swallowed, login state was cached in view-local booleans, and calling the manager from a CLI would refer to the wrong main bundle. The manager now reads the live service status; all surfaces expose the same native status and error text. The UI refreshes on app activation and links directly to Login Items. A LaunchAgent fallback is an explicit action for rejected/ad-hoc/development environments. It preserves the actual shipped bundle identifier `com.fluxbar.FluxBar`, unregisters a pending native entry before fallback, and removes older `com.rimu.fluxbar`/NotchKit/ClipSuite entries when appropriate. An enabled native entry cannot acquire a duplicate fallback. A fallback is loaded by macOS at the next login; no reboot is simulated by tests.

## Reference updater discovery

The inspected `rimu-7/universal-headphone-controller` reference at commit `8a2fdacbca05a2178c47d550ebd828f2a7a42c9e` uses `SPUStandardUpdaterController` (Sparkle), **not** a GitHub Releases JSON downloader or hand-written atomic replacement. Its app model forwards can-check, automatic-check/download, last-check and startup-error state; Sparkle owns signatures, comparison, progress, installation and relaunch. Release scripts generate an Ed25519-signed appcast, verify its public key and publish an update ZIP plus a manual DMG and SHA256SUMS. Its updater does not ad-hoc re-sign a broken downloaded app.

FluxBar keeps the existing shared GitHub Releases engine because its releases publish `FluxBar.zip`/`.sha256` rather than the reference app's signed appcast. This is an intentional adaptation, **not an exact Sparkle port**. No private signing key or fictitious feed was introduced. Automatic launch checks are debounced ten seconds when overdue; daily checks use NSBackgroundActivityScheduler. Development launches skip automatic checks. Background failures remain visible in settings without interrupting the user. Manual app and CLI checks share the engine.

The engine parses numeric and prerelease versions, ignores build metadata, skips draft/prerelease releases and resolves ZIP, update ZIP, then DMG. Download progress is streamed with a byte cap. Published checksums and bundle/version/executable/signature checks precede installation. Developer ID updates must preserve the running team. An ad-hoc build may be re-signed only after a published checksum matches; it is fully revalidated afterward. This checksum is integrity checking, not an independently signed release feed. DMGs mount read-only and detach after staging. A downloaded `.app` must be packaged as ZIP or DMG; a directory is not a GitHub release asset.

Replacement stages alongside the destination on the same filesystem before moving the old app aside, rolls back on failure, repairs existing FluxBar CLI symlinks, removes quarantine and relaunches. Persistent installation diagnostics are at `~/Library/Logs/FluxBar/update.log`. Installer staging uses the same rollback principle. Tests exercise swaps against temporary dummy bundles, never `/Applications`.

## Verification boundaries

Swift Testing discovers all test functions and returns failures for failed expectations. This replaces the old manual Objective-C selector runner, which could miss new tests and did not reliably account for assertion failures. `scripts/run-tests.sh` supplies the shipped TestingMacros plugin explicitly on CLT installations whose driver mapping omits it.

Tests cover strict partitions in search and pagination, exact UTF-8/image/file size, type/size intersections, selectors, an 850-item bulk mutation, a single aggregate SELECT and one metadata SELECT, three chunked IN updates/deletes for 850 IDs, legacy migration, pruning protection, semantic versions, ZIP/DMG resolution, checksum parsing, install rollback and existing power/network behavior.

A real reboot, macOS login-item approval, production signed-release authenticity, privileged hardware behavior on every Mac and live replacement of an installed release cannot be established by unit tests. These require the corresponding macOS environment and release credentials. The local debug bundle can exercise the full interface without publishing or installing a release.

## Local checks

The local debug app successfully answered `flux open` / `ui`, `menubar hide|status|show`, and `autostart status`. Opening the window worked while menu bar items were hidden. The GitHub manual update check returned a rate-limit error, which surfaced as an actionable CLI failure rather than a silent no-update result. The debug window's measured footprint exceeded 20 MB; the target is not claimed as achieved. App-owned bitmap captures validate layout without desktop recording access, and do not reproduce every system material.

Return-to-paste uses the last activated non-FluxBar application, checks Accessibility permission, and posts Cmd+V only after the destination is confirmed active. Without permission it still copies and explains the missing permission. Clicking rows copies without synthesizing input. Keyboard shortcuts retain native editing behavior inside text fields.

The initial overhaul run passed **47 tests** across clipboard, updater, network and power suites, with no source compiler or concurrency warnings. The CLT/dependency environment still emits deprecated dependency platform declarations, missing developer search-path linker warnings, and a test-runtime deployment-target warning. These are not reported as a warning-free build.

## Migration map

| Migration | Purpose |
| --- | --- |
| v1 | Settings, clipboard records, dedup/order indexes, FTS5 and synchronization/pruning triggers |
| v2 | Narrow FTS update triggers and SQLite storage tuning |
| v3 | Rich representations and file references |
| v4 | Retention settings and automatic capacity/age pruning |
| v5 | Clipboard and network module enable settings |
| v6 | Battery limiter enable/threshold settings |
| v7 | Preview/thumbnail metadata projection |
| v8 | Recent-first keyset order index |
| v9 | Byte sizes, deterministic types, filtering indexes and Control Center behavior settings |

## Swift source inventory

All paths below are relative to their target under `Sources/`.

| Target | Swift files |
| --- | --- |
| `ClipCore` | `Database/ClipQueries.swift`<br>`Database/DatabaseManager.swift`<br>`Database/Migrations.swift`<br>`FluxBarInfo.swift`<br>`Models/AppSettings.swift`<br>`Models/ClipItem.swift`<br>`Models/ClipListSummary.swift`<br>`Models/ClipQuery.swift`<br>`Services/AppCommandBridge.swift`<br>`Services/ClipBlobManager.swift`<br>`Services/ClipEncryptionManager.swift`<br>`Services/LaunchAtLoginHelper.swift`<br>`Services/PasteboardService.swift`<br>`Services/ThumbnailService.swift`<br>`Update/UpdateEngine.swift` |
| `FluxBar` | `FluxBarApp.swift`<br>`Services/AppInstallation.swift`<br>`Services/CLIInstaller.swift`<br>`Services/CaffeineManager.swift`<br>`Services/ClipboardPasteTarget.swift`<br>`Services/ControlCenterController.swift`<br>`Services/GitHubUpdater.swift`<br>`Services/GlobalShortcut.swift`<br>`Services/MenuBarPresentation.swift`<br>`Services/StatusBarManager.swift`<br>`Services/TransientUIResources.swift`<br>`ViewModels/BatteryViewModel.swift`<br>`ViewModels/ClipBarViewModel.swift`<br>`ViewModels/SpeedMeterViewModel.swift`<br>`Views/AppearanceSettingsView.swift`<br>`Views/BatteryPopoverView.swift`<br>`Views/BatterySetupView.swift`<br>`Views/CaffeinePopoverView.swift`<br>`Views/ClipInspectorView.swift`<br>`Views/ClipRowView.swift`<br>`Views/ControlCenterView.swift`<br>`Views/FluxBarMainPopoverView.swift`<br>`Views/FluxGlass.swift`<br>`Views/FluxSpeedMenuBarRenderer.swift`<br>`Views/FluxTelemetry.swift`<br>`Views/FluxUniformGrid.swift`<br>`Views/ModuleControlViews.swift`<br>`Views/NoAutoFillSearchField.swift`<br>`Views/PopoverRootView.swift`<br>`Views/SettingsView.swift`<br>`Views/SpeedMeterMenuBarLabel.swift`<br>`Views/SpeedMeterPopoverView.swift`<br>`Views/UpdateAlertView.swift`<br>`Views/VisualEffectView.swift` |
| `NetCore` | `Models/NetworkModels.swift`<br>`Services/BandwidthStore.swift`<br>`Services/NetworkByteSampler.swift`<br>`Services/NetworkSpeedMonitor.swift` |
| `PowerCore` | `Helper/PowerHelperManager.swift`<br>`Models/BatteryModels.swift`<br>`Services/BatteryMonitor.swift`<br>`Services/ChargeLimitConfig.swift`<br>`Services/ChargeLimiter.swift`<br>`Services/NativeChargeLimit.swift`<br>`Services/SMCService.swift` |
| `PowerDaemon` | `main.swift` |
| `clip` | `ClipCLI.swift` |
| `flux` | `FluxCLI.swift` |

## Network meter follow-up

The missing speed meter had a saved `isSpeedMeterEnabled = 0` and a startup render path that attempted to draw before assigning the NSStatusItem. Monitoring enablement and icon visibility are now independent: a configured paused item stays visible as **Off**, an offline item shows a dash, and live/idle items always have a template image. Frames are cached only after assigning the button, and the wider image reserves room for values and units without clipping. Accessible values and tooltips expose the same rates drawn in the menu bar.

Network configuration, interface selection, timer scheduling, sleep state and counter baselines now share a serial queue. The sampler reads the kernel’s 64-bit `NET_RT_IFLIST2` counters. Interface resets are distinguished from legacy 32-bit rollover, elapsed time is monotonic, and VPN/physical-link selection avoids summing duplicate paths. Display sleep pauses sampling; wake accounts for accumulated usage before resetting the live rate baseline.

`flux net enable` enables monitoring and shows the meter. `flux net disable` pauses it. `flux net status` reports the running app’s actual interface, rates, sample age, image presence and status-item width as JSON. No separate measurement process supplies those reported app rates.

Local follow-up validation passed **52 tests**, including real kernel decoding, 64-bit/reset cases, rate timing/path changes, and nonempty pixels in both rows at idle and under load. A 4 MB download succeeded while all FluxBar windows were closed; ten samples kept the live item visible, rendered and fresh. The test observed a peak total-interface download rate of 765,221 bytes/second. Pause/resume retained a visible status item, and the enabled preference was saved for restart.


## Menu bar focus and memory follow-up

Appearance owns the per-icon preferences, independently of module enablement. Caffeine additionally requires an active session; its non-template SF Symbol is orange. Settings and active-session changes both update visibility. Turning off the Caffeine icon preserves the ongoing power assertion, and turning off Keep Awake removes the icon immediately. The menu overview no longer calls `NSApp.activate`, so it leaves the current application and Control Center window ordering alone. Explicit Open Control Center actions still bring the window forward.

The previous Control Center hosting view remained alive after closing. Teardown now explicitly detaches the hosting controller and view, and the ClipBar keyboard router uses a weak window reference. Minimized and fully occluded windows release their content, restoring the selected page when uncovered. Cache cleanup runs after AppKit has drained transient UI allocations and offers unused allocator pages back to the OS.

Each Overview card observes its own models; network samples and the RAM badge no longer invalidate the entire window. Information panels reuse the window's blur through translucent fills. Small interactive controls retain native Liquid Glass. Full-window animated gradients and implicit animations on every numeric update were removed. The HUD loads five rows without loading a hidden full ClipBar list. The RAM badge now reports kernel physical footprint, including compressed memory; resident/shared framework pages are not presented as private app usage.

A fresh background DEBUG launch measured 18.0 MiB (18.2 MiB peak), with no FluxBar windows on screen. A local DEBUG run on this Mac measured the following physical footprints with `vmmap -summary`, using the same executable through five Overview → ClipBar → close cycles (MiB):

| Cycle | Overview | ClipBar | Closed, after cleanup |
| --- | ---: | ---: | ---: |
| 1 | 42.8 | 58.7 | 54.9 |
| 2 | 60.3 | 61.8 | 58.7 |
| 3 | 66.4 | 68.8 | 60.3 |
| 4 | 67.5 | 68.9 | 58.0 |
| 5 | 65.5 | 66.1 | 58.2 |

Heap inspection after these cycles found no surviving Control Center/HUD hosting view, hosting controller or FluxTelemetry instance. Before this fix, a closed window's hosting tree and FluxTelemetry instance remained allocated, and the process reached a 287.6 MiB peak during local profiling. The new measurements do not promise a universal memory ceiling or establish the 20 MiB target after using the full UI.

All **56 tests** passed, including the complete Caffeine visibility matrix, independence of icon/module enablement, global menu visibility, and orange pixels in the actual active icon. UI checks confirmed that hiding the active Caffeine icon leaves its session running, restoring the icon preference shows it again, and ending the session hides it. The original preferences and inactive session state were restored. A menu-bar overview opened over Safari without raising the Control Center. Network status remained live with a visible 84-point item. Those UI checks did not install or publish a release.


## Card alignment and window sizing follow-up

Overview now uses a content-measured uniform grid: every card has the same width and maximum content height, with consistent 16-point gaps. The panel fill expands inside each proposed cell so its border follows the entire height. Header/metric typography and footer spacing remain aligned; hover brightens the border without scaling the card. The same layout aligns all four menu overview tiles, three bandwidth summaries and the two battery detail cards.

The detail canvas is capped at 1180 points and centered in larger windows. ClipBar shares the 26-point header gutter and expands its inspector from 260 to 360 points as space permits. Very long link/path previews are bounded and large text previews cap displayed text at 50,000 characters; Copy still uses the complete original clip.

App-owned visual captures covered every sidebar page in both appearances at 960×650, 1180×820 and 1480×900 content sizes, plus the compact menu overview. Overview accessibility groups reported four identical 458×277-point sizes in the regular window. Compact views preserve access through vertical scrolling. The full **56-test suite** passed again. Snapshot capture now restores the exact original window frame rather than deriving it from full-size content bounds.
