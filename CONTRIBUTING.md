# Contributing to FluxBar

Thanks for helping out! Bug reports, ideas, docs fixes and code are all welcome.
New to the project? Look for issues labeled **good first issue**.

## Reporting bugs and ideas

Open an [issue](https://github.com/rimu-7/fluxbar/issues/new/choose) and pick a template.
For battery problems, include the setup/status message shown near the top of the Battery tab.

Found a security problem (for example in the root battery helper)? Please don't open a public issue.
Use GitHub's [private vulnerability reporting](https://github.com/rimu-7/fluxbar/security/advisories/new) instead.

## Setting up

The app targets macOS 13+. CI uses Xcode 26.3 on macOS 15 Intel runners so universal releases include native macOS 26 Liquid Glass support. Run the Swift Testing suite with Swift 6+ (Xcode 16+ or current Command Line Tools); the bundled test runtime may require macOS 14 or newer.

```bash
git clone https://github.com/rimu-7/fluxbar.git
cd fluxbar
make build    # debug build
make test     # run the discovered Swift Testing suite
make dev      # launch a local signed debug .app with Control Center
make run      # start the menu bar app from the terminal (Ctrl+C to quit)
make preview  # start the app and open its popover immediately
```

The Make targets work around stale SwiftPM private interfaces and automatically
select an older installed SDK when Command Line Tools is missing the SwiftUI
`StateMacro` plugin required by its default SDK. An explicit `SDKROOT` takes
precedence, for example:

```bash
SDKROOT="$(xcrun --sdk macosx26 --show-sdk-path)" make run
```

To try a change exactly as users get it:

```bash
make install  # builds and opens the DMG; drag FluxBar into Applications in Finder
```

## Where things live

| Folder | What it does |
| :-- | :-- |
| `Sources/FluxBar` | The menu bar app: status items (AppKit) and the popover (SwiftUI) |
| `Sources/flux`, `Sources/clip` | Command line tools |
| `Sources/ClipCore` | Clipboard database (SQLite via GRDB, FTS5 search) and the pasteboard watcher |
| `Sources/NetCore` | Network sampling and data usage |
| `Sources/PowerCore` | Battery readings, SMC access, charge limit logic, macOS charge limit bridge |
| `Sources/PowerDaemon` | `com.fluxbar.powerd`, the root helper that enforces the charge limit |
| `scripts/` | App build, installer, icon generator |

## Guidelines

- **Keep it light.** FluxBar runs all day. Avoid timers and polling where an event or notification exists,
  and stop work when nothing is on screen. Mention the impact in your PR if you touch anything that runs in the background.
- **Keep it native.** Prefer AppKit/SwiftUI and system frameworks over new dependencies.
- **Privacy.** The only network request is the daily update check to GitHub Releases (`Sources/ClipCore/Update`). Please keep it that way: no analytics, no telemetry.
- **Battery helper changes need extra care.** It runs as root. Keep it small, validate all input,
  and make sure it always restores normal charging when stopped or removed.
- **Add a test** for logic changes in `ClipCore`, `NetCore` or `PowerCore` (see `Tests/`).
- Match the surrounding code style. Small, focused PRs are easier to review than big ones.

## Pull requests

1. Fork the repo and create a branch from `main`.
2. Make your change, with tests where it makes sense.
3. Run `make test`.
4. Open a PR describing what changed and how you tested it.

CI builds and tests every PR.

## Releasing (maintainers)

1. Bump `version` in `Sources/ClipCore/FluxBarInfo.swift` and write `docs/releases/v<VERSION>.md`, starting with `# FluxBar <VERSION>`.
2. Run `bash scripts/check-release.sh`, `make test`, `python3 Tests/ReleaseScripts/test_release_scripts.py -v`, and `make app`. Verify the result with `bash scripts/verify-release.sh` (`UNIVERSAL=1` for a universal build).
3. Commit and push `main`, then wait for CI to pass. Tag that verified commit and push the tag, for example: `git tag v1.3.0 && git push origin v1.3.0`.
4. GitHub Actions builds and verifies the universal app, ZIP, DMG and checksum files. It uploads all four assets to a draft release before publishing your versioned notes.
   Installed copies pick it up within a day through the in-app updater.
   Keep the asset names `FluxBar.zip` and `FluxBar.zip.sha256`: the in-app updater looks for them.
   A tag with a suffix (`v1.3.0-beta.1`) is published as a pre-release, which the updater skips.

Manual Release workflow runs on branches build downloadable artifacts without publishing. Published releases are preserved on reruns; failed draft uploads can be retried. Both CI and Release use `scripts/verify-release.sh` to check the bundle, both CPU architectures, checksums, ZIP contents and mounted-DMG installation.

The packaging jobs mount the DMG read-only, copy the app into a directory with spaces,
verify its signature and bundled resources, and launch its non-invasive installation check.
This check never installs a helper or changes login items.

To distribute a notarized DMG that opens under normal Gatekeeper settings, configure
`MACOS_CERT_P12`, `MACOS_CERT_PASSWORD`, `SIGN_IDENTITY`, `APPLE_ID`, `APPLE_TEAM_ID`
and `APPLE_APP_PASSWORD` in the release repository's secrets. Without them the workflow
builds an ad-hoc-signed DMG, which requires the graphical **Open Anyway** approval.
The ZIP remains an update payload; the DMG is the primary end-user installer.

By contributing, you agree that your contributions are licensed under the [MIT License](LICENSE).
