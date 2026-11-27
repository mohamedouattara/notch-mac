# Changelog

All notable changes to Notch are listed here. Versions follow [Semantic Versioning](https://semver.org).

## [Unreleased]

### Efficiency

- Learn model latency from user requests and drop the four automatic benchmark probes that could run when opening the chat.
- Reuse unchanged Codex usage snapshots and combine overlapping disk refreshes.
- Publish one activity update for the list and its visibility, and reuse the expiry timer while its deadline is unchanged.
- Generate the title and optional project in one request. Generate missing history titles on demand, and defer background organization when neither agent has enough usage available.
- Update handoff briefs with the existing brief and the messages written since it was made.

### Attention and chat

- Show the built-in display brightness after brightness key presses. Enable the indicator from the Media menu.
- Keep approvals visible when Notch cannot identify the active terminal tab and show separate hook diagnostics for Claude Code and Codex.
- Drop images or files on the notch or the chat to analyze them. Images (up to four, sent as JPEG of 1,568 px at most) go to Claude Code as image blocks and to Codex with `-i`; text, CSV, code and PDF are read as before. The file button accepts images too.
- Simplify the chat layout: one header line with the model menu, and a single composer card holding the field and a quiet row of tools (attachments, Web, Terminal, Ephemeral, quick actions, depth).
- Save chats by default, as in ChatGPT or Claude, with an Ephemeral switch per conversation. Control–Option–Space brings back the last conversation when it was closed less than 30 minutes ago; Command–N or Command–K starts a new one.
- Open the chat on a home palette: one field asks, searches titles and messages of saved chats (accents ignored), and lists history by day with pin, rename and delete. Arrow keys choose a row.
- Type `/` for commands in French or English (`/terminal`, `/web`, `/debat`, `/ephemere`, `/traduire`…). Text after a command is sent or transformed; Tab completes.
- Alert for agent requests when the terminal is minimized or hidden.
- Add a Terminal option to the chat, next to Web: Claude Code or Codex can run commands on the Mac, and each command is shown in full for approval in the chat. Unanswered requests are denied.
- Open chat directly from the idle notch. See the five most recently saved conversations and resume one with a click.
- Attach text, CSV, code and text-based PDFs for analysis, or create images and animated GIFs with Codex and preview them in the conversation.
- See input, output and cached tokens by model and the provider quota windows reported by the CLIs.
- Handle chat shortcuts in the floating panel and send macOS banners for agent attention requests, including Codex permission hooks.

- Resize the chat by dragging its corner, or maximize and reset it from the header. The chosen size is remembered.
- Run summarize, rephrase, translate and explain on the draft, last answer or clipboard from the chat composer.
- Prioritize pending agent requests around the notch and open their activity list with Control–Option–A.
- Configure app notification previews individually and hide their text when sharing your screen.
- Replay a sample activity and check the state of Claude Code, Codex and SysMon integrations locally.
- Choose the chat model and reasoning effort without starting a new conversation. On quota errors Quick chat can continue with the other CLI, and two-agent modes show why they are paused.
- Highlight fenced code in completed chat and quick-action answers, with the original text preserved when copied.
- Use pointer events for hover closure. Stop the audio tap when the player is out of view, and stop the media helper when the island is hidden, locked or quit.

### Added
- Dynamic Island behaviour: click an activity to open its app or terminal; progress ring in the folded island; progress bar in rows.
- App notifications mirrored from Notification Center (Full Disk Access, read-only, event-driven), one entry per app.
- Media player: artwork, progress, controls, live audio spectrum (Core Audio process tap, macOS 14.2+), `notch media` command.
- Lock screen: Notch sleeps while the Mac is locked and relays important events as macOS notifications.
- Chat: Markdown renderer (headings, lists, tables, code blocks with language and copy), model and duration under each answer, copy, regenerate, second opinion and stop buttons, "Local CLIs · no API key" badge.
- English interface with a French translation (menu > Language); agents answer in the language of the question.
- `notch open [seconds]` and `/open` route to open the island from scripts.
- Continuous integration: build, Swift and script checks, localization keys, eval harness self-test.
- Web access in the chat (Claude Code `WebSearch`/`WebFetch`, Codex `--search`), off by default, with a "searching the web" indicator and sources requested.
- History button in the chat header, explicit Keep/Kept label, and a notice telling where a kept conversation can be found.

### Changed
- Chat header on two rows so every control stays readable.
- Verified, Debate and Second opinion use at least Claude Sonnet (high effort) and Codex GPT-6.2-Sol (high); demanding questions use Claude Opus and xhigh; the synthesis uses Claude Opus (xhigh). Agents end with `ANSWER:`.
- Media commands are sent through a process spawned as its own responsible process (macOS ignored them when attributed to Notch).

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
