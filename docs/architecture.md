# Architecture

[← Back to the README](../README.md)

This guide is for contributors and curious readers. It explains the parts of Notch, how a message travels to an agent, how to publish your own activities and where each feature lives in the code.

## Contents

1. [What are the parts of Notch?](#1-what-are-the-parts-of-notch)
2. [How do I publish my own activities?](#2-how-do-i-publish-my-own-activities)
3. [Where is each feature in the code?](#3-where-is-each-feature-in-the-code)
4. [How is a release packaged?](#4-how-is-a-release-packaged)
5. [Quiz](#quiz)

---

## 1. What are the parts of Notch?

Notch is one SwiftUI app with no third-party Swift dependency. The diagram shows how its parts connect: the **chat lane** on the left talks to the agents, the **attention lane** on the right shows what needs you.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="media/architecture-dark.svg">
  <img alt="Architecture of Notch: the Claude Code and Codex CLIs and your subscriptions at the top; inside Notch, the chat lane (agent runners, usage reader, chat session, chat and artifact views) and the attention lane (activity bus, activity store, island view); you at the bottom." src="media/architecture-light.svg">
</picture>

*You ask in the chat (purple); Notch sends your message to Claude Code or Codex, and one takes over when the other reaches its usage limit. The notch (teal) shows agent requests and the activities of extensions (orange): separate apps such as SysMon or your own scripts. The legend is under the diagram.*

It has four parts:

| Part | Role | Main files |
|---|---|---|
| **Island** | Draws the notch area, shows activities, opens on hover | `Island.swift`, `IslandView.swift` |
| **Activity bus** | A local HTTP/1.1 server on a Unix socket; scripts, hooks and tests talk to Notch through it | `ActivityBus.swift`, `App.swift` (routes) |
| **Chat** | Conversations, agent sessions, approvals, queue, handoff, artifacts | `ChatSession.swift`, `ChatView.swift`, `ChatHandoff.swift`, `ArtifactView.swift` |
| **Agent runners** | Start and talk to the Claude Code and Codex CLIs | `AIAgents.swift`, `TaskRouter.swift`, `ModelUsage.swift` |

The bus lives at `~/Library/Application Support/Notch/bus.sock`. Only your user can open it. Its full reference is in [API.md](API.md).

How a chat message travels:

1. The chat adds the date and time, the answer language, the project instructions and, near a limit, the remaining quota.
2. The runner sends it to Claude Code (one persistent `claude -p --input-format stream-json` session per conversation) or to Codex (`codex exec`, resumed for follow-ups).
3. Streamed text, reasoning summaries, tool calls and usage come back and are drawn at most 10 times per second.
4. A tool call that acts on the Mac stops at the approval flow (see [security.md](security.md)).

The same journey in detail, as a UML sequence diagram. Read it from top to bottom: each arrow is a message between two parts, numbered in the order it happens. The `alt` frame shows the two possible cases (the current agent has usage left, or Codex takes over); the `opt` frame happens only when the agent wants to act on your Mac.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="media/sequence-chat-request-dark.svg">
  <img alt="UML sequence diagram of one chat request: you, the chat view, the chat session, the usage watcher, the agent runner, Claude Code and Codex, with 23 numbered messages" src="media/sequence-chat-request-light.svg">
</picture>

*Messages 6 to 13: Claude answers, with an approval in 8 to 12. Messages 14 to 18: Claude has reached 95 % and Codex continues with the handoff. Messages 19 to 23 happen in both cases.*

**In summary:** an island, a local bus, a chat and two CLI runners.

---

## 2. How do I publish my own activities?

An **extension** is a separate app or script that uses Notch to show its activities. SysMon, which reports battery and power events, is one; your build or deploy scripts can be others. Extensions are not part of Notch: they only talk to its bus.

Use the `notch` tool or any HTTP client able to use a Unix socket:

```bash
notch put dbt-run '{"title":"dbt run","subtitle":"42 models","status":"working","kind":"build.running"}'
notch put dbt-run '{"title":"dbt run","subtitle":"Done in 3 min","status":"done","kind":"build.succeeded","ttl":600,"peek":true}'
notch done dbt-run
```

The full reference (endpoints, fields, kinds, colors) is in [API.md](API.md).

**In summary:** one command per state change, Notch does the rest.

---

## 3. Where is each feature in the code?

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
tools/diagrams/             Documentation diagrams (architecture.py, diagrams.py: UML)
```


The Xcode project is generated from `project.yml` by XcodeGen and is not committed.

**In summary:** logic in `ChatSession.swift`, interface in the `*View.swift` files, the bus as the entry point for scripts and tests.

---

## 4. How is a release packaged?

On a release Mac with a valid **Developer ID Application** identity, build the universal disk image with:

```bash
bash tools/package-release.sh <Developer-ID-fingerprint> <notarytool-keychain-profile> <output.dmg>
```

The script signs the app and image, submits the image, staples the ticket and checks the mounted app. Set up the Keychain profile using [Apple's notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow).

For the installation test, download the image on a clean macOS profile, drag Notch into Applications and launch it. Check the menu, a demo activity and login settings. The image includes **Notch Tools** for optional terminal integrations. Copy the helpers into `~/Library/Application Support/Notch/bin/`, then configure the desired hooks as described in the [agents guide](agents.md#1-how-do-i-follow-claude-code-and-codex).


**In summary:** `tools/package-release.sh` signs, notarizes and checks the disk image.

---

## Quiz

Check what you remember. Click a question to see the answer.

**1. How does a script tell Notch that a build is running?**

<details>
<summary>Answer</summary>

With the bus: `notch put <id>` with the activity as JSON, then `notch done <id>` when it ends.

</details>

**2. Why is `Notch.xcodeproj` not in the repository?**

<details>
<summary>Answer</summary>

It is generated from `project.yml` by XcodeGen. Edit `project.yml` instead.

</details>

**3. How many times per second is streamed text redrawn at most?**

<details>
<summary>Answer</summary>

10 times per second.

</details>
