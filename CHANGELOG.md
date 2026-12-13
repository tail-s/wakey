# Changelog

All notable changes to Wakey are listed here, newest first.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.3.0] - 2026-12-14

Claude Code in the Claude app is detected again, and the menu says more plainly what Wakey is doing.

### Added

- **Watch other terminal agents.** Type their command names, such as `aider` or `opencode`, under Settings › Detection › Other terminal agents, and Wakey watches them like `claude` and `codex`. The field works while Terminal agents is on, and says so when it's off.
- **A welcome window** the first time you open Wakey: it shows the menu bar icon to look for and offers Launch at login, lid mode, Claude Code signals, notifications and Keep on battery.
- **The menu tells you more:** the minutes left before Wakey lets go, when a switch under Advanced is what keeps the Mac awake, when another app blocks sleep, and why Wakey is paused on battery, with a button to turn on Keep on battery.
- **Lid mode problems show up with a fix,** in the menu and in Settings › Lid mode: the helper needs installing (Install…) or your approval (Open Login Items…), lid mode failed, it needs Keep on battery, or sleep was left turned off for the whole Mac.
- **A notification when AI work starts, or you step away, while Wakey is paused on battery.** Battery notices don't repeat for every new task while the Mac stays unplugged.
- **Report an Issue… and Copy Diagnostics** in Settings › About. The diagnostics are a plain text report for bug reports, without your prompts, code or user name.
- **Only one Wakey runs at a time.** Opening a newer version while an older one runs (also after replacing the app in place) asks "Another version of Wakey is running" and offers to quit the old one and open the new one. Opening Wakey again while it runs opens Settings.
- A warning in Settings › General when notifications are turned off for Wakey in System Settings, with a button that opens them.
- ⌘W and Esc close the Settings window.

### Changed

- **The timer no longer switches Wakey off for good.** When it ends, Wakey lets the Mac sleep until you next wake the screen, then turns back on by itself. Before, it turned *Stay awake while AI works* off and saved that.
- **The timer is now called "Turn off after",** and **Always** is now **Never**. Its buttons are dimmed while nothing is on, and turning everything off stops the countdown.
- **Switches under Advanced now work on battery,** down to the battery floor, even without Keep on battery. Before, they stopped as soon as you unplugged.
- **Turn off screen and step away now ends by itself** once the AI has finished (after the *Release after AI finishes* time), instead of keeping the Mac awake until you come back.
- **Settings has a Lid mode tab:** the helper, the clamshell switch and the heat switch moved there from General.
- **With Claude Code signals, a session you start in a terminal now shows as a Terminal agent** and follows the Terminal agents switch, instead of counting as Claude.
- **New installs start in your Mac's language** (English, Korean or Japanese) instead of English. If you've changed any setting before, Wakey keeps the language it had.
- **The menu bar icon has a shape for each state:** a moon with a slash while Wakey keeps the Mac awake, a moon with "z" while it waits for AI work, an outline while it's off, and a "!" when it needs you.
- **A tidier menu:** the lid card shows whether the lid is open or closed and whether a display is connected, the "Detected" line shows only while Wakey is off, and Advanced shows how many of its switches are on and opens by itself when one is. Macs without a lid or a battery no longer show the lid controls or Keep on battery.
- **Full changelog and README** in Settings › About open on GitHub (the README in your language) instead of a Markdown file in a text editor.
- VoiceOver reads the menu bar icon's state, each switch's name together with its note, and whether Advanced is open. Status and error text has more contrast.
- New installs are asked about notifications in the welcome window instead of at launch.

### Fixed

- **Claude Code in the Claude app is detected again.** In December 2026 the Claude app moved its Claude Code builds to another folder, and Wakey 0.2.0 stopped seeing that work, so the Mac could sleep in the middle of it.
- **Claude Code installed with npm is detected again** in the terminal. The current npm package runs as `claude.exe`, which Wakey didn't know.
- **Claude Code signals no longer keep the Mac awake for hours after a turn that didn't finish**, for example when you interrupted it, it hit an API error, or a permission prompt is waiting. A session now counts as working until 15 minutes after its last prompt or activity.
- **In clamshell mode, turning off or unplugging the monitor no longer ends lid mode while AI works,** so the Mac doesn't fall asleep then.
- **The Mac really goes to sleep when "Keep going with the lid closed and no display" ends.** Before, macOS could refuse the request, and the closed Mac stayed awake.
- **Lid mode turns off when its helper stops:** when the Mac shuts down, when you remove the helper, or when Wakey is switched off in Login Items. Removing the helper turns lid mode off first.
- **When the lid mode helper fails, the menu says so** instead of saying lid mode is on, and Wakey waits longer before each new try instead of asking again at once.
- **Claude Code signals:** hooks whose script went missing are repaired, and hooks synced from another Mac (with another user name) show as not added; Add writes them in a form that works on every Mac. A `~/.claude/settings.json` that is a symlink stays a link and keeps its permissions, and a file that isn't valid JSON, or whose hooks aren't in Claude Code's format, is left untouched with a clear message. A stray file such as `.DS_Store` in Wakey's sessions folder no longer counts as Claude working.
- **Setting the Mac's clock back** no longer makes the release wait, step away, the timer or *Stay awake between tasks* last longer.
- **The menu says "Awake between tasks" only while that really holds,** not while Wakey is paused on battery or the battery floor let go.
- **Turning Keep on battery off, or raising the battery floor,** while work is held no longer posts a notice that tells you to undo it.
- A timer that ran out while the Mac slept no longer posts its notice when the Mac wakes.
- Launch at login shows an error only when the change really failed, and blames the app's location only when Wakey isn't in Applications.
- Only Codex inside the ChatGPT app (or OpenAI's Codex app) counts as ChatGPT working; a `codex` that another app bundles no longer does.
- **Clearer wording in all three languages:** one name per setting (in Korean and Japanese, *Stay awake between tasks* is 작업 사이에도 깨어 있기 and タスクの合間も起きておく everywhere), "paused" no longer reads as "crashed" in Korean, and lines no longer break inside a word.

### For developers

- `--snapshot` draws the menu from fixed scenarios (working, idle, off, release wait, on battery, timer, clamshell, lid mode problems, standby, a desktop Mac and more), every Settings tab, the welcome window and every menu bar icon state, so the pictures no longer depend on what the Mac is doing. See `docs/DEVELOPMENT.md`.
- `--status` reports more: auto, timer, switches, step away, release wait, the lid mode helper, `SleepDisabled`, other terminal agents, the menu bar state and other running copies. New `--help` and `--version`; an unknown option with two dashes, or `--snapshot` without a folder, exits with status 2 instead of starting the app.
- The hooks Wakey adds name their script as `$HOME/Library/Application Support/Wakey/wakey-claude-hook.sh`, so a settings file synced between Macs works on each.
- Lid mode helper version 2 keeps lid mode while any app connection wants it, and turns sleep back on when launchd stops it (SIGTERM).
- A tag build stops right after the certificate import when there is no valid Developer ID identity or no notarization key, instead of publishing an ad hoc build. Running a release again reuses the notarized DMG it already published instead of building over it, publishes a release left as a draft, and a last step checks that the release is public and the Homebrew cask on `main` matches it.
- `scripts/build-app.sh`, `make-dmg.sh` and `notarize.sh` default to the latest tag plus `-dev` (for example `0.3.0-dev`) instead of `0.1.0`.
- The app bundle no longer contains the README and changelog files.

## [0.2.0] - 2026-12-13

Better feedback and more accurate detection.

### Added

- **Choose how long to stay awake between tasks:** always, only while someone is connected over SSH or Screen Sharing, or up to 1 or 3 hours after the last AI task. The menu shows who is connected.
- **Notifications** when Wakey lets the Mac sleep because the battery reached your floor, the power adapter was unplugged, the Mac got hot, or the timer ended. Turn them off in Settings › General.
- **Time left on the timer** next to the menu bar icon.
- **Install with Homebrew:** `brew tap tail-s/wakey https://github.com/tail-s/wakey` and `brew install --cask tail-s/wakey/wakey`.

### Fixed

- Claude Code started from the terminal is now detected when it was installed with Claude Code's own installer or with npm, and Codex when it was installed with Homebrew.
- With Claude Code signals added, a Claude Code session that quits or crashes without finishing no longer keeps the Mac awake for hours. Wakey updates its hook script by itself; you don't need to add the signals again.
- In clamshell mode without the lid mode helper (or while the Mac is hot), the menu said lid mode was on. It now says lid mode is off and that turning off the monitor will sleep the Mac.
- The Claude and ChatGPT apps no longer count as working just because they block sleep themselves, which they can keep doing for days while idle. Wakey now looks at how busy Claude Code and Codex in those apps are, including the commands they run, averaged over a minute. Terminal agents are measured the same way, so waiting on the model no longer looks idle.

### For developers

- Release builds retry stapling the notarization ticket up to 5 times, so a dropped connection to Apple no longer fails the release.
- Each release updates `Casks/wakey.rb` on `main` with the new version and checksum.

## [0.1.0] - 2026-11-05

The first release.

### Added

- **Stay awake while AI works.** One switch keeps your Mac awake only while Claude, ChatGPT (Codex), Antigravity or terminal agents are working, and lets it sleep when they're done.
- **Automatic protection.** Wakey checks the lid, external display, power and temperature, and blocks only the sleep that would stop your AI. The screen still turns off and locks as usual.
- **Lid mode.** Keeps going with the lid closed, even with no display or power. In clamshell mode it turns on by itself, so turning off the monitor won't put the Mac to sleep. Needs a one-time approval in System Settings.
- **Stay awake between tasks**, for remote access such as controlling Claude from your phone.
- **Timer** (30 min, 1 hr, 2 hr or always) and **Turn off screen and step away**.
- **Keep on battery**, with a battery floor of 10%, 20% or 30%.
- **Advanced** switches: Prevent sleep, Keep screen on, Stay awake with lid closed.
- **Claude Code signals.** Optional hooks for exact start and finish detection, added from Settings with a backup of your settings file.
- **Safety.** Lid mode turns off by itself when Wakey quits or crashes, when the Mac gets hot, or at your battery floor.
- **English, Korean and Japanese**, and **System, Light and Dark** appearance, all switchable in Settings.

### Known limitations

- Lid mode hasn't been tested on many Macs yet. The first time you close the lid with it on, check that the Mac doesn't get too warm.
- Antigravity work is estimated from activity, so very short tasks may be missed.

### For developers

- Build from source with `scripts/build-app.sh`. Pushing a `v*` tag builds, signs, notarizes and publishes a release with GitHub Actions.

## Version plan

These versions are planned and may change.

### 0.4.0 — Convenience

- Codex signals: exact start and finish detection through Codex's own hooks, like Claude Code signals.
- Recognize Antigravity's terminal agent `agy` without adding it by hand.
- Detect Cowork in the Claude app, which runs Claude Code in a virtual machine.
- A notice after the Mac slept while AI was working.
- Check for updates from Settings › About, then automatic updates.
- A URL scheme and command-line verbs, for example `wakey hold 2h`.
- Keyboard shortcuts for Turn off screen and step away, and for turning auto mode on and off.
- Actions for the Shortcuts app.

### 1.0.0 — Stable

- Settings and behavior are considered stable.
- Documentation covers every setting in all three languages.
