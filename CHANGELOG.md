# Changelog

All notable changes to Notch are listed here. Versions follow [Semantic Versioning](https://semver.org).

## [Unreleased]

### Chat that never stops

- Switch to the other agent at 95 % of a usage window or when a limit hits mid-answer, with the conversation, tool traces, images, the partial answer and a handoff brief written at 85 %; show a notice; return after the reset; queue the message until the reset when both agents are limited.
- Show both agents' 5-hour and weekly windows in the header with countdowns and a refresh button; read Codex usage in real time from its logs and Claude usage from its stream (optional status-line relay).
- Command progress (Advanced mode): while the agent runs a command, the working line shows it with its processor use over the last minute and whether it is active or waiting (no processor use for 20 s: network, a lock, an input, or stuck); unfolded, every process with its CPU, memory and running time. Seen by macOS, since neither Codex nor Claude Code report a command's output before it ends; sampled every 2 s only while shown.
- Side chat (⌘J, or the bubble in the header): ask about a term or a detail in a panel beside the conversation. It knows the whole conversation and adds nothing to it; answered by the conversation's agent on its light model, kept while Notch runs.
- Edit or delete one of your messages (on hover: copy, edit, delete). Editing restarts the conversation from it with the new wording; deleting removes it and its answer, for the agent too.
- Queue messages while an answer runs (Return) and steer the answer in progress (⌘Return). Shift–Return inserts a new line.

### Visual artifacts

- Render SVG, Mermaid, Vega-Lite and HTML blocks, and `.svg` or `.html` files written by the agent, live in the chat inside a sealed web view (Content Security Policy, no file access, non-persistent store, no navigation).
- Show an animated card while a visual is being written; open it full size in a Notch window; save it to Downloads in one click. Only the last answer renders live.
- Open any image of the conversation (attached or generated) full size in Notch's viewer with one click.
- Pin charts, diagrams, pages and images to see them again: 📌 on each visual, a pin count in the chat header opening the conversation's pins (open full size, go to the message, rename, unpin), and the pins of every conversation on the chats' home. Pins keep a copy of the visual and go away with their conversation.
- Knowledge of each conversation, only for substantial ones (10 messages, or 4 with about two pages of text): every few messages, in the background, a small model call adds the conversation's terms, their definitions and their links to a glossary. The header opens it (search, correct or delete a term, open the interactive graph); the chats' home opens the graph of all conversations or of a project. The agent receives the glossary, with the project's terms, when it takes a conversation over without its context. Can be turned off in Settings › Assistant › Answers.
- Teaching answer style (Settings › Assistant › Answers › Style): Mathieu Nebra's method, short — a concrete example first, one idea at a time, each technical term in bold and explained in plain words.
- Notch keeps its data in a SQLite database (`notch.sqlite`, built into macOS, no dependency): only the messages that changed are written after an answer, instead of the whole history. The JSON files are imported on first launch and kept as `.migrated` backups.
- Search: ⌘F finds a word in the open conversation (matches highlighted, Return and ⇧Return to go through them); the chats' home searches every conversation with a full-text index, accents ignored.
- Memory across conversations: the first message of a new conversation brings the agent passages of past conversations on the same subject (can be turned off in Settings › Assistant › Answers).
- The glossary button shows a spinner while the glossary is being built or updated; a substantial conversation from before gets its glossary when you open it (from its 30 latest messages).
- Files of a conversation: a 📎 count in the chat header lists what you attached (images, documents) and what the agent made (images, visuals, pages), to open, show in the Finder or go to the message.
- Knowledge graph you can handle: drag a term, click to center it, double-click to isolate it with its links, scroll or pinch to zoom, hide a category from the legend, search and go. Auto-arrange with three layouts (organic, by category, radial around the selected term); names and dots keep their size at any zoom, link labels show for the term in focus (or all, on demand), and the glossary panel can be hidden.
- Zoom in the viewers: pinch, ⌘-scroll around the pointer, ⌘+ ⌘− ⌘0 ⌘9, double-click to switch between fitted and actual size, drag or scroll to move; images open fitted to the window.
- Open the files the agents link to: Markdown and text in a Notch reader, images and visuals in Notch's viewer, folders in the Finder, other files with their default app (links with spaces or relative paths used to fail with error -50).

### Assistant mode and tools

- Add assistant mode: hold ⌃⌥Space and speak, or type; autonomy Always ask (default), Safe by default or Full access; destructive commands always wait for approval. Turning it on turns on web, terminal and browser, and any tool can be kept out.
- Let agents use the user's own Chrome (Claude in Chrome; Codex through Playwright MCP in extension mode).
- Show the page the agent is using in the browser inside its answer, updated after each of its actions (no polling), with a Live badge while it works; click to see it full size, or ↗ to bring that same Chrome tab forward. Codex pages are captured by Notch, which follows a tab Codex opens; Claude in Chrome takes one screenshot per page change for it.
- A message that never uses the browser no longer opens a Chrome tab: Notch joins Chrome only after Codex's first browser action, then keeps that tab for the next turns.
- Keep Codex in the same Chrome tab for the whole conversation instead of opening a new tab group at every turn; a new conversation gets its own tab. The browser connection stops 15 minutes after the last browser turn or when Notch quits.
- Add "Always allow" rules, never for risky commands. Explain rejections made by Notch instead of attributing them to the user.

### Interface

- The composer follows the width of the reading column instead of the window.
- Simpler home: a greeting, the field, then one list of conversations with larger text (favorites ★, projects, dates; date and agent under each title). The knowledge graph, the pinned visuals and Organize are in one ⋯ menu beside the list's title.
- One design across Notch (`DesignSystem.swift`): the same section titles, cards, header chips and spacing in the home, the chat's panels (files, knowledge, pins) and the settings.
- An existing conversation opens on its latest messages; scrolled up, an arrow brings back the latest one (with a dot while an answer arrives), and a running answer no longer pulls you down while you read above.
- Option to show Notch on another screen (Settings › General › Screens): the built-in screen (default), the main screen, or the active screen, which Notch follows when you switch to an app on another screen. Without a notch, Notch is a pill at the top center.
- While the agent works, a line under its answer shows the current step and the time spent, and a soft glow turns around the stop button.
- Format the message with ⌘B, ⌘I, ⌘E (code), ⌘K (link), ⇧⌘X, ⇧⌘C (code block), ⇧⌘L (list) or the Aa menu; your messages show the styles.
- Chat settings in three tabs (Display, Assistant, General) in an opaque panel, so every setting stays visible; the last tab opened comes back.
- Option to keep the screen on while an answer is in progress (a macOS power assertion released when the answer ends), optionally only on the power adapter.
- Simple mode by default and Advanced mode, with one rule across the app: Simple keeps the essentials in plain words (usage as « 41 % left », fewer models, the + menu in the composer, files and pins in the header, the main settings); Advanced adds every detail and fine setting (usage windows, tokens, effort, all models, the knowledge chip and graph, the Aa formatting menu, organize, font, reading width, voice, approval rules, knowledge and memory switches).
- Light and dark appearance following the system; accent and secondary colors; a color per composer option; clearer clickable elements.
- Clipboard and screenshot offers, ⌃⌥S capture and ⌘V paste of a screenshot; reading aloud with the system voice; dictation.
- Projects with shared instructions, summarized titles, auto-organize, and deletion that lists and removes everything a chat produced.

### Efficiency

- Lean Claude Code calls: no MCP server and only the tools a turn uses (`--strict-mcp-config`, `--tools`); measured −88 to −89 % tokens per call (`tools/bench/tokens.py`, docs/energy.md). Long chats compacted past 200k tokens on both agents, concise reasoning summaries on Codex, background work on Haiku or Codex's Luna.
- The detached chat is a real window: close, minimize to the Dock, zoom, full screen and tiling work as in any Mac app; its content no longer covers the title bar buttons, and a window enlarged past the screen comes back within reach.
- A Codex command run from a subfolder of Notch's workspace now shows the approval card instead of being rejected as coming from another session: the request is tied to the chat by its Codex session id, and its folder must be the workspace or a folder inside it (links and `..` resolved).
- A chat open in the notch is no longer replaced by an activity preview (it vanished for a few seconds, then the island folded).
- Background work (titles, glossary, organization) runs on the conversation's own agent: a conversation with Codex no longer spends the Claude subscription. The other agent is only a fallback when this one is limited or above 85 % of a window.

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
