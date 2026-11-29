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

[![Watch the 20-second launch video](docs/media/notch-launch.jpg)](docs/media/notch-launch.mp4)

*20-second tour: a usage limit hit mid-answer, Codex taking over, a live chart in the chat, a command waiting for approval. [Watch the video](docs/media/notch-launch.mp4).*

> [!NOTE]
> Notch is open source (MIT) and welcomes contributions: see [CONTRIBUTING.md](CONTRIBUTING.md). It is built and signed locally with your own Apple developer team (a free one works) and is not distributed on the Mac App Store.

![Notch: agent approvals, live activities, app notifications and power events in the notch](docs/media/notch-hero.gif)

Several agents asking at once stack in the folded island with a counter; allow or deny each one without leaving your editor:

![Notch with two Claude Code sessions asking for a permission, one allowed and one denied](docs/media/notch-agents.gif)

**Everything AI in Notch runs through the Claude Code and Codex CLIs installed on your Mac, with your Claude and ChatGPT subscriptions. No API key, no credits.**

### What's new since 0.3

| Feature | What you get |
|---|---|
| Never stuck on usage limits | At 95 % of a window, or when a limit hits mid-answer, the other agent continues with the context, the tools used, the images and a handoff brief written at 85 %. A visible notice says why. When both are limited, the message waits for the reset |
| Usage at a glance | Both agents' 5-hour and weekly windows in the header, with countdowns matching the CLIs and a refresh button; tokens per answer in Advanced mode |
| Visual artifacts | SVG, Mermaid, Vega-Lite and HTML answers render live in the chat (hover, tooltips), with an animated card while they are written, a full-size viewer and one-click save to Downloads |
| Assistant mode | Hold ⌃⌥Space and speak, or type: the assistant turns on web, terminal and browser (you can keep any of them out) and asks before acting, with three autonomy levels |
| Your own browser | The agents can use your Chrome (Claude in Chrome; Codex through Playwright MCP in extension mode). Reading is free, clicking and typing wait for approval |
| Queue and steer | Return queues a message while an answer runs; ⌘Return steers the answer in progress |
| Clipboard and screenshots | Notch offers actions when you copy text or an image or take a screenshot; ⌃⌥S captures an area; ⌘V pastes a ⌘⇧4 screenshot |
| Simple and Advanced modes | Plain words by default; Advanced shows windows, tokens, effort and every model |
| Projects and clean deletion | Chats grouped by project with shared instructions; deleting a chat lists and removes everything it produced |
| Reading aloud and dictation | Answers read with the macOS system voice (can be a Siri voice); dictation in the composer |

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
12. [How can I contribute?](#12-how-can-i-contribute)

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
- Optional, for the Browser tool with Codex: Node.js and the Playwright MCP Bridge extension in Chrome (`./install.sh --browser`).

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

Click the idle notch, choose **Open chat**, or press **⌃⌥Space**. The chat opens on its home: one field asks a question, searches your saved chats, or takes a `/` command. It can also live in its own window with a Dock icon (detach button in the header).

| Key | Action |
|---|---|
| **Return** | Send. While an answer runs: queue the message |
| **⌘Return** | While an answer runs: steer it with this message |
| **⇧Return** or **⌥Return** | New line |
| **⌘1**, **⌘2**, **⌘3** | Quick, Verified (one agent checks the other), Debate |
| **⌘N** or **⌘K** | New conversation |
| **⌃⌥S** | Screenshot of an area or a window, added to the message |
| **Esc** | Close |

#### Conversations

- **History is kept by default**, as in ChatGPT or Claude. Click **Ephemeral** for a conversation erased when closed, including the agent's own session file.
- **Projects** group conversations and give both agents the same instructions. **Organize** sorts chats into projects (interface only: nothing moves on disk).
- **Deleting** a chat first lists what it produced (session files, attachments, generated files) and removes it cleanly.
- **Titles** are short summaries written by a model.
- **Language**: answers follow the language set in the settings, or the language of your message.

#### Tools: web, terminal, browser

Each tool has its own color in the composer when it is on.

- **Web** lets the agent search and read pages, and cite its sources. Answers take longer (about 10 to 15 s instead of 3 to 5 s).
- **Terminal** lets the agent run shell commands on your Mac. Every command is shown in full before it runs, with **Deny**, **Allow**, **Allow for this chat** and **Always allow** (a rule you can review in the settings; risky commands never become rules). An unanswered request is denied after 10 minutes.
- **Browser** lets the agent use your own Chrome: Claude in Chrome for Claude Code, Playwright MCP in extension mode for Codex (`./install.sh --browser`). Reading pages runs freely; clicking, typing, sending forms and running scripts wait for approval.
- When Notch refuses a call by itself (a rule, a timeout, a tool that is off), the chat says so and never presents it as your refusal.

Claude Code runs with `--permission-prompt-tool stdio` and sends each permission request to Notch. Codex runs behind a `PreToolUse` hook (`tools/codex-approval`) that asks Notch and denies when Notch gives no clear answer.

#### Assistant mode

Turn it on in the settings or from the **+** menu. Hold **⌃⌥Space**, speak, release: Notch transcribes (macOS speech recognition), acts and answers aloud. Typed messages get the same treatment while the mode is on.

- Turning the mode on turns on **web, terminal and browser**. Turn one off (in the composer or in **Settings › Assistant mode › Tools**) to keep it out of the assistant's reach; turning the mode off restores your previous choice.
- **Autonomy**: *Always ask* (default: every action waits for you), *Safe by default* (reads, opens and ordinary commands run; deleting, sending, buying, installing or changing settings wait), *Full access* (everything runs except obviously destructive commands such as `sudo`, `rm -rf /` or disk formatting, which are always blocked).
- Each message carries the current date and time, so the agent can answer "what time is it?" or plan relative to today.

#### Visual artifacts

When an answer contains a ```` ```svg ````, ```` ```mermaid ````, ```` ```vega-lite ```` or ```` ```html ```` block, or the agent writes a `.svg` or `.html` file, Notch shows it live in the conversation, as Claude does.

- While the visual is being written, an animated card replaces the raw code.
- Each card offers **Code / Preview**, **Expand**, **Full screen in Notch** and **Save to Downloads** (no dialog, nothing opens elsewhere). Links to a local `.svg` or `.html` file open in Notch too.
- **Security**: the preview runs in a sealed web view: a strict Content Security Policy, no file access, no network except the pinned chart libraries (Mermaid 10.9.1, Vega 5.25.0, Vega-Lite 5.16.3, Vega-Embed 6.24.0 from jsDelivr), a non-persistent data store, no navigation; links open in your browser.
- **Energy**: only the last answer renders live; older visuals show a **Show the preview** button.

#### Never stuck on usage limits

- At **85 %** of a usage window, the agent writes a short handoff brief.
- At **95 %**, or when a limit hits in the middle of an answer, the other agent takes over at the same level, with the conversation, the tools used, the images, the partial answer and the brief. A notice in the chat says that the model switched and why.
- When the first agent's window resets, Notch returns to it.
- When both are limited, your message waits for the next reset (**Stop** cancels it).
- Both agents' 5-hour and weekly windows are in the header, with countdowns matching the CLIs. Codex is read in real time from its logs (FSEvents); Claude from its stream, the refresh button and an optional status-line relay (`tools/configure-claude-statusline.py`).

#### Clipboard, screenshots, files and voice

- **Clipboard**: when you copy text or an image, Notch offers matching actions for a few seconds (adjustable, can be turned off). The clipboard is read once per second only while this option is on, and never while the screen is locked.
- **Screenshots**: ⌃⌥S or the composer button; ⌘V pastes a ⌘⇧4 screenshot; Notch offers to use a screenshot right after you take it.
- **Drop to analyze**: drag images or files onto the notch or into the chat. Up to four images per message; text, CSV, code and PDF files are read as text.
- **Create an image** runs Codex with a dedicated output folder.
- **Read aloud** uses the macOS system voice (choose a Siri voice in *Accessibility › Spoken Content* for the most natural result). **Dictation** uses macOS dictation.

#### Simple and Advanced modes

Simple mode (default) uses plain words and shows the essentials. Advanced mode shows usage windows, tokens and cache, reasoning effort, the reasoning itself and every model. The appearance (light, dark or system), text size, font, width, bubble and accent colors are in the settings.

[Watch the English chat demo with a SQL code block and a follow-up in French](docs/media/notch-chat.gif).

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
| Claude Code | Claude subscription | `claude -p` in stream-json mode, one persistent session per conversation; tools only when you turn them on |
| Codex | ChatGPT subscription | `codex exec` with resume; tools only when you turn them on, behind the approval hook |
| Anthropic API | Pay-as-you-go API key | Optional; key stored in the macOS keychain, created at [platform.claude.com/settings/keys](https://platform.claude.com/settings/keys) |

The agent button in the AI bar cycles Automatic → Claude Code → Codex. Defaults and per-agent models are in **Menu > Intelligence**.

**In summary:** your subscriptions answer, with the tools you turned on, and every action on your Mac waits for your approval unless you chose otherwise.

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
- Mermaid and Vega-Lite previews need the network once to load their pinned libraries; SVG and HTML previews work offline.
- Claude's usage share is known after a Claude answer or a refresh; without the optional status-line relay it is not updated while you work in the terminal.
- With a free Apple developer team the signature expires after 7 days: run `./install.sh` again.

## 12. How can I contribute?

Contributions are welcome: bug reports, ideas, translations, documentation and code. Read [CONTRIBUTING.md](CONTRIBUTING.md) for the setup, the checks to run and the rules that keep Notch light and safe, and [SECURITY.md](SECURITY.md) to report a vulnerability privately.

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
  App.swift                 Entry point, bus routes
  ActivityBus.swift         HTTP/1.1 server on a Unix socket (event-driven, deferred replies)
  Activity*.swift           Activity model, store, styles
  Island.swift, IslandView  Notch shape, panel, hover, animations, rows
  ChatSession.swift         Conversations, agent sessions, approvals, queue, handoff, usage-limit switching
  ChatView.swift            Chat interface, composer, global shortcuts
  ChatWindow.swift          Detached chat window
  ChatHandoff.swift         Context transfer between agents (tool traces, brief)
  AIAgents.swift            Claude Code and Codex runners, models
  TaskRouter.swift          Task level rating and model choice
  ModelUsage.swift          Usage windows read from both CLIs
  UsagePressure.swift       When to switch agents and when to come back
  ArtifactView.swift        Live visual artifacts (sealed web view)
  Markdown.swift            Markdown, code highlighting, links
  AssistantMode.swift       Assistant mode, autonomy, push-to-talk
  ApprovalRules.swift       "Always allow" rules
  ClipboardCard.swift       Clipboard and screenshot offers
  Theme.swift               Palette, accent and secondary colors, button style
  Localization.swift        English source strings and the French table
tools/notch                 Command-line tool for the bus
tools/codex-relay           Codex notify relay
tools/codex-approval        Codex PreToolUse approval hook
tools/check-runtime.sh      Runtime checks without any model call
tools/e2e/run_e2e.py        End-to-end tests through the bus (calls the CLIs)
eval/                       Benchmark of the chat modes
```

See [docs/API.md](docs/API.md) for the bus reference and [CHANGELOG.md](CHANGELOG.md) for the version history.

## License

[MIT](LICENSE) © 2026 Mohamed Ouattara
