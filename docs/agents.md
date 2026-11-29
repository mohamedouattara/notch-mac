# Agents: connection, model choice and handoff

[← Back to the README](../README.md)

This guide connects Claude Code and Codex to Notch, explains how permission requests reach the notch, how the model is chosen for each message and how one agent takes over from the other.

## Contents

1. [How do I follow Claude Code and Codex?](#1-how-do-i-follow-claude-code-and-codex)
2. [How do I approve Claude Code permissions from the notch?](#2-how-do-i-approve-claude-code-permissions-from-the-notch)
3. [How is the model chosen?](#3-how-is-the-model-chosen)
4. [How does the other agent take over?](#4-how-does-the-other-agent-take-over)
5. [Quiz](#quiz)

---

## 1. How do I follow Claude Code and Codex?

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

## 2. How do I approve Claude Code permissions from the notch?

With the `PermissionRequest` hook installed, a permission request appears in the island with three buttons: **Allow**, **Deny** and a terminal icon.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="media/sequence-permission-notch-dark.svg">
  <img alt="UML sequence diagram: a Claude Code permission request goes through the hook and the bus to the notch; it is answered in the notch, in the terminal, or by nobody" src="media/sequence-permission-notch-light.svg">
</picture>

*Messages 1 to 3 always happen. Then one of three cases: you answer in the notch (4 to 7), nobody answers in time and the terminal dialog appears (8 to 10), or you answer in the terminal first and Notch removes its request (11 to 13).*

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

## 3. How is the model chosen?

In automatic mode, capability comes first and latency second.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="media/activity-model-choice-dark.svg">
  <img alt="UML activity diagram: rate the task, choose the level, keep the higher level of the conversation, pick the fastest model" src="media/activity-model-choice-light.svg">
</picture>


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

## 4. How does the other agent take over?

Notch reads both agents' usage windows (5 hours and weekly) and acts before you are blocked.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="media/state-handoff-dark.svg">
  <img alt="UML state machine: the chosen agent answers; at 95 % the other agent answers; when both are limited the message waits for the next reset" src="media/state-handoff-light.svg">
</picture>

*Each rounded box is what Notch is doing; each arrow is the event that makes it change, numbered in the usual order.*

| Moment | What Notch does |
|---|---|
| 85 % of a window | The current agent writes a short **handoff brief**: the goal, what is done, what remains |
| 95 % of a window | The next message goes to the other agent at the same level of intelligence and effort |
| Limit hit in the middle of an answer | The other agent continues from the partial answer |
| The first agent's window resets | Notch returns to it |
| Both agents limited | The message waits for the next reset; **Stop** cancels it |

What the other agent receives: the conversation, the tools used and their results (shortened), the images, the partial answer and the brief. A notice in the chat says that the model switched and why.

Where the numbers come from:

- **Codex** writes its limits in its session logs; Notch watches them with FSEvents and uses the event time, so the share is current within seconds.
- **Claude Code** reports its windows in its stream (`rate_limit_info`) after each answer. The refresh button asks again, and the optional status-line relay (`tools/configure-claude-statusline.py`) keeps it current while you work in the terminal.

> [!NOTE]
> The countdowns use the reset times reported by the CLIs, so they match what Claude Code and Codex show.

**In summary:** a brief at 85 %, a switch at 95 %, a return after the reset, and nothing is lost.

---

## Quiz

Check what you remember. Click a question to see the answer.

**1. Codex already has a `notify` program. How do you add Notch without losing it?**

<details>
<summary>Answer</summary>

Put `codex-relay` **in front of it** in `notify`: the relay calls the original program with the same arguments, then informs Notch.

</details>

**2. You do not answer a permission request in the notch. What happens?**

<details>
<summary>Answer</summary>

After the delay (30 s by default) Notch returns no decision and the terminal dialog takes over.

</details>

**3. Claude reaches 95 % of its 5-hour window during a conversation. What happens to the next message?**

<details>
<summary>Answer</summary>

It goes to Codex at the same level, with the conversation, the tools used, the images and the handoff brief. Notch comes back to Claude after the reset.

</details>
