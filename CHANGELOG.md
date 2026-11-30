# Changelog

All notable changes to Wakey are listed here, newest first.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.2.0] - 2026-11-30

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

### 0.3.0 — Convenience

- Turn-finished signals from the Codex command-line tool.
- Watch agents that aren't in the list, such as Gemini CLI or aider.
- Automatic updates.
- A command-line tool, for example `wakey hold 2h`.
- A keyboard shortcut to turn auto mode on and off.
- Actions for the Shortcuts app.

### 1.0.0 — Stable

- Settings and behavior are considered stable.
- Documentation covers every setting in all three languages.
