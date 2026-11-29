# Security policy

Notch runs AI agents that can act on your Mac. Security reports are taken seriously.

## How do I report a vulnerability?

Do **not** open a public issue. Use GitHub's private reporting: **Security › Report a vulnerability** on this repository. Describe the problem, the affected version or commit, and the steps to reproduce it.

You will get an answer within a week. Once a fix is released, the report can be published with credit to you if you wish.

## What is in scope?

- A way for an agent, a web page, an artifact or a file to run an action on the Mac without the approval the user chose (approval cards, autonomy levels, "Always allow" rules, destructive commands that must always wait for approval).
- An escape from the artifact preview (Content Security Policy, file access, navigation, network).
- Access to the local bus (`~/Library/Application Support/Notch/bus.sock`) from another user.
- Secrets or conversation data written where they should not be.

Problems in Claude Code, Codex, Chrome or Playwright themselves should be reported to their maintainers.
