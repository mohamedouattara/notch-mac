# Changelog

All notable changes to Notch are listed here. Versions follow [Semantic Versioning](https://semver.org).

## [0.2.0] - 2026-11-26

### Added
- Claude Code permission requests answered from the notch (Allow, Deny, Terminal), with a configurable delay before the terminal dialog takes over.
- Quick AI actions on the clipboard (summarize, rephrase, translate, explain) and a quick chat (⌃⌥Space), through the Claude Code and Codex subscriptions; optional Anthropic API key.
- Automatic model choice: task level first (light, standard, demanding), then the fastest suitable model from real measurements.
- Saved conversations, ephemeral by default (the agent's session file is deleted on close).
- Codex support through a transparent `notify` relay.
- Configurable notification duration; action requests stay visible; recent activities on hover.
- Native app icons with status badges, one icon and color per event kind.
- Menu bar menu and right-click menu: hide for 1 hour, hide until shown, launch at login, quit; `notch hide | show | quit | ai | ask`.

### Changed
- Fixed-size window with a hover sensor: smooth spring animations without window resizing, and clicks pass through to the menu bar.

## [0.1.0] - 2026-11-26

### Added
- Notch island with collapsed wings, hover expansion and peeks.
- Local activity bus on a Unix socket, `notch` command-line tool.
- Claude Code hooks: working, waiting, reply ready.
- Energy events from SysMon.
- App icon and Reduce Motion support.
