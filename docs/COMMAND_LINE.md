# FluxBar command line

The app bundles `flux` and the compatibility `clip` tool. Install or repair the `flux` symlink in **Control Center → Appearance & System → Command Line**. The installer also links both tools. Existing unrelated executables are preserved.

```sh
flux open                         # full Control Center (alias: flux ui)
flux menubar show                  # show configured module icons
flux menubar hide                  # keep app running with icons hidden
flux menubar status
flux autostart on
flux autostart off
flux autostart status              # live native state, including pending approval
flux autostart fallback            # explicit LaunchAgent fallback
flux update --check                # check without installing
flux update                        # verify, install and restart; interactive confirmation
flux update --yes                  # install without terminal confirmation
flux clip list                     # unpinned recent clips
flux clip list --pinned            # pinned clips only
flux clip stats
flux clip prune --larger-than 5 --type image --dry-run
flux clip prune --larger-than 5 --type image
flux power --help
flux net enable                   # enable monitoring and show the live meter
flux net disable                  # pause monitoring (visible icon says Off)
flux net status                   # running app rates, interface and menu bar state as JSON
flux net --help
```

Prune thresholds use decimal MB. Types are `text`, `link`, `code`, `color`, `image`, `file`. Pruning always preserves pinned clips. `--dry-run` reports count and bytes without deleting. Operations apply to the database, not just visible rows. `clip list --json` and `flux clip list --json` export lightweight metadata, including `byte_size` and `previewText`; use `get` for full clip content.

App control and native login-item commands start FluxBar if necessary, send a request to its process and wait for an acknowledgment. They do not trust a cached defaults boolean or inspect the CLI's own login-item status. A fallback is picked up at the next login. macOS may require approval in General → Login Items.

For a source checkout, use `make dev` then `.build/debug/flux open`. `make dev` creates `.build/dev/FluxBar.app`, starts its Control Center and disables automatic update checks for that session. This is a debug build and uses the same local history/settings as the installed app; run only one FluxBar copy at a time. No Git commit, push, installation to Applications or privileged helper setup is performed by `make dev`.
