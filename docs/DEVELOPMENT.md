# Developing Wakey

## Build and run

Requires Xcode 16 or later (Swift 6) on macOS 13+.

```bash
swift test                                              # unit tests of WakeyCore (see Project layout)
scripts/build-app.sh                                    # → build/Wakey.app, version = latest tag + "-dev" (UNIVERSAL=1 for arm64 + x86_64)
scripts/build-app.sh 0.3.0                              # the same with a version of your choice
open build/Wakey.app
scripts/make-dmg.sh 0.3.0                               # → build/Wakey-0.3.0.dmg
build/Wakey.app/Contents/MacOS/Wakey --status           # print what Wakey detects and decides; changes nothing
build/Wakey.app/Contents/MacOS/Wakey --snapshot /tmp/s  # draw the menu and the windows to PNGs (see Snapshots)
build/Wakey.app/Contents/MacOS/Wakey --version          # "Wakey 0.3.0 (build 123)"; --help lists the options
swift scripts/make-icon.swift assets/icon.png assets    # regenerate assets/AppIcon.png and icon-rounded.png
```

Without a version, the three scripts use the latest tag plus `-dev` (for example `0.2.0-dev`). The build number is
the commit count.

Any other option with two dashes, or `--snapshot` without a folder, prints the usage and exits with status 2. Without
an option, Wakey starts as the real menu bar app: it applies power settings and asks for notification permission.
Options with one dash set a preference for that run only, for example `-autoEnabled YES` or `-language ko`.

Run the bundle rather than `.build/debug/Wakey`: the bare binary has no bundle identifier, so it reads other
preferences than the app (`app.wakey.Wakey`) and reports the helper as unavailable.

Only one Wakey runs at a time. Quit the installed copy before you open a local build: a build with a higher build
number offers to replace the running copy, and any other build opens the running copy's Settings and quits.

`build-app.sh` signs with the first "Developer ID Application" identity in your keychain, or ad hoc if there is none.
Set `SIGN_IDENTITY` to pick one, or `SIGN_IDENTITY=-` for ad hoc. Lid mode only works in a Developer ID build:
macOS runs the privileged helper only when the app and helper are signed by the same team.

To try lid mode from a local build, move `Wakey.app` to Applications, open **Settings › Lid mode › Install…**, and
allow Wakey in **System Settings › General › Login Items & Extensions**.

### Testing lid mode changes

Lid mode (`pmset -a disablesleep 1` through the helper) can't be unit tested end to end, and an ad hoc build can't
run the helper at all. Changes to `LidController`, `Sources/WakeyHelper/` or the lid mode rules in `LidMode.swift`
and `LidSessions.swift` need a hand test with a Developer ID build whose helper is installed and approved. Check at
least: lid mode turns on and off with the work, it ends when Wakey quits or is force quit, the Mac sleeps once lid
mode ends with the lid closed and no display, and `pmset -g | grep SleepDisabled` reads 0 afterwards. When the helper
changes, raise `helperVersionString` in `Sources/WakeyHelper/main.swift`.

## Project layout

```
Sources/WakeyCore/        pure logic, unit tested in Tests/WakeyCoreTests
  Engine.swift              decides sleep block / screen on / lid mode from the inputs
  HeroText.swift            what the menu's hero card says, as L10n keys
  MenuBarPresence.swift     the menu bar icon's state: off, armed, holding, attention
  Release.swift             the release wait, step away ending by itself, the timer's end
  RemoteStandby.swift       "Stay awake between tasks" scopes, remote sessions from netstat
  SleepNotice.swift         when to notify, and how often battery notices may repeat
  LidMode.swift             helper status, retry backoff, sleep after lid mode, lid ownership, lid issues
  LidSessions.swift         the helper's lid mode bookkeeping per app connection
  AgentProcess.swift        recognizes agent processes: app agents, terminal installs, custom names
  ActivityTracker.swift     CPU averages of process trees
  CustomAgents.swift        parses the "Other terminal agents" field
  ClaudeHooks.swift         Wakey's hooks in a parsed ~/.claude/settings.json, the hook script, marker rules
  ClaudeSettingsFile.swift  reads and writes ~/.claude/settings.json: symlinks, permissions, backup
  WallClock.swift           keeps waits their real length when the clock is set
  RunningCopy.swift         whether a running Wakey is older than this one
  LaunchCommand.swift       command-line options and usage
  InstallLocation.swift     where the running copy sits (Applications, ~/Applications, elsewhere)
  L10n.swift                UI strings (en / ko / ja) and the first language of a new install
  HelperProtocol.swift      XPC interface of the helper
Sources/Wakey/            menu bar app
  WakeyApp.swift            entry point, command-line options, one running copy at a time
  AppModel.swift            preferences, polling, applying the engine's decision, --status and diagnostics reports
  System/                   lid, displays, power, power assertions, lid mode helper client, login item,
                            notifications, remote sessions
  Detection/                AI app detection, Claude Code hook installer
  UI/                       menu panel, Settings and Welcome windows, icons, snapshot mode
Sources/WakeyHelper/      privileged helper (SMAppService daemon) that runs `pmset -a disablesleep`
Support/                  Info.plist and the helper's launchd plist
scripts/                  build, DMG, notarization and icon scripts
Casks/wakey.rb            Homebrew cask; this repository doubles as the tap
```

- **Add a UI language:** add a case to `AppLanguage` and a table in `L10n.swift`. The tests fail if a key is missing.
- **Change when Wakey keeps the Mac awake:** edit `Engine.decide` and add a case to `EngineTests`. What the menu says
  about it is in `HeroText` (tests in `HeroTextTests`).

### Other terminal agents

The field in **Settings › Detection › Other terminal agents** is saved as one string under `customAgents` in
`app.wakey.Wakey`. `CustomAgents.names(in:)` keeps runs of ASCII letters, digits, `.`, `_` and `-`, drops shells and
the like (`zsh`, `tmux`, `sshd`, …) and repeats, and keeps at most 20 names. A name matches a process outside an app
bundle by its executable name (a trailing `.exe` removed, case sensitive), or the script or `-m` module that node, bun,
deno or Python runs (without `.js`, `.mjs`, `.cjs`, `.ts`, `.mts`, `.cts` or `.py`). Matches count as terminal agents
(working from 1% CPU) and only while **Terminal agents** is watched. `--status` prints each name's activity; to try
names without saving them:

```bash
build/Wakey.app/Contents/MacOS/Wakey --status -customAgents "aider, opencode"
```

## Snapshots

`Wakey --snapshot <folder>` draws everything from made-up scenarios (`AppModel.Scenario`), so the pictures don't
depend on what this Mac is doing. A scenario fixes what the probes would report (lid, display, power, AI status,
helper, remote sessions) and the session state (timer, pause, release wait, step away). Only models made for
`--status` and `--snapshot` can be frozen, and they never save or apply anything. Look at the PNGs after every UI or
string change, in all three languages: text must not be cut, wrap inside a word or leave a word alone on a line.

| Files | What they show |
|---|---|
| `<scenario>-<lang>-<light\|dark>.png`, and `<scenario>-<light\|dark>.png` with the three languages side by side | The menu in each scenario below |
| `readme-menu-<lang>.png` | The README pictures, from `working`. Copy them to `docs/screenshots/menu-<lang>.png` |
| `settings-<tab>-<lang>-light.png`, `settings-<tab>-en-dark.png` | Every Settings tab at the window's fixed size |
| `settings-<tab>-troubled-<lang>-light.png` | The same with every hint and error a tab can show |
| `settings-general-desktop-en-light.png` | General on a Mac without lid or battery |
| `welcome-<lang>[-dark].png`, `welcome-on-battery-en.png`, `welcome-troubled-<lang>.png` | The Welcome window of a new install, unplugged, and with its hints and errors |
| `menubar-states-<light\|dark>@<1\|2>x[-zoom].png` | Every menu bar icon state, with lid mode, with and without the timer text; `-zoom` is blown up to check pixels |

Menu scenarios:

| Scenario | State |
|---|---|
| `working`, `working-advanced` | Claude and ChatGPT working on AC (with Advanced open) |
| `idle` | Auto on, no AI working |
| `off`, `off-manual` | Auto off; auto off with a switch under Advanced holding |
| `others-block` | Idle while another app blocks sleep |
| `release-wait` | The work ended 2 minutes ago and the release wait runs |
| `paused-on-battery`, `idle-on-battery` | On battery without Keep on battery, working and idle |
| `battery-floor` | Keep on battery on, below the floor |
| `timer-running`, `timer-ended`, `timer-ended-others-block` | The timer counting down, and the pause after it ended |
| `clamshell`, `clamshell-no-helper` | Lid closed with an external display, with and without the helper |
| `lid-needs-install`, `lid-needs-approval`, `lid-failed` | "Keep going with the lid closed" on, with each helper problem |
| `manual` | Two switches under Advanced on |
| `standby`, `standby-remote` | Stay awake between tasks: always, and while an SSH session is connected |
| `desktop`, `desktop-advanced` | A Mac without lid or battery |

To add a scenario, add a `Shot` in `Snapshot.shots`. Keep `working` first: the README pictures come from it.

## Releasing

1. Move the `[Unreleased]` notes in [CHANGELOG.md](../CHANGELOG.md) under a new version heading, for example
   `## [0.3.0] - 2027-01-15`. That section becomes the GitHub release notes.
2. Update the "What's new" line in all three READMEs, and `whatsNew1`–`whatsNew3` (en, ko and ja) in
   `Sources/WakeyCore/L10n.swift`, which Settings › About shows.
3. If the menu changed, render snapshots and copy `readme-menu-<lang>.png` to `docs/screenshots/menu-<lang>.png`.
4. Commit, then tag and push: `git tag -a v0.3.0 -m "Wakey 0.3.0" && git push origin main v0.3.0`.

Pushing a tag such as `v0.3.0` makes GitHub Actions ([build.yml](../.github/workflows/build.yml)) run the tests, build a
universal DMG, sign it with Developer ID, notarize it, publish a GitHub release, point
[Casks/wakey.rb](../Casks/wakey.rb) on `main` at the new DMG (a commit by github-actions, so pull before your next push),
and check that the cask on `main` matches the published DMG. Pushes to `main` and pull requests only test and build,
signed ad hoc when the secrets below are missing. A release needs all of them: without a valid Developer ID identity
or the notarization key, a tag build stops right after the certificate import instead of publishing an ad hoc build.
They live in Settings → Secrets and variables → Actions:

| Secret | Value |
|---|---|
| `MACOS_CERT_P12` | Developer ID Application certificate + private key exported as .p12, then `base64 -i cert.p12` |
| `MACOS_CERT_PASSWORD` | the password chosen when exporting the .p12 |
| `NOTARY_KEY_P8` | App Store Connect API key (Users and Access → Integrations), `base64 -i AuthKey_XXXX.p8` |
| `NOTARY_KEY_ID` | that key's ID |
| `NOTARY_ISSUER_ID` | the issuer ID shown above the keys list |

If a release run fails, release the same tag again from **Actions › Build › Run workflow**, or
`gh workflow run build.yml --ref main -f tag=v0.3.0`. It builds the tagged commit with the current workflow, so the tag
never has to move. Running it again never changes what is already published: when the release already has its DMG, the run
downloads it and updates and checks the cask from it instead of building a new one; the release is created only when it
doesn't exist yet. A release left as a draft (a run stopped while uploading, or a draft made by hand) is published by
the run, and the last check fails while the release is still a draft. A published DMG that isn't notarized stops the
run: delete that asset from the release first, and the next run builds, notarizes and uploads a new one.

To sign and notarize locally instead:

```bash
xcrun notarytool store-credentials wakey   # once; asks for Apple ID, team ID, app-specific password
scripts/build-app.sh 0.3.0 && scripts/make-dmg.sh 0.3.0
scripts/notarize.sh 0.3.0
```

### Opening a build that isn't notarized

Local builds and CI artifacts from branch pushes aren't notarized. Open one via **System Settings → Privacy & Security →
Open Anyway**, or run `xattr -dr com.apple.quarantine /Applications/Wakey.app`.
