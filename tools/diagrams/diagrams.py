"""Draws the UML diagrams of the documentation into docs/media (light and dark versions).

Run: python3 tools/diagrams/diagrams.py      (the overview is drawn by tools/diagrams/architecture.py)
"""
from pathlib import Path

from uml import Flow, sequence, write

MEDIA = Path(__file__).resolve().parents[2] / "docs" / "media"


# 1. One chat request (docs/architecture.md) -----------------------------------------------------------------------
def chat_request(t):
    lifelines = [
        ("user", "You", "", 70, "actor"),
        ("view", "Chat view", "Notch", 210, "notch"),
        ("session", "Chat session", "Notch", 380, "notch"),
        ("usage", "Usage watcher", "Notch", 560, "notch"),
        ("runner", "Agent runner", "Notch", 730, "notch"),
        ("claude", "Claude Code", "CLI · Claude subscription", 910, "claude"),
        ("codex", "Codex", "CLI · ChatGPT subscription", 1090, "codex"),
    ]
    script = [
        ("msg", "user", "view", "type a question, press Return", False),
        ("msg", "view", "session", "send(text)", False),
        ("self", "session", "add context: conversation, date, language, project instructions"),
        ("msg", "session", "usage", "usage of the current agent?", False),
        ("msg", "usage", "session", "Claude: 72 % of the 5-hour window", True),
        ("alt", "[the current agent is below 95 %]"),
        ("msg", "session", "runner", "run(prompt, agent: Claude)", False),
        ("msg", "runner", "claude", "message (stream-json, persistent session)", False),
        ("opt", "[the agent wants to act on the Mac]"),
        ("msg", "claude", "runner", "permission request (stdio)", False),
        ("msg", "runner", "session", "approval needed", False),
        ("msg", "session", "view", "show the approval card (and the notch)", False),
        ("msg", "user", "view", "Allow", False),
        ("msg", "session", "claude", "allow (through the runner)", True),
        ("end",),
        ("msg", "claude", "runner", "streamed text, tools used, usage", True),
        ("else", "[95 % reached, or the limit hits mid-answer]"),
        ("self", "session", "build the handoff: conversation, tools, images, partial answer, brief"),
        ("msg", "session", "view", "notice: \"Claude reached its limit, Codex continues\"", False),
        ("msg", "session", "runner", "run(prompt + handoff, agent: Codex)", False),
        ("msg", "runner", "codex", "codex exec (resume)", False),
        ("msg", "codex", "runner", "answer, usage", True),
        ("end",),
        ("msg", "runner", "session", "answer and usage windows", True),
        ("msg", "session", "usage", "update the windows and countdowns", False),
        ("msg", "session", "view", "render: Markdown, code, charts in a sealed preview", True),
        ("msg", "view", "user", "answer displayed", True),
        ("self", "session", "save the conversation (unless ephemeral)"),
    ]
    acts = [("view", 1, 22), ("session", 2, 23), ("usage", 4, 5), ("usage", 20, 20), ("runner", 6, 19),
            ("claude", 7, 13), ("codex", 17, 18)]
    return sequence(t, "One chat request in Notch", "UML sequence diagram of one chat request, with the switch to Codex "
                    "at 95 % and the approval of an action.", lifelines, script, activations=acts)


# 2. A Claude Code permission answered from the notch (docs/agents.md) ----------------------------------------------
def permission_from_notch(t):
    lifelines = [
        ("user", "You", "", 70, "actor"),
        ("island", "The notch", "Notch", 240, "attn"),
        ("bus", "Activity bus", "Notch · bus.sock", 450, "attn"),
        ("hook", "Permission hook", "curl, run by Claude Code", 680, "plain"),
        ("claude", "Claude Code", "in your terminal", 920, "claude"),
    ]
    script = [
        ("msg", "claude", "hook", "a tool needs permission", False),
        ("msg", "hook", "bus", "POST /hooks/claude-code/permission (waits)", False),
        ("msg", "bus", "island", "show the request: Allow, Deny, terminal", False),
        ("alt", "[you answer in the notch]"),
        ("msg", "user", "island", "Allow or Deny", False),
        ("msg", "island", "bus", "your decision", False),
        ("msg", "bus", "hook", "decision", True),
        ("msg", "hook", "claude", "allow or deny", True),
        ("else", "[no answer within the delay (30 s by default)]"),
        ("msg", "bus", "hook", "no decision", True),
        ("msg", "hook", "claude", "no decision", True),
        ("msg", "claude", "user", "the usual terminal dialog", False),
        ("else", "[you answer in the terminal first]"),
        ("msg", "user", "claude", "answer in the terminal", False),
        ("msg", "claude", "bus", "tool event (another hook)", False),
        ("msg", "bus", "island", "remove the request", False),
        ("end",),
    ]
    acts = [("bus", 2, 13), ("hook", 1, 10)]
    return sequence(t, "A permission answered from the notch", "UML sequence diagram: a Claude Code permission request "
                    "shown in the notch, answered there, in the terminal, or by nobody.", lifelines, script, width=1060,
                    activations=acts)


# 3. Is a tool call allowed? (docs/security.md) --------------------------------------------------------------------
def approval_activity(t):
    W, H = 1200, 1000
    c = Flow(t, W)
    c.frame("act", "Is an action on the Mac allowed?", H)
    X, R = 430, 960
    c.start(X, 78)
    c.edge([(X, 89), (X, 118)])
    c.action(X, 146, 360, 56, "The agent asks to use a tool", "a command, a click, typing…", n=1)
    c.edge([(X, 174), (X, 206)])
    c.decision(X, 244, "Is this chat waiting for this agent?", w=440, h=76, n=2)
    c.edge([(X, 282), (X, 316)], "yes", (X + 22, 304), anchor="start")
    c.decision(X, 354, "Terminal or Browser on for it?", w=440, h=76, n=3)
    c.action(R, 300, 300, 120, "Refused by Notch", "the chat shows you why", color=t["no"])
    c.edge([(X + 220, 244), (R - 150, 244)], "no", (X + 250, 236), color=t["no"])
    c.edge([(X + 220, 354), (R - 150, 354)], "no", (X + 250, 346), color=t["no"])
    c.edge([(X, 392), (X, 436)], "yes", (X + 22, 420), anchor="start")
    c.decision(X, 478, "Allowed without asking?", w=440, h=80, n=4)
    # What "allowed without asking" means, as a note on the left.
    c.add(f'<path d="M40,420 h150 l14,14 v112 h-164 z" fill="{t["frameFill"]}" stroke="{t["frame"]}" stroke-width="1.2"/>')
    c.add(f'<path d="M190,420 v14 h14" fill="none" stroke="{t["frame"]}" stroke-width="1.2"/>')
    for i, s in enumerate(["Yes if one is true:", "• Allow for this chat", "• only reading a page", "• an Always allow rule",
                           "• your autonomy level", "  (never for destructive", "  commands)"]):
        c.text(50, 442 + i * 15.5, s, "boxsub", "start")
    c.add(f'<line x1="204" y1="478" x2="{X - 220}" y2="478" stroke="{t["frame"]}" stroke-dasharray="4 4"/>')
    c.action(R, 478, 300, 64, "Runs", color=t["ok"])
    c.edge([(X + 220, 478), (R - 150, 478)], "yes", (X + 250, 470), color=t["ok"])
    c.edge([(X, 518), (X, 566)], "no", (X + 22, 548), anchor="start")
    c.action(X, 596, 380, 60, "Card in the chat and the notch", "the command shown in full", n=5)
    c.edge([(X, 626), (X, 672)])
    c.decision(X, 712, "Your answer", w=300, h=76, n=6)
    c.action(R, 712, 300, 64, "Runs", "Allow for this chat: the next ones too", color=t["ok"])
    c.edge([(X + 150, 712), (R - 150, 712)], "Allow", (X + 200, 704), color=t["ok"])
    c.action(X - 280, 850, 220, 64, "Refused", "you said no", color=t["no"])
    c.edge([(X - 150, 712), (X - 280, 712), (X - 280, 818)], "Deny", (X - 215, 704), color=t["no"])
    c.action(X + 30, 850, 260, 64, "Withdrawn", "no answer within 10 minutes", color=t["wait"])
    c.edge([(X, 750), (X, 790), (X + 30, 790), (X + 30, 818)], "no answer", (X + 40, 780), color=t["wait"], anchor="start")
    c.stop(X - 280, 920); c.edge([(X - 280, 882), (X - 280, 905)])
    c.stop(X + 30, 920); c.edge([(X + 30, 882), (X + 30, 905)])
    c.stop(R, 790); c.edge([(R, 744), (R, 775)])
    c.stop(R, 548); c.edge([(R, 510), (R, 533)])
    c.stop(R, 392); c.edge([(R, 360), (R, 377)])
    c.text(30, H - 30, "How to read it: ● start · ◉ end · rounded box: a step · diamond: a question · numbers: the order of the steps",
           "foot", "start")
    return c.svg(H, "Is an action on the Mac allowed?", "UML activity diagram of the approval flow: checks made by Notch, "
                 "then the approval card and your answer.")


# 4. Switching agents at the usage limit (docs/agents.md) ----------------------------------------------------------
def handoff_states(t):
    W, H = 1200, 640
    c = Flow(t, W)
    c.frame("stm", "Which agent answers?", H)

    def state(x, y, w, h, name, inner=()):
        c.add(f'<rect x="{x - w / 2}" y="{y - h / 2}" width="{w}" height="{h}" rx="18" fill="{t["stateFill"]}" stroke="{t["notch"]}" stroke-width="2"/>')
        c.text(x, y - h / 2 + 26, name, "box")
        c.add(f'<line x1="{x - w / 2}" y1="{y - h / 2 + 38}" x2="{x + w / 2}" y2="{y - h / 2 + 38}" stroke="{t["notch"]}" stroke-width="1"/>')
        for i, s in enumerate(inner):
            c.text(x - w / 2 + 16, y - h / 2 + 60 + i * 18, s, "boxsub", "start")

    c.start(90, 200)
    c.edge([(101, 200), (170, 200)], "you send", (136, 190))
    state(320, 200, 300, 150, "The chosen agent answers", ["at 85 % of a window:", "  writes a handoff brief", "usage shown in the header"])
    state(880, 200, 300, 150, "The other agent answers", ["receives the conversation, tools,", "images, partial answer and brief;", "a notice says why"])
    state(600, 470, 320, 120, "Waiting for the next reset", ["your message is queued;", "the countdown is shown"])
    c.edge([(470, 170), (730, 170)], "1: 95 % reached, or the limit hits", (600, 160))
    c.edge([(730, 236), (470, 236)], "2: the first agent's window resets", (600, 256))
    c.edge([(880, 275), (880, 470), (760, 470)], "3: the other agent is limited too", (888, 380), anchor="start")
    c.edge([(440, 470), (320, 470), (320, 275)], "4: a window resets: the message leaves", (312, 380), anchor="end")
    c.stop(600, 590)
    c.edge([(600, 530), (600, 575)], "5: Stop cancels it", (612, 560), anchor="start")
    c.text(30, H - 26, "How to read it: ● start · ◉ end · rounded box: a state (what Notch does) · arrow: what makes it change · numbers: the order",
           "foot", "start")
    return c.svg(H, "Which agent answers?", "UML state machine: the chosen agent answers; at 95 % the other agent takes "
                 "over; when both are limited the message waits for the next reset.")


# 5. Choosing the model (docs/agents.md) ----------------------------------------------------------------------------
def model_choice(t):
    W, H = 1200, 740
    c = Flow(t, W)
    c.frame("act", "Which model answers? (automatic mode)", H)
    X = 600
    c.start(X, 78); c.edge([(X, 89), (X, 116)])
    c.action(X, 144, 420, 56, "Rate the task with local rules", "instant, no AI call: length, code, errors, analysis…", n=1)
    c.edge([(X, 172), (X, 204)])
    c.decision(X, 240, "Which level?", w=260, h=70, n=2)
    for x, name, models, label in ((300, "Light", "Haiku or Sonnet", "rephrase, translate, short question"),
                                   (600, "Standard", "Sonnet or Opus", "code, errors, SQL, long summary"),
                                   (900, "Demanding", "Opus only", "strategy, architecture, deep analysis")):
        if x == 600:
            c.edge([(X, 275), (X, 330)], name, (X + 12, 306), anchor="start")
        else:
            c.edge([(X + (130 if x > X else -130), 240), (x, 240), (x, 330)], name, ((X + x) / 2, 232))
        c.action(x, 360, 260, 60, models, label)
        c.edge([(x, 390), (x, 430)] if x == 600 else [(x, 390), (x, 450), (X + (-24 if x < X else 24), 450)])
    c.add(f'<path d="M{X},{430} L{X + 24},{450} L{X},{470} L{X - 24},{450} z" fill="{t["decision"]}" stroke="{t["decisionLine"]}" stroke-width="1.8"/>')
    c.edge([(X, 470), (X, 500)])
    c.action(X, 528, 460, 56, "Keep the higher level of the conversation", "the level never goes down; the context is kept", n=3)
    c.edge([(X, 556), (X, 586)])
    c.action(X, 614, 460, 56, "Pick the fastest model of that level", "from your recent answers (time to first text)", n=4)
    c.stop(X, 668 - 4); c.edge([(X, 642), (X, 649)])
    c.text(30, H - 30, "How to read it: ● start · ◉ end · rounded box: a step · diamond: a question or a merge · numbers: the order",
           "foot", "start")
    return c.svg(H, "Which model answers?", "UML activity diagram of the automatic model choice: rate the task, keep the "
                 "models allowed for its level, never go down, then pick the fastest.")


if __name__ == "__main__":
    write(MEDIA, "sequence-chat-request", chat_request)
    write(MEDIA, "sequence-permission-notch", permission_from_notch)
    write(MEDIA, "activity-approval", approval_activity)
    write(MEDIA, "state-handoff", handoff_states)
    write(MEDIA, "activity-model-choice", model_choice)
