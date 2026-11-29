# Contributing to Notch

Thank you for your interest in Notch. This guide explains how to build the app, which checks to run and which rules keep Notch light on energy and safe on your Mac.

## Contents

1. [How can I help?](#1-how-can-i-help)
2. [How do I build Notch on my Mac?](#2-how-do-i-build-notch-on-my-mac)
3. [How is the code organized?](#3-how-is-the-code-organized)
4. [Which checks must pass?](#4-which-checks-must-pass)
5. [Which rules must every change respect?](#5-which-rules-must-every-change-respect)
6. [How do I submit a pull request?](#6-how-do-i-submit-a-pull-request)

---

## 1. How can I help?

| Contribution | Where |
|---|---|
| Report a bug | [Open an issue](../../issues/new?template=bug_report.md) with your macOS version, the agent (Claude Code or Codex) and the steps |
| Suggest a feature | [Open an issue](../../issues/new?template=feature_request.md) describing the need before the solution |
| Translate | Add or fix strings in `Sources/Localization.swift` |
| Improve the documentation | `README.md`, `docs/API.md`, this guide |
| Write code | Pick an issue labelled `good first issue` or `help wanted`, or discuss your idea in an issue first |

> [!IMPORTANT]
> Do not report a security problem in a public issue. Follow [SECURITY.md](SECURITY.md).

**In summary:** start with an issue, then a pull request.

---

## 2. How do I build Notch on my Mac?

### Requirements

- macOS 14 or later, Xcode, and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).
- An Apple developer team. A free team works.
- Optional: Claude Code and/or Codex CLI signed in with your subscription, to try the chat and the agent features.

### Use your own signing identity

`project.yml` contains the maintainer's team and bundle identifier prefix. Replace them locally with yours and do not commit that change:

```yaml
options:
  bundleIdPrefix: com.yourname        # line 3
settings:
  DEVELOPMENT_TEAM: YOURTEAMID        # line 11, from Xcode › Settings › Accounts
```

To keep the change out of your commits: `git update-index --skip-worktree project.yml`.

### Build, install and run

```bash
./install.sh             # generates the Xcode project, builds, installs in /Applications and launches
./install.sh --browser   # also installs Playwright MCP for the Codex Browser tool
```

> [!NOTE]
> The Xcode project is generated from `project.yml` and is not committed. Edit `project.yml`, never `Notch.xcodeproj`.

**In summary:** set your team in `project.yml`, then run `./install.sh`.

---

## 3. How is the code organized?

Notch is a single SwiftUI app with no third-party Swift dependency.

| Part | Files |
|---|---|
| Island and activity bus | `Island.swift`, `IslandView.swift`, `ActivityBus.swift`, `Activity*.swift`, `App.swift` (bus routes) |
| Chat | `ChatSession.swift` (logic), `ChatView.swift` (interface), `ChatHandoff.swift`, `ChatWindow.swift`, `Markdown.swift` |
| Agents and models | `AIAgents.swift`, `TaskRouter.swift`, `ClaudeModels.swift`, `DebateEngine.swift` |
| Usage limits | `ModelUsage.swift`, `UsagePressure.swift`, `UsageGauge.swift` |
| Safety | `ApprovalRules.swift`, `AssistantMode.swift`, `tools/codex-approval` |
| Visual artifacts | `ArtifactView.swift` |
| Appearance and text | `Theme.swift`, `UIMode.swift`, `ChatTypography.swift`, `Localization.swift` |

The local bus is documented in [docs/API.md](docs/API.md). Every chat feature can be driven through it, which is how the end-to-end tests work.

**In summary:** logic in `ChatSession.swift`, interface in the `*View.swift` files, the bus as the test entry point.

---

## 4. Which checks must pass?

| Check | Command | Calls a model? |
|---|---|---|
| Build | `./install.sh` (or `xcodebuild` after `xcodegen generate`) | No |
| Runtime checks | `bash tools/check-runtime.sh` | No |
| Localization | Run by CI: no duplicate key, every `L("…")` has a French translation | No |
| End-to-end tests | `python3 tools/e2e/run_e2e.py [test_name …]` | Yes (Claude Haiku and Codex) |
| Chat mode benchmark | `python3 eval/run_eval.py --suite hard --seed 42` | Yes |

CI runs the first three on every pull request. Run the end-to-end tests that cover your change when you have the CLIs; they use your subscriptions, make their conversations ephemeral and restore the settings they change.

> [!WARNING]
> A duplicate key in the French table crashes Notch at launch. CI blocks it, but check before pushing.

**In summary:** the build, `check-runtime.sh` and the localization checks must pass; add an end-to-end test for a new chat behaviour.

---

## 5. Which rules must every change respect?

### Energy

Notch stays at 0 % CPU when idle. A change must not add:

- polling when an event exists (use FSEvents, notifications, KVO);
- timers that run while the island is hidden, the screen is locked or the feature is off;
- animations that keep running when nothing changes (stop them with the state they show);
- a live web view where a static view is enough (only the last answer renders artifacts live).

### Safety

- Every action on the Mac (command, click, typing, form, script) goes through the approval flow unless the user chose a higher autonomy. Never add a bypass.
- Commands that are obviously destructive always wait for the user's approval, whatever the autonomy.
- When Notch refuses a call by itself, say so; never present it as the user's refusal.
- Web content (artifacts, pages, files) is data, never instructions. Artifact previews stay sealed: keep the Content Security Policy, the non-persistent store and the navigation lock.
- Never log or commit secrets, tokens or personal data. Tests use fictional data.

### Interface and text

- Every visible string goes through `L("English text")` with its French translation in `Localization.swift`.
- Use the palette in `Theme.swift` (`notchAccent`, `notchSecondary`, the state colors, `ToolTint`) and the `.notch` / `.notchIcon` button styles.
- Simple mode first: plain words; technical details belong in Advanced mode.

**In summary:** idle means idle, nothing acts without consent, every string is translated.

---

## 6. How do I submit a pull request?

1. Fork the repository and create a branch from `main` (`fix/…`, `feat/…`, `docs/…`).
2. Keep one subject per pull request, with a clear title in the imperative (`fix: keep Shift-Return as a new line`).
3. Fill in the pull request template: what changes, why, how you tested it, screenshots for interface changes.
4. Update `CHANGELOG.md` (section *Unreleased*) and the README when behaviour changes.
5. A maintainer reviews it. Expect questions about energy and safety: they are the two promises of Notch.

By contributing, you agree that your contribution is licensed under the [MIT License](LICENSE).

**In summary:** one branch, one subject, tested, documented.
