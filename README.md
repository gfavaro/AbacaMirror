<p align="center">
  <img src="Resources/AppIcon.svg" width="96" alt="AbacaMirror icon">
</p>

# AbacaMirror

[![CI](https://github.com/gfavaro/AbacaMirror/actions/workflows/ci.yml/badge.svg)](https://github.com/gfavaro/AbacaMirror/actions/workflows/ci.yml)
[![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)
![Platform: macOS 26+](https://img.shields.io/badge/platform-macOS%2026%2B-lightgrey.svg)

> **AbacaMirror is the successor of CalMirror.** It began as a fork of
> [gravitek-io/macos-calmirror](https://github.com/gravitek-io/macos-calmirror)
> by Thomas Perelle and is now developed independently at
> [gfavaro/AbacaMirror](https://github.com/gfavaro/AbacaMirror), with its own `main`, releases,
> roadmap and release cadence. It does not track, wait for or depend on
> upstream changes. Some changes may be offered upstream as optional
> contributions; see [docs/CONTRIBUTION_MAP.md](docs/CONTRIBUTION_MAP.md).
>
> Upgrading from CalMirror needs no migration: rules, sync records, the
> launchd agent and the Calendar permission carry over (see
> [Data storage](#data-storage)), blockers written by CalMirror are still
> recognised, and `calmirror` keeps working as an alias of the CLI.

AbacaMirror is a small native macOS app that makes your real availability
visible across calendar accounts. It reads the events of one calendar and
creates matching "blocker" events in another, so the busy slots of one
account show up in the other without sharing the event details.

Everything happens locally, through the calendars already configured in
Apple's **Calendar** app. AbacaMirror never connects to Google, Microsoft or any
cloud service.

## The problem it solves

Many of us juggle several calendar accounts: a personal Google calendar, a
work one, a client's Microsoft 365 tenant. When someone asks "when are you
free?", the honest answer depends on *all* of them, but each account only
knows about itself.

Scheduling services can merge accounts, but they require connecting every
account to a third-party SaaS. That is often impossible for a client or
employer calendar (company policy, blocked integrations) and not something
you want to do with confidential data anyway.

AbacaMirror takes a different route: since the Calendar app on your Mac can
already sync all of these accounts, AbacaMirror uses it as the bridge. Events
from the client calendar appear as blockers in the work calendar, the slots
are booked, and the details stay where they belong.

## How it works

**AbacaMirror works exclusively with the macOS Calendar app.** Both the source
and the target calendar are chosen among the calendars the Calendar app
already syncs on your Mac: iCloud, Google, Microsoft 365 / Exchange, CalDAV or
local calendars. AbacaMirror reads and writes them through Apple's EventKit
framework, and the Calendar app's own account sync then pushes the blockers up
to the target provider.

```mermaid
flowchart LR
    subgraph providers [Calendar providers]
        G[Google]
        M[Microsoft 365]
        I[iCloud]
    end
    subgraph mac [Your Mac]
        C[Apple Calendar app]
        CM[AbacaMirror]
    end
    G <-- account sync --> C
    M <-- account sync --> C
    I <-- account sync --> C
    C <-- EventKit --> CM
```

What this means in practice:

- **No credentials, no API keys, no OAuth.** If a calendar shows up in the
  Calendar app, AbacaMirror can use it. Adding an account to macOS is the only
  setup.
- **Works where SaaS integrations are blocked.** If your organisation lets you
  add the account to macOS Calendar but forbids third-party apps, AbacaMirror
  still works because it never talks to the provider itself.
- **Nothing leaves your Mac.** No telemetry, no remote calls.
- **Blockers reach the provider at the pace of the Calendar app's sync**, and
  the Mac must be awake for a sync to run.

### The sync cycle

A launchd agent runs `abacamirror sync` every 15 minutes by default. Choose 5, 10,
15, 30, or 60 minutes in Sync Schedule. Apply the change after an active sync
finishes. The app asks
launchd to run it immediately when you press **Sync Now** or save a rule. In
every case the agent is the only process writing to the calendars. For each
rule it:

1. reads the source events inside the rule's sliding window (for example the
   next 30 days);
2. creates a blocker in the target calendar for every source event that does
   not have one yet;
3. updates blockers whose source event changed (time or, in mirror mode, title),
   detected through content hashing;
4. deletes blockers whose source event was cancelled or moved out of the window.

A blocker is never duplicated inside a target calendar: when several source
events share the same title and time (an organizer re-sending a series, an
account exposing it twice), they are mirrored as a single blocker, and a
AbacaMirror blocker already present with that title and time is reused rather
than recreated. Duplicates left by earlier versions are removed on the next
sync.

Rules can go **both ways** (A→B and B→A). With **Include blocks from other
rules** enabled, they can also be **chained** (A→B, then B→C): each blocker records, in its notes,
the calendars it derives from, and a blocker is never mirrored back into one
of them. Without that guard, two-way rules would bounce blockers between both
calendars forever.

```mermaid
flowchart LR
    E["Event in A"] -->|"rule A→B"| B1["Blocker in B<br/>Origins: A"]
    B1 -->|"rule B→C (chain)"| C1["Blocker in C<br/>Origins: A, B"]
    B1 -.->|"rule B→A: skipped,<br/>A is an origin"| E
```

Two rules are enforced by design: the **source calendar is never modified**,
and in the target calendar AbacaMirror **only touches its own blockers**. Every
blocker carries a "Managed by AbacaMirror" tag in its notes, a human-readable
`Origin:` line naming where it came from, and an `Origins:` line with the
origin calendar identifiers; anything else in the target calendar is left
alone. Blockers written before the rename keep their "Managed by CalMirror"
tag until they change or you run `abacamirror retag`, which rewrites blocker
notes to the current format in one sweep.

### Control chaining

New rules copy only original events. To forward Busy blocks created by other
rules as well, enable **Include blocks from other rules** in the rule editor,
or pass `--allow-chaining` to `abacamirror rules add`.

Existing rules keep chaining enabled for compatibility. Turn the option off on
each existing rule to use only original events. On the next sync, previously
chained copies owned by that rule are removed within its active sync window;
original events and direct copies remain. Loop protection applies in both modes.

For Personal and Family → both Work calendars, and both Work calendars → Personal,
create those six rules with the option off. Work events then stay out of the
other Work calendar, and Family events stay out of Personal.

### Blocker titles

Each rule decides how its blockers are titled:

- **Mirror the source event name** (default): the blocker title is the rule
  title in brackets followed by the source event name, e.g. `[Acme] Tax meeting`.
  When a source event has no title, the blocker falls back to `[Acme] (No title)`.
  If a source event is later renamed, the blocker is updated on the next sync.
- **Fixed placeholder**: enable "Use a fixed placeholder" to title every blocker
  with a static label instead (e.g. `[Acme] Busy`), revealing nothing about the
  source event.

### Privacy

In mirror mode the source event **title** is copied into the blocker, and
only the title. Location, notes, attendees, URL, alarms and recurrence are
never copied in either mode. Choose the fixed placeholder if you do not want
event names to appear in the target calendar. The `Origins:` line of a
blocker only lists opaque local calendar identifiers (UUIDs), but the
`Origin:` line deliberately shows the origin derived from the rule title —
the part before " to " in a directional title like "Leclerc to Personal",
so `Origin: Leclerc` — and a blocker can be traced back at a glance.
Anyone who can see the target calendar can see that label. Rules created before this
option existed keep using their fixed label.

## Requirements

- macOS 26 or later
- At least two calendars configured in the Calendar app (typically from two
  different accounts)
- An Apple Silicon Mac for the prebuilt release archives; building from source
  works on any Mac running macOS 26
- Xcode 26 or later, only if you build from source

## Installation

### From a release archive (recommended)

1. Download `abacamirror-X.Y.Z-macos-arm64.tar.gz` from the
   [latest release](https://github.com/gfavaro/AbacaMirror/releases/latest).
2. Extract it and run the bundled installer:

```bash
tar -xzf abacamirror-X.Y.Z-macos-arm64.tar.gz
cd abacamirror-X.Y.Z
./install.sh
```

The app bundle is ad-hoc signed and not notarized. If macOS refuses to open
it on first launch, allow it from **System Settings > Privacy & Security >
Open Anyway**, or right-click the app and choose **Open**.

### From source

```bash
git clone https://github.com/gfavaro/AbacaMirror.git
cd AbacaMirror
./scripts/install.sh
```

Both installers set up the same three components:

| Component | Location | Purpose |
|-----------|----------|---------|
| GUI app | `/Applications/AbacaMirror.app` | Configure rules, view sync logs |
| CLI | `/usr/local/bin/abacamirror` | Run sync manually or via launchd |
| launchd agent | `~/Library/LaunchAgents/com.gravitek.calmirror.sync.plist` | Automatic sync every 15 min |

Components can also be installed separately:

```bash
./install.sh --app   # GUI app only
./install.sh --cli   # CLI + launchd agent only
```

## First run

1. Open **AbacaMirror** from `/Applications` or Spotlight.
2. Grant **full calendar access** when prompted. Without it AbacaMirror can
   neither read the source nor write the blockers.
3. Create a rule: pick a source calendar, a target calendar, give the rule a
   short title (it prefixes every blocker) and set the sync window in days.
   Tick "Use a fixed placeholder" if you want a static label instead of the
   event names.
4. AbacaMirror syncs the rule right away, then the launchd agent takes over and
   syncs every 15 minutes. Blockers appear in the target calendar on the Mac
   immediately, and on the provider side after the Calendar app's next sync.

The Rules tab also has a **Sync Now** button (circular arrows in the toolbar)
to run the agent on demand, for example after changing events in the source
calendar. Each rule shows when it last synced and what changed, and the
window footer shows the overall sync status. A rule is synced automatically
when it is created, edited or re-enabled.

From the terminal, to run a sync right away or to preview what a sync would do:

```bash
abacamirror sync
abacamirror sync --dry-run
```

## Command line

The GUI and the CLI share the same rules and logs. Everything can be done from
the terminal:

| Command | Purpose |
|---------|---------|
| `abacamirror calendars` | List the calendars available in the Calendar app, with their identifiers |
| `abacamirror rules list` | Show configured rules |
| `abacamirror rules add --title "Acme" --source <id> --target <id> --window 30` | Create a rule (add `--use-placeholder --label "Busy"` for a fixed label) |
| `abacamirror rules enable <uuid>` / `disable <uuid>` / `remove <uuid>` | Manage a rule |
| `abacamirror sync [--rule <uuid>] [--dry-run]` | Run a sync now |
| `abacamirror retag [--dry-run]` | Rewrite blocker notes to the current format (tag + origin label) |
| `abacamirror logs [--limit N]` | Show recent sync executions |
| `abacamirror status` | Show calendar access, agent state and rule summary |
| `abacamirror agent install` / `uninstall` / `status` | Manage the launchd agent |
| `abacamirror version` | Print the installed version |

Most commands accept `--json` for scripting. Run `abacamirror --help` for the
full reference.

## Architecture

```
AbacaMirror/
├── Sources/
│   ├── AbacaMirrorCore/          # Shared library
│   │   ├── Models/              # MirrorRule, SyncRecord, SyncLog
│   │   ├── Engine/              # SyncEngine, ContentHasher, BlockerDeduplicator, BlockerNotes
│   │   ├── Storage/             # RuleStore, SyncRecordStore, SyncLogStore
│   │   └── Calendar/            # CalendarService, LaunchdManager
│   ├── AbacaMirrorApp/           # SwiftUI windowed app
│   └── abacamirror/               # CLI (Swift Argument Parser)
├── Tests/AbacaMirrorCoreTests/   # Unit tests for the core library
├── Resources/                   # launchd plist template, app icon (SVG source, mono/composer layers, generated .icns)
├── scripts/                     # Install and release packaging scripts
├── docs/                        # Maintainer documentation
└── .github/                     # CI workflow, issue and PR templates
```

| Component | Purpose |
|-----------|---------|
| **AbacaMirrorCore** | Models, sync engine, storage, calendar access |
| **AbacaMirrorApp** | SwiftUI GUI for rule configuration and log viewing |
| **abacamirror** | CLI invoked by launchd and for interactive use |

## Data storage

| Data | Location |
|------|----------|
| Rules | UserDefaults suite `com.gravitek.calmirror` |
| Sync records (source event to blocker mapping) | `~/Library/Application Support/CalMirror/sync/{ruleId}.json` |
| Sync logs | `~/Library/Application Support/CalMirror/logs/sync-logs.json` |
| launchd agent | `~/Library/LaunchAgents/com.gravitek.calmirror.sync.plist` |
| Agent stdout / stderr | `/tmp/calmirror.stdout.log`, `/tmp/calmirror.stderr.log` |

The `com.gravitek.calmirror` identifiers and the `CalMirror` folder above are
legacy names kept on purpose: macOS keys the Calendar permission grant to the
bundle identifier, and renaming the suite, agent label or data folder would
orphan existing rules and sync records. They are internal only; everything
user-facing is AbacaMirror.

## Uninstall

```bash
# Stop and remove the agent
abacamirror agent uninstall

# Remove installed files
rm -rf /Applications/AbacaMirror.app
sudo rm /usr/local/bin/abacamirror /usr/local/bin/calmirror
```

Deleting a rule (from the app or with `abacamirror rules remove`) also removes
the blockers it created from the target calendar. Delete your rules before
uninstalling if you want the target calendar cleaned up.

## Development

```bash
swift build                     # build every target
swift test                      # run the unit tests
swift run abacamirror calendars   # run the CLI from source
open Package.swift              # open in Xcode
./scripts/generate-icon.sh      # regenerate Resources/AppIcon.icns after editing the SVG
```

The app icon is Everforest B1 "twin calendars + sync": a sage and a cream
calendar with a sync disc on an Everforest dark squircle (`Resources/AppIcon.svg`,
rendered to `Resources/AppIcon.icns` by the script above). The avocado lives in
the name only. `Resources/AppIcon-mono.svg` is the single-colour layer for
macOS 26 Tinted and `Resources/composer-*.svg` are the Icon Composer layers;
both are source assets for a future `.icon` bundle, which is not wired into
the build yet, so Tinted currently falls back to the system's automatic
treatment of the `.icns`.

The [dependencies](Package.swift) are limited to Apple frameworks (EventKit,
CryptoKit) and [Swift Argument Parser](https://github.com/apple/swift-argument-parser).

## Contributing

Contributions are welcome, from bug reports and provider compatibility
feedback to code. Please read [CONTRIBUTING.md](CONTRIBUTING.md) for the
workflow, the coding guidelines and the safety invariants every change must
respect, and [SECURITY.md](SECURITY.md) to report a security or privacy issue
privately.

Some ideas that would make good first contributions:

- a Homebrew tap for the CLI and app,
- a notarized build so Gatekeeper stops asking on first launch,
- an Intel (x86_64) or universal release archive,
- a configurable sync interval.

Releases are cut by maintainers following [docs/RELEASING.md](docs/RELEASING.md).

## License

AbacaMirror is released under the [Apache License 2.0](LICENSE).
