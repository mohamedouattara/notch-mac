# Security model

[← Back to the README](../README.md)

Notch lets AI agents act on your Mac. This guide explains what they can do, what always waits for you, and how displayed content is isolated. To report a vulnerability, follow [SECURITY.md](../SECURITY.md).

## Contents

1. [What can an agent do on my Mac?](#1-what-can-an-agent-do-on-my-mac)
2. [How does the approval flow work?](#2-how-does-the-approval-flow-work)
3. [Why are visual artifacts safe to display?](#3-why-are-visual-artifacts-safe-to-display)
4. [Where does my data stay?](#4-where-does-my-data-stay)
5. [Quiz](#quiz)

---

## 1. What can an agent do on my Mac?

Nothing, until you turn a tool on. Each tool is off by default, has its own color in the composer, and acts through the approval flow:

| Tool | What it allows | What waits for you |
|---|---|---|
| Web | Search and read pages | Nothing (no action on the Mac) |
| Terminal | Shell commands | Every command, shown in full |
| Browser (your Chrome) | Read pages, click, type | Clicking, typing, sending forms, running scripts |

Assistant mode turns the three tools on together; you can keep any of them out.

**In summary:** off by default, visible when on, and every action is shown before it runs.

---

## 2. How does the approval flow work?

Every request to act on your Mac goes through the same checks, from top to bottom:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="media/activity-approval-dark.svg">
  <img alt="UML activity diagram of the approval flow: three checks by Notch, then a card and your answer: allow, deny or no answer" src="media/activity-approval-light.svg">
</picture>

*Steps 2 to 4 are checked by Notch without asking you. A request only reaches you (5 and 6) when nothing allows it on its own.*

- **Claude Code** runs with `--permission-prompt-tool stdio`: each permission request comes to Notch, which shows a card with **Deny**, **Allow**, **Allow for this chat** and **Always allow**.
- **Codex** runs behind a `PreToolUse` hook (`tools/codex-approval`) that asks Notch through the bus and **denies** when Notch gives no clear answer.
- A request left unanswered for **10 minutes** is denied; stopping or closing the chat denies what is pending.
- **Always allow** creates a rule you can review and delete in the settings. Risky commands (deleting, `sudo`, pushing, installing…) never become rules.
- When Notch refuses a call by itself (a rule, a timeout, a tool that is off), the chat says so. It never presents it as your refusal.

### Autonomy levels

| Level | Runs without asking | Always waits |
|---|---|---|
| Always ask (default) | Nothing | Every action |
| Safe by default | Reading, opening, searching, ordinary commands | Deleting, sending, buying, installing, changing settings |
| Full access | Everything else | Obviously destructive commands: they **always** show a card |

> [!WARNING]
> Full access means a misunderstanding can have consequences. Even then, `sudo`, `rm -rf /` or `~`, disk formatting and similar commands never run without your click.

**In summary:** the agent asks, Notch shows, you decide; destructive commands always come to you.

---

## 3. Why are visual artifacts safe to display?

An SVG or HTML answer is code. Notch shows it in a **sealed web view**:

- a strict Content Security Policy: no network except the pinned chart libraries (Mermaid 10.9.1, Vega 5.25.0, Vega-Lite 5.16.3, Vega-Embed 6.24.0 from jsDelivr), no forms, frames, plugins or base URL;
- no file access: the page is loaded from a string, never from disk;
- a non-persistent data store: no cookies or storage survive;
- no navigation: the page cannot leave itself; links open in your browser.

**In summary:** an artifact can draw and react to the mouse, nothing more.

---

## 4. Where does my data stay?

- Conversations are stored in `~/Library/Application Support/Notch/` on your Mac. Ephemeral chats are erased when closed, with the agent's session file.
- Deleting a chat lists everything it produced and removes it.
- Notch has no server and no telemetry. Messages go only to the CLIs you use, under your own subscriptions.
- The optional Anthropic API key is stored in the macOS keychain.

**In summary:** your Mac, your subscriptions, nothing else.

---

## Quiz

Check what you remember. Click a question to see the answer.

**1. With the Safe by default level, the agent wants to run `git push`. What happens?**

<details>
<summary>Answer</summary>

A card asks for your approval: sending or publishing always waits at this level.

</details>

**2. Codex calls a tool and Notch does not answer. What does the hook decide?**

<details>
<summary>Answer</summary>

It denies the call.

</details>

**3. Can an SVG artifact load an image from a website?**

<details>
<summary>Answer</summary>

No. The Content Security Policy only allows `data:` images and the pinned chart libraries.

</details>
