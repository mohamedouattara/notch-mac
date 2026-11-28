# Notch activity bus reference

Notch listens on a Unix domain socket and speaks HTTP/1.1 with JSON bodies. The socket is only accessible to your user account (permissions `0600`); no network port is opened.

```
~/Library/Application Support/Notch/bus.sock
```

Any HTTP client that supports Unix sockets works, for example:

```bash
curl --unix-socket "$HOME/Library/Application Support/Notch/bus.sock" http://notch/health
```

The host name (`notch`) is ignored.

## Contents

1. [Endpoints](#1-endpoints)
2. [Activity fields](#2-activity-fields)
3. [Kinds, icons and colors](#3-kinds-icons-and-colors)
4. [Links in buttons](#4-links-in-buttons)
5. [The `notch` command](#5-the-notch-command)

---

## 1. Endpoints

| Method | Path | Body | Effect |
|---|---|---|---|
| `GET` | `/health` | — | `{"ok":true,"version":"0.2.0","activities":N,"visible":N}` |
| `GET` | `/activities` | — | Current activities |
| `PUT` or `POST` | `/activities/{id}` | Activity JSON | Creates or updates the activity |
| `DELETE` | `/activities/{id}` | — | Removes the activity |
| `POST` | `/hooks/claude-code` | Claude Code hook JSON | Translated into an activity |
| `POST` | `/hooks/claude-code/permission` | `PermissionRequest` hook JSON | **Deferred reply**: the decision when you click, or `{}` after the delay |
| `POST` | `/hooks/codex` | Codex notify JSON | Translated into an activity |
| `POST` | `/ai/{action}` | — | Quick action on the clipboard (`summarize`, `rephrase`, `translate`, `explain`) |
| `GET` | `/ai` | — | State, label and text of the last quick action |
| `POST` | `/chat` | Plain text | Sends a message in the chat (opened if needed) |
| `POST` | `/chat/preferences` | JSON with optional `web`, `terminal`, `browser` booleans | Updates idle chat preferences without opening it or calling a model |
| `GET` | `/chat` | — | Chat state, model, effort, messages and any availability reason |
| `DELETE` | `/chat` | — | Closes the chat |
| `GET` | `/chat/saved` | — | Saved chats: id, title, project, handoff brief |
| `POST` | `/chat/saved/<id>/project` | Project name | Moves a saved chat into a project (empty body: out of it) |
| `DELETE` | `/chat/project/<name>` | — | Deletes a project and its chats, with the copies and traces they left in Notch |
| `DELETE` | `/chat/saved/<id>` | — | Deletes a saved chat and the copies and traces it left in Notch |
| `GET` | `/usage` | — | 5-hour and weekly usage windows of each agent |
| `POST` | `/usage/refresh` | — | Reads Codex's logs again and asks Claude for its current windows |
| `PUT` | `/projects/<name>/instructions` | Text | Instructions given to both agents in the project's conversations (empty body removes them) |
| `POST` | `/chat/organize` | — | Groups saved chats into projects, in Notch's interface only |
| `POST` | `/clipboard/simulate` | Text | Tests: shows the copy proposal as if the text had just been copied (the clipboard is not touched) |
| `GET` | `/island` | — | Island state: expanded, clipboard proposal shown |
| `POST` | `/usage/claude` | Claude Code status line JSON | Updates Claude's 5-hour and weekly usage (sent by `notch-statusline`) |
| `POST` | `/hide`, `/show`, `/quit` | — | Hides or shows the island, quits Notch |

Requests must be complete within 3 seconds, except deferred replies, which wait for the decision.

`POST /chat/approval` is used by the `codex-approval` hook only: it waits for the user's answer in the chat and returns a Codex `PreToolUse` decision. There is no route to approve a command, so every approval comes from a click.

`POST /chat` accepts `depth=quick|verified|debate`, `agent=claudeCode|codex`, an optional `model` for that agent, `effort=automatic|low|medium|high|xhigh`, `web=0|1`, `terminal=0|1`, `browser=0|1` `new=1` (start a new conversation instead of resuming one closed less than 30 minutes ago) `assistant=1` (as if spoken in assistant mode: all tools, the chosen autonomy, answer read aloud), `queue=1` and `steer=1` while an answer runs (wait for it, or redirect it), `ephemeral=1` (not saved in the history) and, with `new=1`, `project=<name>` (the new conversation joins that project). These settings apply to the current chat. A busy chat or an unavailable two-agent mode returns HTTP 409 with a reason.

## 2. Activity fields

Only `title` is required.

| Field | Type | Description |
|---|---|---|
| `title` | string | Main line |
| `subtitle` | string | Second line |
| `status` | `working`, `waiting`, `done`, `info`, `warning`, `error` | Drives sorting and default colors. `waiting` activities come first and can stay visible until handled |
| `kind` | string | Event type, sets the icon and color (see below) |
| `icon` | string | SF Symbol name, overrides the kind icon |
| `color` | string | `red`, `orange`, `yellow`, `green`, `mint`, `teal`, `cyan`, `blue`, `indigo`, `purple`, `pink`, `brown`, `gray` |
| `app` | string | Bundle identifier whose native icon is shown with a status badge (e.g. `com.openai.codex`) |
| `source` | string | Producer name (`claude-code`, `codex`, `sysmon`, …). `claude-code` and `codex` imply the app icon |
| `priority` | `low`, `normal`, `high`, `urgent` or 0–3 | Sorting |
| `progress` | number 0–1 | Reserved for progress display |
| `ttl` | seconds | Removes the activity after this delay |
| `peek` | boolean | Opens the island briefly when the activity is new or its status changes |
| `actions` | array of `{label, url, style}` | Up to 3 buttons; `style` is `primary`, `destructive` or omitted |

Example:

```json
{
  "title": "dbt run",
  "subtitle": "42 models · 3 min",
  "status": "done",
  "kind": "build.succeeded",
  "peek": true,
  "ttl": 600,
  "actions": [{ "label": "Logs", "url": "file:///tmp/dbt.log" }]
}
```

## 3. Kinds, icons and colors

| Kind | Icon (SF Symbol) | Color |
|---|---|---|
| `agent.working` | `sparkles` | purple |
| `agent.permission` | `hand.raised.fill` | orange |
| `agent.question` | `questionmark.bubble.fill` | yellow |
| `agent.done` | `checkmark.circle.fill` | green |
| `agent.error` | `exclamationmark.triangle.fill` | red |
| `power.battery` | `battery.75percent` | blue |
| `power.plugged` | `powerplug.fill` | green |
| `power.below` | `gauge.with.needle.fill` | yellow |
| `power.usb` | `cable.connector` | pink |
| `power.awake` | `moon.zzz.fill` | indigo |
| `build.running` | `hammer.fill` | teal |
| `build.failed` | `xmark.octagon.fill` | red |
| `build.succeeded` | `checkmark.seal.fill` | green |

## 4. Links in buttons

| Link | Effect |
|---|---|
| `notch://focus?term=…&tty=…&cwd=…` | Brings back the terminal tab (Terminal, iTerm2) or the app (VS Code, Ghostty, Warp) |
| `notch://open-app?bundle=…` | Opens an application |
| `notch://dismiss?id=…` | Removes an activity |
| `notch://permission?session=…&decision=allow\|deny` | Answers a pending Claude Code permission request |
| Any other URL | Opened by macOS (`sysmon://`, `https://`, `file://`…) |

## 5. The `notch` command

Installed in `~/Library/Application Support/Notch/bin/notch`:

```
notch put <id> '<json>'   create or update an activity
notch done <id>           remove an activity
notch list                current activities
notch health              bus state
notch hide | show         hide or show the island
notch quit                quit Notch
notch ai <action>         summarize | rephrase | translate | explain the clipboard
notch ask "<question>"    send a message in the chat
```
