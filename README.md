# Notch

**Claude Code and Codex, working as one.**

Notch is one chat for your two AI subscriptions on the Mac. Ask once: Notch picks the right model, and when one agent reaches its usage limit, the other carries on with the whole conversation. It lives in the notch, so your agents, their usage and their requests are always one glance away.

| | What it means |
|---|---|
| **One chat, two agents** | Claude Code and Codex through the CLIs on your Mac and your Claude and ChatGPT subscriptions. No API key, no credits. Quick, Verified (one checks the other) or Debate. |
| **Never stuck** | At 95 % of a usage window, or when a limit hits mid-answer, the other agent takes over at the same level, with the context, the tools used, the images and a handoff brief. |
| **See everything** | Both agents' 5-hour and weekly usage with countdowns, the reasoning, the tools behind each answer, the debate between the models. |
| **Act on your Mac** | Web, your own Chrome and the terminal when you turn them on; every click, entry and command waits for your approval. |
| **Always there** | The notch shows what needs you: agent requests, activity, usage. One click opens the chat; it can also live in its own window. |

The notch started as a "Dynamic Island" for the Mac; it is still how Notch tells you what needs your attention, with event-driven updates and limited background work.

> [!NOTE]
> Notch is a personal project. It is built and signed locally with a free Apple developer team and is not distributed on the Mac App Store.

![Notch: agent approvals, live activities, app notifications and power events in the notch](docs/media/notch-hero.gif)

Several agents asking at once stack in the folded island with a counter; allow or deny each one without leaving your editor:

![Notch with two Claude Code sessions asking for a permission, one allowed and one denied](docs/media/notch-agents.gif)

**Everything AI in Notch runs through the Claude Code and Codex CLIs installed on your Mac, with your Claude and ChatGPT subscriptions. No API key, no credits.**

### What's new in 0.3

| Feature | What you get |
|---|---|
| Dynamic Island behaviour | Click an activity to open the app (or terminal) behind it; live progress ring in the folded island |
| App notifications | Messages, Mail, Slack, Teams… mirrored with their native icon (needs Full Disk Access, read-only, event-driven) |
| Media player | Artwork, progress, play/pause/next/previous, **live audio spectrum** (Core Audio tap, only while playing) |
| Modern chat | Markdown (headings, lists, tables, code blocks with copy), model and duration under each answer, copy, regenerate, second opinion, stop |
| Models you can see | Verified, Debate and Second opinion use at least Claude Sonnet (high) and Codex GPT-6.2-Sol (high); Opus and xhigh for demanding questions; every step shows its model |
| English and French | Interface in both languages (menu > Language); agents answer in the language of your question |
| Volume HUD | Speaker icon and level ring in the folded island when the volume changes (event-driven, devices with a software volume; off with `defaults write com.mohamedouattara.Notch volumeHUD -bool false`, then restart Notch) |
| Brightness HUD | Sun icon and level ring for the built-in display. Enable **Media > Brightness indicator** and grant Input Monitoring to see the level after pressing a brightness key. |
| Lock screen | While the Mac is locked, Notch sleeps and relays important events as macOS notifications |

## Contents

1. [What does Notch do?](#1-what-does-notch-do)
2. [How do I install it?](#2-how-do-i-install-it)
3. [How do I read the island at a glance?](#3-how-do-i-read-the-island-at-a-glance)
4. [How do I follow Claude Code and Codex?](#4-how-do-i-follow-claude-code-and-codex)
5. [How do I approve Claude Code permissions from the notch?](#5-how-do-i-approve-claude-code-permissions-from-the-notch)
6. [How do quick AI actions and the chat work?](#6-how-do-quick-ai-actions-and-the-chat-work)
7. [How is the model chosen?](#7-how-is-the-model-chosen)
8. [How do I publish my own activities?](#8-how-do-i-publish-my-own-activities)
9. [How does Notch stay energy efficient?](#9-how-does-notch-stay-energy-efficient)
10. [What are the known limitations?](#10-what-are-the-known-limitations)
11. [How are the chat modes evaluated?](#11-how-are-the-chat-modes-evaluated)

---

## 1. What does Notch do?

Notch turns the area around the notch into a live status display. Any program can publish an **activity** (a title, a status, an icon, buttons) to a local **activity bus**; Notch decides what to show.

| Source | What you see |
|---|---|
| Claude Code (hooks) | Agent working, waiting for your permission or answer, reply ready |
| Codex (notify relay) | Turn completed, with the start of the last message |
| [SysMon](https://github.com/mohamedouattara/sysmon-mac) | On battery, plugged in with a session report, USB device drawing power, agent keeping the Mac awake |
| Your scripts | Anything: builds, data pipelines, deployments |

It also offers **quick AI actions** on the clipboard and a **quick chat**, both running through your Claude and ChatGPT subscriptions (no API credits needed).

> [!NOTE]
> The interface is in French. This documentation uses English names; the main labels are: Allow = *Autoriser*, Deny = *Refuser*, Summarize = *Résumer*, Rephrase = *Reformuler*, Translate = *Traduire*, Explain = *Expliquer*, Keep = *Garder*.

**In summary:** one glance at the notch tells you what is happening and what is waiting for you.

---

## 2. How do I install it?

### Requirements

- A Mac with macOS 14 (Sonoma) or later. Macs without a notch get a pill drawn at the top of the screen.
- Xcode, [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`) and an Apple developer team (a free team works; set `DEVELOPMENT_TEAM` in `project.yml`).
- Optional: [Claude Code](https://docs.claude.com/en/docs/claude-code) and/or [Codex CLI](https://github.com/openai/codex), signed in with your subscription, for agent tracking, quick actions and chat.

### Build and install

```bash
./install.sh
```

The script builds Notch, installs it in `/Applications`, installs the `notch` and `codex-relay` tools in `~/Library/Application Support/Notch/bin/` and launches the app. Notch registers itself to open at login (you can turn this off in its menu).

> [!WARNING]
> With a free developer team, the signing profile expires after **7 days**. Run `./install.sh` again when Notch stops launching.

**In summary:** run `./install.sh`, then connect your agents (chapter 4).

On first launch Notch shows a sample request. You can replay it from **Try a demo activity** and use **Check integrations…** to see whether the local hooks and relay are configured and when Notch last received an event from Claude Code, Codex or SysMon.

### Package a direct download

On a release Mac with a valid **Developer ID Application** identity, build the universal disk image with:

```bash
bash tools/package-release.sh <Developer-ID-fingerprint> <notarytool-keychain-profile> <output.dmg>
```

The script signs the app and image, submits the image, staples the ticket and checks the mounted app. Set up the Keychain profile using [Apple's notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow).

For the installation test, download the image on a clean macOS profile, drag Notch into Applications and launch it. Check the menu, a demo activity and login settings. The image includes **Notch Tools** for optional terminal integrations. Copy the helpers into `~/Library/Application Support/Notch/bin/`, then configure the desired hooks as described in chapter 4.

---

## 3. How do I read the island at a glance?

- **Collapsed**, the island shows the most important activity and a count when several agent requests are waiting. A playing track can still show its artwork beside an activity.
- **Hover or click** to open the island. The highest-priority agent request stays above the media card, with other activities below.
- **Previews** briefly open the island for 4.5 s. Agent requests take precedence. In **Notifications**, choose **Ignore**, **Show quietly** (the default) or **Open a preview** for each app. **Hide notification previews** shows just the app name for screen sharing.

Every event type has its own icon and system color:

| Event | Icon | Color |
|---|---|---|
| Agent working | sparkles | purple |
| Permission requested | raised hand | orange |
| Waiting for your answer | question bubble | yellow |
| Reply ready | check mark | green |
| On battery | battery (by level) | green, yellow or red |
| USB device on battery | iPhone, Watch, iPad or cable | pink |
| Agent keeping the Mac awake | moon | indigo |

Claude Code and Codex activities show the **native app icon** with a status badge, like iOS notifications.

Notifications fade from the collapsed island after a configurable delay (30 s by default) but stay available on hover. **Action requests stay visible** until you answer them (both settings are in the menu).

### Menu and shortcuts

| Action | How |
|---|---|
| Open the menu | Menu bar icon, or right-click the island |
| Hide the island for 1 hour, or until shown again | Menu |
| Open or close the chat | ⌃⌥Space, from any app |
| Open or close activities | ⌃⌥A, from any app. Return opens the first activity’s source, and Esc closes the island. |
| Close the chat | Esc |
| Quit | Menu > Quit Notch (⌘Q), or `notch quit` |

**In summary:** icon and color tell you the event, hovering tells you the details.

---

## 4. How do I follow Claude Code and Codex?

### Claude Code

Add these hooks to `~/.claude/settings.json` (merge them with your existing hooks):

```json
{
  "hooks": {
    "SessionStart":       [{ "hooks": [{ "type": "command", "timeout": 5, "command": "curl -s -m 1 --unix-socket \"$HOME/Library/Application Support/Notch/bus.sock\" -H \"X-Term: $TERM_PROGRAM\" -H \"X-TTY: $(ps -o tty= -p $PPID)\" --data-binary @- http://notch/hooks/claude-code >/dev/null 2>&1 || true" }] }],
    "UserPromptSubmit":   [{ "hooks": [{ "type": "command", "timeout": 5, "command": "<same command as SessionStart>" }] }],
    "Notification":       [{ "hooks": [{ "type": "command", "timeout": 5, "command": "<same command as SessionStart>" }] }],
    "Stop":               [{ "hooks": [{ "type": "command", "timeout": 5, "command": "<same command as SessionStart>" }] }],
    "SessionEnd":         [{ "hooks": [{ "type": "command", "timeout": 5, "command": "<same command as SessionStart>" }] }],
    "PostToolUse":        [{ "hooks": [{ "type": "command", "timeout": 3, "command": "curl -s -m 1 --unix-socket \"$HOME/Library/Application Support/Notch/bus.sock\" --data-binary @- http://notch/hooks/claude-code >/dev/null 2>&1 || true" }] }],
    "PostToolUseFailure": [{ "hooks": [{ "type": "command", "timeout": 3, "command": "<same command as PostToolUse>" }] }],
    "PermissionRequest":  [{ "hooks": [{ "type": "command", "timeout": 75, "command": "curl -s -m 70 --unix-socket \"$HOME/Library/Application Support/Notch/bus.sock\" -H \"X-Term: $TERM_PROGRAM\" -H \"X-TTY: $(ps -o tty= -p $PPID)\" --data-binary @- http://notch/hooks/claude-code/permission 2>/dev/null || true" }] }]
  }
}
```

- The `X-Term` and `X-TTY` headers let the **Terminal** button bring back the exact tab (Terminal and iTerm2; other terminals are activated).
- The tool-use hooks are lighter (no `ps` call) because they run after every tool.
- If Notch is not running, `curl` fails silently and Claude Code behaves as usual.

### Codex

Codex accepts a single `notify` program. If one is already set (for example by Codex Computer Use), put the relay **in front of it**: the relay calls the original program with exactly the same arguments, then informs Notch.

```toml
# ~/.codex/config.toml
notify = ["/Users/<you>/Library/Application Support/Notch/bin/codex-relay", "<original program>", "<original arguments>"]
```

Without an existing `notify`, use the relay alone: `notify = [".../codex-relay"]`.

The installer also adds a read-only observer to `~/.codex/hooks.json` for permission requests and their lifecycle. Existing hooks are preserved. If Codex asks you to review the new hooks, open `/hooks` in Codex and review the Notch observer. Approve or decline each tool request from Codex.

Notch shows waiting agent requests in the island and sends macOS banners when they arrive. Use **Notifications > Banners when an agent needs attention** to control desktop banners, and macOS System Settings to allow notifications from Notch.

Use **Check integrations…** to see the last received events and check the completion and approval configurations separately. Notch keeps approval alerts visible when it cannot confirm the requesting terminal tab, including when the terminal is minimized.

**In summary:** hooks for Claude Code, a transparent relay for Codex.

---

## 5. How do I approve Claude Code permissions from the notch?

With the `PermissionRequest` hook installed, a permission request appears in the island with three buttons: **Allow**, **Deny** and a terminal icon.

| Case | Result |
|---|---|
| You click Allow or Deny | The decision is returned to Claude Code |
| No answer within the delay (30 s by default) | Notch returns no decision; the terminal dialog takes over |
| You answer in the terminal | The tool runs, Notch removes its request |

While waiting, the hook connection stays open without using the processor. Change the delay or turn the feature off in **Menu > Intelligence**.

> [!WARNING]
> Claude Code's documentation does not state whether the terminal dialog waits for this hook. If the terminal dialog appears late, shorten the delay to 15 s or turn the feature off.

**In summary:** answer from the notch if you want, from the terminal otherwise.

---

## 6. How do quick AI actions and the chat work?

### Quick actions

At the bottom of the open island, the AI bar acts on the **clipboard text**: **Summarize**, **Rephrase**, **Translate** (French ↔ English) and **Explain** (errors, stack traces, SQL, dbt…). The answer streams into the island; **Copy** puts it on the clipboard.

From a script or a keyboard shortcut tool: `notch ai summarize | rephrase | translate | explain`.

### Chat

Click the idle notch, choose **Open chat**, or press **⌃⌥Space**. The first screen shows up to five saved conversations. The chat supports **Return** to send, **Option–Return** for a new line, **⌘1–3** to switch between Quick, Verified and Debate, and **Esc** to close.

- **Resize the chat** by dragging its lower-right corner. The header’s resize menu also offers step-by-step adjustment, **Maximize chat**, and **Reset chat size**. Notch remembers your size and fits it to the display.
- **Quick actions** beside the message field can summarize, rephrase, translate or explain the draft, last answer or clipboard. Notch adds the result to the conversation. Each action uses one agent and leaves the draft intact.

- **Model** lets you pick a Claude Code or Codex model and its reasoning effort for Quick chat. Changes apply to the next message in the same conversation. Notch reuses the current agent session when possible and sends the conversation transcript when switching between CLIs.
- **Model usage** shows input, output and cached tokens by model for requests made through Notch since launch. Claude Code updates from streaming usage events. Codex updates after each turn. The popover also shows the latest subscription usage windows the CLIs reported.
- **Attach a file** reads a local text file, CSV, code or a PDF with selectable text and includes the extracted text with your message. Image-only and locked PDFs cannot be read. The extracted text is kept locally if you save the chat.
- **Create an image** runs a Codex turn with a dedicated output folder. Images and animated GIFs appear below the reply when Codex supplies a valid file. Select the filename to open it or **Download** to save the original file.
- **Usage limits** switch Quick chat to the other installed CLI on demand. Verified, Debate and Second Opinion pause with a reason while either agent is unavailable. The **Model** menu lets you retry two-agent modes after access returns. There are no background quota checks.
- **Code blocks** use syntax highlighting for common languages once the answer finishes. The copy button preserves the original text.

[Watch the English chat demo with a SQL code block and a follow-up in French](docs/media/notch-chat.gif).

- **Ephemeral by default:** when you close the chat, nothing is kept, including the agent's own session file.
- **Keep** (bookmark button, *Garder*) saves the conversation, including attachments and generated images, locally. Reopen it from the chat start screen, **History** or **Menu > Saved conversations**.
- **History** is kept by default. Click **Ephemeral** for a conversation that is erased when closed. Control–Option–Space reopens the last conversation if you closed it less than 30 minutes ago; otherwise the chat opens on its home, where the field searches your saved chats as you type and lists them by day (pin, rename and delete on hover). Command–N or Command–K starts a new conversation.
- **Drop to analyze**: drag images or files onto the notch (the chat opens) or into the chat. Up to four images per message, shown as thumbnails before sending; text, CSV, code and PDF files are read as text. Images are answered in Quick mode.
- **Commands**: type `/` in the field (`/new`, `/web`, `/terminal`, `/quick`, `/verified`, `/debate`, `/ephemeral`, `/image`, `/summarize`, `/rephrase`, `/translate`, `/explain`, or their French names). `/translate Hello` translates the text; without text, quick actions use the clipboard.
- **Web** (globe button) lets the agent search the web and read pages, and asks it to cite its sources. It is off by default because answers take longer (about 10 to 15 s instead of 3 to 5 s); while the agent searches, the island shows *Recherche sur le web…*. Turning it on or off during a conversation restarts the agent session with the same context. With the web on, the task level is at least *Standard*.
- **Terminal** (terminal button) lets the agent act on your Mac by running shell commands. It is off by default. Every command is shown in full in the chat before it runs, with **Deny**, **Allow** and **Allow for this chat**. A request left unanswered for 10 minutes is denied, and stopping or closing the chat denies what is pending. Claude Code runs in manual permission mode and sends each prompt to Notch (`--permission-prompt-tool stdio`); Claude Code still runs read-only commands such as `ls` or `cat` without asking. Codex runs without its sandbox but behind a `PreToolUse` hook (`codex-approval`, installed by `install.sh`) that asks Notch and denies when Notch gives no clear answer. Terminal applies to Quick answers only, not to quick actions, images, Verified or Debate.

Where saved conversations are stored:

| What | Location |
|---|---|
| Messages shown in Notch, title, date, agent, model | `~/Library/Application Support/Notch/conversations.json` (50 most recent) |
| Claude Code session (full context, used to resume) | `~/.claude/projects/-Users-<you>-Library-Application-Support-Notch-workspace/<session-id>.jsonl` |
| Codex session | `~/.codex/sessions/…/<session-id>…` |

Removing a conversation from the history (or clearing the history from the menu) also deletes the agent's session file.
- With Claude Code, one session stays open during the conversation, so follow-up messages do not pay the start-up time again. It is closed after 5 minutes without a message.

From a script: `notch ask "your question"`.

### Which agent runs them?

| Agent | Account | Notes |
|---|---|---|
| **Automatic** (default) | Claude subscription | The right model for the task, then the fastest (chapter 7) |
| Claude Code | Claude subscription | `claude -p`, no hooks, no tools, empty working directory |
| Codex | ChatGPT subscription | `codex exec`, read-only, no MCP servers or plugins, about twice as slow |
| Anthropic API | Pay-as-you-go API key | Optional; key stored in the macOS keychain, created at [platform.claude.com/settings/keys](https://platform.claude.com/settings/keys) |

The agent button in the AI bar cycles Automatic → Claude Code → Codex. Defaults and per-agent models are in **Menu > Intelligence**.

**In summary:** your subscriptions answer, in a sandboxed context, only when you ask.

---

## 7. How is the model chosen?

In automatic mode, capability comes first and latency second.

1. **The task is rated** with local rules (instant, no AI call): action type, length, code or error detected, analysis or design requests.
2. **Only suitable models are kept** for that level.
3. **The fastest of them is used**, based on your recent measurements.

| Level | Examples | Allowed models |
|---|---|---|
| Light | Rephrase, translate, short summary, short question | Haiku or Sonnet |
| Standard | Error, code, SQL, long summary, technical question | Sonnet or Opus |
| Demanding | Strategy, architecture, plan, comparison, deep analysis, very long text | Opus only |

- In a conversation the level **never goes down**; when it goes up, the session switches to the stronger model and keeps its context.
- You can force the level from the chat header.
- Automatic routing measures time to first text on real requests. Opening the chat does not send benchmark prompts. With no recent measurements, each task level uses its first suitable model.
- Codex is excluded from automatic mode because it is about twice as slow (about 7 s to the first text vs 3 s), but stays available manually.

**In summary:** never a model too weak for the task, always the fastest suitable one.

---

## 8. How do I publish my own activities?

Use the `notch` tool or any HTTP client able to use a Unix socket:

```bash
notch put dbt-run '{"title":"dbt run","subtitle":"42 models","status":"working","kind":"build.running"}'
notch put dbt-run '{"title":"dbt run","subtitle":"Done in 3 min","status":"done","kind":"build.succeeded","ttl":600,"peek":true}'
notch done dbt-run
```

The full reference (endpoints, fields, kinds, colors) is in [docs/API.md](docs/API.md).

**In summary:** one command per state change, Notch does the rest.

---

## 9. How does Notch stay energy efficient?

- **Activities and pointer tracking are event-driven.** An activity publishes its list and visibility together. A single timer handles activity expiry. Hover closure uses a one-shot delay after the pointer exits.
- **The folded island uses static indicators.** With **Reduce Motion**, springs and symbol effects become short fades.
- **The activity panel has a fixed size.** The chat resizes on drag or menu events, and a lightweight sensor handles pointer entry and exit.
- **Opening the chat sends no model request.** Automatic routing learns from real replies, and streamed text is redrawn at most 10 times per second.
- **Codex usage refreshes reuse unchanged log snapshots.** Filesystem events keep limits current between refreshes.
- **Pending permission requests use no processor** while waiting.

- **Media is the polling exception.** An `osascript` helper checks the system player once per second during playback and every three seconds otherwise. It only reports changes and stops when Notch is hidden, locked or quit.
- **Audio spectrum only while the expanded player is visible and playing.** A 1,024-point FFT runs at most 20 times per second. Collapsing the island, pausing, enabling Reduce Motion or switching on Low Power Mode stops audio capture.
- **App notifications are event-driven:** a file-system watch on the Notification Center database wakes Notch only when macOS writes a notification.
- **Asleep while the Mac is locked:** no tap, no media watcher, no animation.

Previous baseline on a MacBook Pro M4 Pro (November 2026): **0% CPU** for Notch at rest, **about 0.3%** for the media watcher and **about 1.8% CPU** in total during playback with the live spectrum.

For a before-and-after CPU check, use `top -l 3 -s 5 -pid <Notch PID> -stats pid,cpu` and compare the last two samples. Use the same power mode and window state. During playback, include the media helper PID and measure with the island folded and with the spectrum visible.

Use `notch media` to check whether the spectrum is active. `notch media spectrum-on` and `notch media spectrum-off` change the spectrum preference without restarting Notch.

**In summary:** Notch waits for events and draws only when you look.

---

## 10. What are the known limitations?

- Hover cannot be tested with synthetic mouse events (macOS does not deliver tracking events for them).
- The timing between Claude Code's `PermissionRequest` hook and its terminal dialog is not documented (see chapter 5).
- Codex only reports turn completion; a Codex update may rewrite `notify` and remove the relay.
- App notifications need Full Disk Access, and Notch cannot reply to them (macOS has no API for that); clicking opens the app.
- Third-party apps cannot draw on the macOS lock screen: Notch relays important events as standard notifications instead.
- Activities live in memory: they are lost when Notch restarts (SysMon republishes its persistent activities every 5 minutes).

## 11. How are the chat modes evaluated?

The benchmark uses the running app and both local CLIs. Python and SQLite compute the answer keys. The initial standard suite (seed 42) scored **25/25** in each mode, including both standalone agents. The harder suite adds rounding at multiple stages, business dates across a leap day, Python iterator aliasing and SQL with `NULL` and window functions.

The [first hard run](eval/results/run-20261126-2029.md) completed three of 20 questions before a provider reached its usage limit. All four modes answered those three correctly. The sample is too small to estimate the benefit of debate.

```bash
python3 eval/run_eval.py --suite hard --seed 42 --per-family 5
python3 eval/run_eval.py --resume eval/results/run-20261126-2029.json
```

---

## Project layout

```
Sources/
  App.swift               Entry point, bus routing
  ActivityBus.swift       HTTP/1.1 server on a Unix socket (event-driven, deferred replies)
  Activity.swift          Activity model and store (visibility, expiry)
  ActivityStyle.swift     Event kinds, icons, colors, native app icons
  Island.swift            Notch shape, fixed panel, hover sensor, animations
  IslandView.swift        Island, rows, AI bar, AI result
  ChatView.swift          Chat, global shortcut, keyable panel
  ChatSession.swift       Persistent Claude Code session, Codex resume, saved conversations
  ClaudeCodeAdapter.swift Claude Code hooks and permission requests
  CodexAdapter.swift      Codex notify events
  AIActions.swift         Quick actions, Anthropic API client (optional), keychain
  AIAgents.swift          Agents, models, Codex and Claude Code runners
  TaskRouter.swift        Task level rating
  LatencyBench.swift      Latency measurements and fastest model
  AppMenu.swift           Menu bar menu
tools/notch               Command-line tool for the bus
tools/codex-relay         Codex notify relay
tools/make_icon.swift     Icon generator
```

See [docs/API.md](docs/API.md) for the bus reference and [CHANGELOG.md](CHANGELOG.md) for the version history.

## License

[MIT](LICENSE) © 2026 Mohamed Ouattara
