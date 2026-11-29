# Notch

**Claude Code and Codex, working as one.**

Notch is one chat for your two AI subscriptions, living in your Mac's notch. When one agent reaches its usage limit, the other carries on with the whole conversation.

[![Watch the 20-second tour of Notch](docs/media/notch-launch.jpg)](docs/media/notch-launch.mp4)

*20-second tour. [Watch the video](docs/media/notch-launch.mp4).*

## Contents

**Part 1 · Discover Notch through five scenarios**

1. [Claude reaches its limit mid-answer: who finishes?](#1-claude-reaches-its-limit-mid-answer-who-finishes)
2. [An agent needs your permission: do you have to switch apps?](#2-an-agent-needs-your-permission-do-you-have-to-switch-apps)
3. [You need a chart: where does it appear?](#3-you-need-a-chart-where-does-it-appear)
4. [You want the agent to act on your Mac: who decides?](#4-you-want-the-agent-to-act-on-your-mac-who-decides)
5. [Several things happen at once: how do you follow them?](#5-several-things-happen-at-once-how-do-you-follow-them)

**Part 2 · Why Notch exists**

6. [What problem does Notch solve?](#6-what-problem-does-notch-solve)
7. [Which principles guide it?](#7-which-principles-guide-it)

**Part 3 · Try it**

8. [How do I install Notch?](#8-how-do-i-install-notch)

**Part 4 · How it works**

9. [How is Notch built?](#9-how-is-notch-built)
10. [How does one agent take over from the other?](#10-how-does-one-agent-take-over-from-the-other)
11. [How does Notch keep your Mac safe?](#11-how-does-notch-keep-your-mac-safe)
12. [How does Notch stay light on energy?](#12-how-does-notch-stay-light-on-energy)
13. [How is Notch tested?](#13-how-is-notch-tested)

**Part 5 · Join in**

14. [How can I contribute?](#14-how-can-i-contribute)

---

# Part 1 · Discover Notch through five scenarios

Each scenario starts from a situation you probably know. The details of every feature are in the [user guide](docs/guide.md).

## 1. Claude reaches its limit mid-answer: who finishes?

You ask Claude to refactor a module. Halfway through the answer, your 5-hour window runs out. Usually, you would copy the conversation into another app and explain everything again.

![Claude reaches 95 % of its window; Codex continues the answer with the whole context](docs/media/scenario-never-stuck.gif)

*Illustration (reconstructed interface).*

With Notch:

- At 85 % of the window, Claude writes a short handoff brief.
- At 95 %, or as soon as the limit hits, **Codex continues** with the conversation, the tools used, the images and the partial answer. A green notice tells you why the model changed.
- When Claude's window resets, Notch comes back to it. If both agents are limited, your message waits for the next reset.

Both agents' 5-hour and weekly windows stay visible in the header, with the same countdowns as the CLIs.

**In summary:** a usage limit no longer stops your work.

---

## 2. An agent needs your permission: do you have to switch apps?

Claude Code runs in a terminal behind your editor and asks for permission to run a command. You only notice it minutes later.

![Two Claude Code sessions ask for a permission in the notch: one allowed, one denied](docs/media/notch-agents.gif)

With Notch:

- The request appears **in the notch**, above everything, with **Allow** and **Deny**.
- Several requests stack with a counter; you answer each one without leaving your editor.
- The terminal button brings back the exact tab that is asking.

**In summary:** your agents wait for you in the notch, not in a hidden terminal.

---

## 3. You need a chart: where does it appear?

You ask for "an interactive bar chart: Client A €34.50, Client B €32.00". Most tools answer with code, or a file you have to open elsewhere.

![A chart is generated, then appears live in the chat with a tooltip on hover](docs/media/scenario-live-chart.gif)

*Illustration (reconstructed interface).*

With Notch:

- While the agent writes the chart, an **animated card** shows that it is being created.
- The chart then appears **live in the conversation**: hover a bar to read its value.
- **Full screen in Notch**, **Save to Downloads** in one click, or the code. Nothing opens in another app.

SVG, Mermaid diagrams, Vega-Lite charts and HTML pages work the same way.

**In summary:** visuals live in the chat, like in the Claude app.

---

## 4. You want the agent to act on your Mac: who decides?

You ask "create a file report.md with the meeting summary". The agent needs the terminal, and you want to stay in control.

![The terminal asks for approval; one click on Allow and the file is created](docs/media/scenario-approval.gif)

*Illustration (reconstructed interface).*

With Notch:

- Web, Terminal and Browser (your own Chrome) are **off by default**; each one has its own color when it is on.
- Every command, click or entry is **shown in full before it runs**, with Deny, Allow, Allow for this chat and Always allow.
- In **assistant mode**, hold ⌃⌥Space and speak, like Siri. The mode turns its tools on, you can keep any of them out, and you choose how much it may do without asking.

**In summary:** the agent proposes, you decide.

---

## 5. Several things happen at once: how do you follow them?

A build is running, an agent has finished, your battery is low and a message arrives.

![The notch shows agent approvals, live activities, app notifications and power events](docs/media/notch-hero.gif)

With Notch:

- The folded notch shows the most important event; hover to see the others.
- Every event has its icon and color: an agent working, a request waiting, a reply ready, the battery, a USB device.
- Your own scripts can publish activities too (`notch put build …`).

**In summary:** one glance at the notch tells you what needs you.

---

# Part 2 · Why Notch exists

## 6. What problem does Notch solve?

Many developers now pay for two AI subscriptions: Claude for Claude Code and ChatGPT for Codex. Each comes with its own app, its own history and its own usage limits. In practice:

- a limit interrupts you in the middle of a task, and the context stays in the other app;
- you switch between windows to know whether an agent is waiting for you;
- each app ignores what the other one knows.

Notch started as a "Dynamic Island" for the Mac, to show what agents were doing. It became the place where both agents work **as one**: one conversation, one history, the right model for each message, and the other agent ready when the first one is limited.

**In summary:** two subscriptions, one assistant that never stops.

---

## 7. Which principles guide it?

| Principle | What it means in practice |
|---|---|
| **Your subscriptions, no API key** | Notch drives the Claude Code and Codex CLIs installed on your Mac. No credits to buy |
| **Nothing without your consent** | Every action on the Mac waits for your approval, unless you choose otherwise; destructive commands always wait for it |
| **Idle means idle** | 0 % CPU at rest: events instead of polling, animations only when something changes |
| **Simple first** | Plain words by default; an Advanced mode shows windows, tokens and models |
| **Your data stays on your Mac** | No server, no telemetry; deleting a chat removes everything it produced |

**In summary:** useful, respectful, invisible when there is nothing to show.

---

# Part 3 · Try it

## 8. How do I install Notch?

You need:

- a Mac with macOS 14 or later (Macs without a notch get a pill at the top of the screen);
- Xcode, [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`) and an Apple developer team (a free one works);
- [Claude Code](https://docs.claude.com/en/docs/claude-code) and/or [Codex CLI](https://github.com/openai/codex), signed in with your subscription.

Set your team in `project.yml` (`DEVELOPMENT_TEAM` and `bundleIdPrefix`), then run:

```bash
./install.sh             # build, install in /Applications and launch
./install.sh --browser   # optional: lets Codex use your Chrome (needs Node.js)
```

Then connect your agents with the hooks described in the [agents guide](docs/agents.md#1-how-do-i-follow-claude-code-and-codex). **Check integrations…** in the Notch menu tells you whether they work.

> [!WARNING]
> With a free developer team, the signature expires after **7 days**. Run `./install.sh` again when Notch stops launching.

> [!NOTE]
> Notch is not distributed on the Mac App Store. You build it on your own Mac.

**In summary:** set your team, run `./install.sh`, connect your agents.

---

# Part 4 · How it works

## 9. How is Notch built?

Notch is a single SwiftUI app with no third-party Swift dependency. It has four parts: the **island** around the notch, a local **activity bus** (an HTTP server on a Unix socket, used by hooks, scripts and tests), the **chat**, and the **runners** that talk to the Claude Code and Codex CLIs.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/media/architecture-dark.svg">
  <img alt="Architecture of Notch: the Claude Code and Codex CLIs and your subscriptions at the top; inside Notch, the chat lane (agent runners, usage reader, chat session, chat and artifact views) and the attention lane (activity bus, activity store, island view); you at the bottom." src="docs/media/architecture-light.svg">
</picture>

Read more: [Architecture](docs/architecture.md) · [Bus API](docs/API.md) · [User guide](docs/guide.md)

**In summary:** an island, a bus, a chat and two CLIs.

---

## 10. How does one agent take over from the other?

Notch reads both agents' usage windows: Codex from its logs (FSEvents), Claude from its stream. At 85 % the current agent writes a brief; at 95 % the next message goes to the other agent with the conversation, the tool traces, the images and the brief. In automatic mode, each message also gets the fastest model strong enough for the task.

Read more: [Agents: connection, model choice and handoff](docs/agents.md)

**In summary:** measure, prepare, switch, come back.

---

## 11. How does Notch keep your Mac safe?

Claude Code sends its permission requests to Notch (`--permission-prompt-tool stdio`); Codex runs behind a hook that denies when Notch gives no clear answer. Three autonomy levels decide what runs without a click, and visual artifacts are shown in a sealed web view with no file or network access.

Read more: [Security model](docs/security.md) · [Report a vulnerability](SECURITY.md)

**In summary:** every action goes through you; displayed content cannot reach your Mac.

---

## 12. How does Notch stay light on energy?

Everything is event-driven: hooks, FSEvents, notifications. Only the media player polls, and only while it plays. Live previews render in the last answer only. Measured on a MacBook Pro M4 Pro: **0 % CPU** at rest.

Read more: [Energy](docs/energy.md)

**In summary:** Notch waits for events and draws only when you look.

---

## 13. How is Notch tested?

Fast checks run on every pull request without calling any model. End-to-end tests drive the real app through the bus, with simulated usage limits. A benchmark compares Quick, Verified and Debate on questions with computed answers.

Read more: [Tests and evaluation](docs/testing.md)

**In summary:** checks without models on every change, the real app for the rest.

---

# Part 5 · Join in

## 14. How can I contribute?

Bug reports, ideas, translations, documentation and code are welcome.

1. Read [CONTRIBUTING.md](CONTRIBUTING.md): setup, checks, and the energy and safety rules.
2. Open an issue to discuss your idea, or pick one labelled `good first issue`.
3. Send a pull request: one subject, tested, documented.

Report security problems privately, as described in [SECURITY.md](SECURITY.md). Version history is in [CHANGELOG.md](CHANGELOG.md).

**In summary:** start with an issue, finish with a pull request.

---

## License

[MIT](LICENSE) © 2026 Mohamed Ouattara
