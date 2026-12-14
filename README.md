# Burrow

A native macOS GUI for the open-source [Mole](https://github.com/tw93/mole) CLI (`mo`).

Burrow doesn't reimplement any cleanup logic. Every scan, preview and deletion is
done by your installed `mo`, so Mole's safety checks, whitelists and operation
log still apply. Burrow reads Mole's JSON output where it exists, shows dry-run
results natively, and runs anything that can prompt (sudo passwords, Mole's
pickers and confirmations) in an embedded terminal.

> Burrow is unofficial and isn't affiliated with or endorsed by the Mole project.
> Mole's trademark policy asks forks not to use the Mole name or logo, hence
> the different name and icon. "Mole for Mac" (mole.fit) is a separate,
> proprietary app.

## Feature map

| Burrow pane | Mole command(s) | How it's shown |
|---|---|---|
| **Status** | `mo status --json`, `mo status --watch` | Live native dashboard: health score, CPU/per-core, memory, disks, SMART, network, power, thermals, Bluetooth, top processes, zombies, high-CPU alerts. Also a menu bar readout. **Open TUI** runs `mo status`. |
| **Analyze** | `mo analyze --json [path]` | Native disk explorer: overview, drill-down, breadcrumbs, filter, largest files, Reveal/Quick Look/Copy Path, **Move to Trash** (with confirmation). Quick picks for Home, Downloads, /Volumes and /private/tmp. **Open TUI** runs `mo analyze`. |
| **Clean** | `mo clean --dry-run`, `mo clean`, `mo clean --external <vol>` | Preview parsed into categories with sizes, plus the full file list (`clean-list.txt`). Clean runs in the terminal so Mole can ask for admin rights. Separate card for cleaning OS metadata off external volumes. |
| **Uninstall** | `mo uninstall --list`, `mo uninstall --dry-run <apps>`, `mo uninstall [--permanent] <apps>` | Sortable, searchable app table with icons, source (App/Homebrew/…) and size. Multi-select, removal preview, and the real uninstall in the terminal where Mole shows its final review. |
| **Purge** | `mo purge --dry-run`, `mo purge`, `mo purge --yes`, `--include-empty` | Preview of default selections, Mole's interactive picker in the terminal, and a confirmed non-interactive mode. Scan paths edited inline. |
| **Installers** | `mo installer [--dry-run]` | Opens Mole's installer picker in the terminal (it always needs interactive selection). |
| **Optimize** | `mo optimize --dry-run`, `mo optimize` | Per-task preview, and toggles that write the optimize whitelist. |
| **History** | `mo history --json --limit N` | Sessions and individual deletions with filters. Opens the log folder. |
| **Protection** | `~/.config/mole/whitelist`, `whitelist_optimize`, `purge_paths` | Native editors equivalent to `mo clean --whitelist`, `mo optimize --whitelist` and `mo purge --paths`. The cache catalog is read live from your installed Mole, so new entries show up automatically. Supports custom paths/globs, reset to defaults, and optimize path exclusions. |
| **Terminal** | `mo [anything]` | Full embedded terminal with Mole's interactive menu, an argument field and presets. |
| **Settings** | `mo --version`, `mo update [--force/--nightly]`, `mo remove`, `mo touchid`, `mo completion` | CLI location/override, version info, update channels, Touch ID for sudo, shell completion, Raycast/Alfred launchers, status TUI prefs (`status_prefs`: cat, CPU cores), status alert flags (`--proc-cpu-*`), debug mode (`--debug`), turning off the operation log (`MO_NO_OPLOG`), uninstall-to-Trash vs `--permanent`, terminal font size, and removing Mole. |

If `mo` isn't installed, Burrow offers to install it with Homebrew or with the
official install script (into `~/.local/bin`).

## Build

Requires macOS 14+ and Swift 5.10+ (Xcode or just the Command Line Tools).

```bash
cd Burrow
scripts/build-app.sh          # release build -> build/Burrow.app
scripts/build-app.sh --open   # build and launch
```

The script builds the Swift package, generates the icon, writes `Info.plist`
and ad-hoc signs the bundle. If only the Command Line Tools are installed and
the macOS 27 SDK's SwiftUI macro plugin is missing, it falls back to the newest
older SDK automatically.

For development: `swift run` (add `SDKROOT=…/MacOSX26.5.sdk` in the CLT-only case).

### Self-test

```bash
build/Burrow.app/Contents/MacOS/Burrow -selftest YES
```

Runs every **read-only** integration against your installed `mo`: catalog
loading, status/analyze/history/uninstall-list JSON, all dry-run previews, the
uninstall preview, report parsing, and the embedded PTY terminal. It prints
PASS/FAIL per check and never changes anything on disk beyond what Mole's own
dry runs log.

## Notes

- **Full Disk Access**: grant it to Burrow (Settings → Files) so Mole can read
  protected folders during Analyze, Clean and Installers. Without it some scans
  come back partial or time out.
- **Admin rights**: Burrow never runs Mole as root. Mole asks for your password
  inside the terminal sheet when it needs it; Touch ID works if you enabled it
  for sudo.
- **Dependencies**: [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm)
  1.11.2 (MIT) for the terminal. It's pinned to the last release that builds
  without Xcode's Metal compiler.
