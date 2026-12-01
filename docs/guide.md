# Using Notch

[← Back to the README](../README.md)

This guide explains everything you see and can do in Notch: the island, quick actions and the chat. Read it after the scenarios of the README; it assumes Notch is installed.

## Contents

1. [How do I read the island at a glance?](#1-how-do-i-read-the-island-at-a-glance)
2. [How do quick AI actions and the chat work?](#2-how-do-quick-ai-actions-and-the-chat-work)
3. [What are the known limitations?](#3-what-are-the-known-limitations)
4. [Quiz](#quiz)

---

## 1. How do I read the island at a glance?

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

## 2. How do quick AI actions and the chat work?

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
- **Browser** lets the agent use your own Chrome: Claude in Chrome for Claude Code, Playwright MCP in extension mode for Codex (`./install.sh --browser`). Within a conversation, Codex keeps working in the same tab; a new conversation opens its own. The answer shows the page the agent is on, updated after each of its actions, so you can follow without switching to Chrome; ↗ brings that tab forward. Reading pages runs freely; clicking, typing, sending forms and running scripts wait for approval.
- When Notch refuses a call by itself (a rule, a timeout, a tool that is off), the chat says so and never presents it as your refusal.

Claude Code runs with `--permission-prompt-tool stdio` and sends each permission request to Notch. Codex runs behind a `PreToolUse` hook (`tools/codex-approval`) that asks Notch and denies when Notch gives no clear answer.

#### Assistant mode

Turn it on in the settings or from the **+** menu. Hold **⌃⌥Space**, speak, release: Notch transcribes (macOS speech recognition), acts and answers aloud. Typed messages get the same treatment while the mode is on.

- Turning the mode on turns on **web, terminal and browser**. Turn one off (in the composer or in **Settings › Assistant mode › Tools**) to keep it out of the assistant's reach; turning the mode off restores your previous choice.
- **Autonomy**: *Always ask* (default: every action waits for you), *Safe by default* (reads, opens and ordinary commands run; deleting, sending, buying, installing or changing settings wait), *Full access* (everything runs except obviously destructive commands such as `sudo`, `rm -rf /` or disk formatting, which always wait for your approval).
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

[Watch the chat demo with a SQL code block and a follow-up in French](media/notch-chat.gif).

Where saved conversations are stored:

| What | Location |
|---|---|
| Conversations and messages, pins, glossaries (with a full-text index) | `~/Library/Application Support/Notch/notch.sqlite` (500 most recent conversations) |
| Claude Code session (full context, used to resume) | `~/.claude/projects/-Users-<you>-Library-Application-Support-Notch-workspace/<session-id>.jsonl` |
| Codex session | `~/.codex/sessions/…/<session-id>…` |

Removing a conversation from the history (or clearing the history from the menu) also deletes the agent's session file.
- With Claude Code, one session stays open during the conversation, so follow-up messages do not pay the start-up time again. It is closed after 5 minutes without a message.

> [!NOTE]
> To keep the screen on during a long answer, turn on **Settings › General › Screen › While an answer is in progress**. The screen stays on until the answer ends, then sleeps as usual; with **Only on power adapter** (on by default), it applies only while the Mac is plugged in. Closing the lid still puts the Mac to sleep.

> [!NOTE]
> With several screens, choose where Notch appears in **Settings › General › Screens**: the Mac's screen (default), the main screen, or the active screen. On a screen without a notch, Notch is a pill at the top center.

> [!NOTE]
> In a substantial conversation (10 messages, or a long document), every few messages, Notch notes the conversation's terms and their definitions. The graph button in the chat header (with a spinner while it updates) opens this glossary (correct or delete a term, open the interactive graph); the chats' home opens the graph of all conversations or of a project. The agent receives it when it takes a conversation over. For explanations that teach without being long, choose **Settings › Assistant › Answers › Style › Teaching**.

> [!NOTE]
> **Claude's advisor** (Settings › Assistant): choose Opus or Sonnet, and every weaker Claude model consults it at key moments of a hard answer. Answers improve on complex work, and each consultation uses more of your Claude usage (the advisor reads the conversation). Codex has no advisor.

> [!TIP]
> Hover one of your messages to copy, edit or delete it. Editing restarts the conversation from that message (the answers after it are replaced); deleting removes the message and its answer, and the agent continues without them.

> [!TIP]
> The 📎 count in the chat header lists the files of the conversation: what you attached and what the agent made.

> [!TIP]
> Press ⌘F in a conversation to find a word: the matches are highlighted, Return and ⇧Return go through them. The chats' home searches every conversation, accents ignored. With **Memory** on (Settings › Assistant › Answers), the first message of a new conversation reminds the agent of past conversations on the same subject.

> [!TIP]
> Pin a chart or an image with its 📌 button to see it again later: the pin count in the chat header lists the conversation's pins, and the chats' home shows them all. In the viewer, pinch or ⌘-scroll to zoom and drag to move.

> [!TIP]
> Format a message with the **Aa** menu next to the send button, or with ⌘B (bold), ⌘I (italic), ⌘E (code), ⌘K (link), ⇧⌘X (strikethrough), ⇧⌘C (code block) and ⇧⌘L (list). The agents receive Markdown.

From a script: `notch ask "your question"`.

### Which agent runs them?

| Agent | Account | Notes |
|---|---|---|
| **Automatic** (default) | Claude subscription | The right model for the task, then the fastest ([agents guide](agents.md#3-how-is-the-model-chosen)) |
| Claude Code | Claude subscription | `claude -p` in stream-json mode, one persistent session per conversation; tools only when you turn them on |
| Codex | ChatGPT subscription | `codex exec` with resume; tools only when you turn them on, behind the approval hook |
| Anthropic API | Pay-as-you-go API key | Optional; key stored in the macOS keychain, created at [platform.claude.com/settings/keys](https://platform.claude.com/settings/keys) |

The agent button in the AI bar cycles Automatic → Claude Code → Codex. Defaults and per-agent models are in **Menu > Intelligence**.

**In summary:** your subscriptions answer, with the tools you turned on, and every action on your Mac waits for your approval unless you chose otherwise.

---

## 3. What are the known limitations?

- Hover cannot be tested with synthetic mouse events (macOS does not deliver tracking events for them).
- The timing between Claude Code's `PermissionRequest` hook and its terminal dialog is not documented (see the [agents guide](agents.md#2-how-do-i-approve-claude-code-permissions-from-the-notch)).
- Codex only reports turn completion; a Codex update may rewrite `notify` and remove the relay.
- App notifications need Full Disk Access, and Notch cannot reply to them (macOS has no API for that); clicking opens the app.
- Third-party apps cannot draw on the macOS lock screen: Notch relays important events as standard notifications instead.
- Activities live in memory: they are lost when Notch restarts (SysMon republishes its persistent activities every 5 minutes).
- Mermaid and Vega-Lite previews need the network once to load their pinned libraries; SVG and HTML previews work offline.
- Claude's usage share is known after a Claude answer or a refresh; without the optional status-line relay it is not updated while you work in the terminal.
- With a free Apple developer team the signature expires after 7 days: run `./install.sh` again.

**In summary:** most limits come from macOS or the CLIs; each one has a workaround above.

---

## Quiz

Check what you remember. Click a question to see the answer.

**1. Which key adds a new line in the chat without sending the message?**

<details>
<summary>Answer</summary>

**⇧Return** (or ⌥Return). Return alone sends, or queues the message while an answer runs.

</details>

**2. You turn assistant mode on but do not want it to use your browser. What do you do?**

<details>
<summary>Answer</summary>

Turn the Browser tool off in the composer, or untick it in **Settings › Assistant mode › Tools**. Notch remembers it and keeps the browser out of the assistant's reach.

</details>

**3. Why do older charts in a conversation show a **Show the preview** button?**

<details>
<summary>Answer</summary>

Each live preview runs a web engine. Only the last answer renders live, so Notch stays light on energy.

</details>
