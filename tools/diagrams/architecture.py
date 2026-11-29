"""Draws docs/media/architecture-{light,dark}.svg. Run: python3 tools/diagrams/architecture.py

Two paths, no crossing lines: the chat path (purple, numbered 1 to 6) and the attention path (teal, A to C).
A legend under the diagram explains the colors and every step in plain words.
"""
from pathlib import Path
from xml.sax.saxutils import escape

W, H = 1200, 1060
THEMES = {
    "light": dict(bg="#ffffff", ink="#1d1d1f", muted="#5f6368", box="#f7f7fa", line="#c9c9d3", arrow="#8a8a94",
                  chat="#8b45d1", chatFill="#f6effd", attn="#0b8a91", attnFill="#eaf7f8", you="#ffffff"),
    "dark": dict(bg="#0d1117", ink="#e6edf3", muted="#9aa4b2", box="#161b22", line="#3d444d", arrow="#8b949e",
                 chat="#c28cfd", chatFill="#1b1426", attn="#4dd1d6", attnFill="#0f1f22", you="#0d1117"),
}


def build(t):
    out = []
    add = out.append

    def box(x, y, w, h, title, sub="", stroke=None, fill=None, dash=False, width=1.4):
        dashed = ' stroke-dasharray="6 5"' if dash else ""
        add(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="12" fill="{fill or t["box"]}" '
            f'stroke="{stroke or t["line"]}" stroke-width="{width}"{dashed}/>')
        cy = y + h / 2 + (-4 if sub else 5)
        add(f'<text x="{x + w / 2}" y="{cy}" text-anchor="middle" class="t">{escape(title)}</text>')
        if sub:
            add(f'<text x="{x + w / 2}" y="{cy + 19}" text-anchor="middle" class="s">{escape(sub)}</text>')

    def arrow(points, color, dash=False, both=False):
        marker = {t["chat"]: "mC", t["attn"]: "mA"}.get(color, "mG")
        d = "M" + " L".join(f"{x},{y}" for x, y in points)
        dashed = ' stroke-dasharray="5 5"' if dash else ""
        start = f' marker-start="url(#{marker})"' if both else ""
        add(f'<path d="{d}" fill="none" stroke="{color}" stroke-width="2"{dashed} marker-end="url(#{marker})"{start}/>')

    def badge(x, y, label, color):
        add(f'<circle cx="{x}" cy="{y}" r="13" fill="{color}"/>')
        add(f'<text x="{x}" y="{y + 4.5}" text-anchor="middle" class="b" fill="{t["bg"]}">{label}</text>')

    add(f'<rect width="{W}" height="{H}" fill="{t["bg"]}"/>')
    add(f'<text x="40" y="44" class="h">How Notch works</text>')
    add(f'<text x="40" y="68" class="s">Follow the numbers: 1 to 6 for a chat message, A to C for what the notch shows.</text>')

    # Outside Notch
    add(f'<text x="40" y="104" class="lane" fill="{t["muted"]}">OUTSIDE NOTCH</text>')
    box(380, 92, 440, 52, "Your Claude and ChatGPT subscriptions", "on the internet", dash=True)
    box(380, 184, 440, 62, "Claude Code and Codex", "the AI command-line tools on your Mac")
    box(860, 184, 150, 62, "Your scripts", "builds, deploys…")
    box(1030, 184, 130, 62, "macOS", "messages, music…")
    arrow([(600, 184), (600, 144)], t["arrow"], dash=True, both=True)

    # Inside Notch
    add(f'<rect x="20" y="300" width="1160" height="380" rx="18" fill="none" stroke="{t["line"]}" stroke-width="1.5"/>')
    add(f'<rect x="36" y="288" width="140" height="24" fill="{t["bg"]}"/>')
    add(f'<text x="44" y="305" class="lane" fill="{t["muted"]}">INSIDE NOTCH</text>')
    add(f'<rect x="40" y="320" width="540" height="344" rx="14" fill="{t["chatFill"]}"/>')
    add(f'<text x="58" y="346" class="lane" fill="{t["chat"]}">CHAT PATH</text>')
    add(f'<rect x="620" y="320" width="540" height="344" rx="14" fill="{t["attnFill"]}"/>')
    add(f'<text x="1142" y="652" text-anchor="end" class="lane" fill="{t["attn"]}">ATTENTION PATH</text>')

    box(60, 362, 240, 66, "Agent runners", "start the agents, read answers", stroke=t["chat"])
    box(320, 362, 240, 66, "Usage watcher", "5-hour and weekly limits", stroke=t["chat"])
    box(60, 470, 500, 66, "Chat session", "context, approvals, queue, switching agents", stroke=t["chat"])
    box(60, 578, 240, 66, "Chat view", "text, code, tools used", stroke=t["chat"])
    box(320, 578, 240, 66, "Visual preview", "charts in a sealed web view", stroke=t["chat"])

    box(640, 362, 260, 66, "Activity bus", "a local mailbox for events", stroke=t["attn"])
    box(640, 470, 260, 66, "Activity list", "what matters most comes first", stroke=t["attn"])
    box(640, 578, 260, 66, "Island", "drawn around the notch", stroke=t["attn"])

    # You
    add(f'<text x="40" y="722" class="lane" fill="{t["muted"]}">YOU</text>')
    box(60, 734, 500, 60, "You, in the chat", "in the notch panel or its own window", fill=t["you"], stroke=t["chat"], width=2)
    box(640, 734, 260, 60, "You, at the notch", "one glance, one click", fill=t["you"], stroke=t["attn"], width=2)

    # Chat path (no crossings)
    arrow([(310, 734), (310, 536)], t["chat"])                                 # 1 you write
    arrow([(160, 470), (160, 428)], t["chat"])                                 # 2 session -> runners
    arrow([(180, 362), (180, 274), (430, 274), (430, 246)], t["chat"], both=True)  # 3 runners <-> agents
    arrow([(520, 246), (520, 362)], t["chat"])                                 # 4 usage from the agents
    arrow([(440, 428), (440, 470)], t["chat"])                                 # 5 usage -> session (switch)
    arrow([(180, 536), (180, 578)], t["chat"])                                 # 6 session -> views
    arrow([(440, 536), (440, 578)], t["chat"])
    arrow([(120, 644), (120, 734)], t["chat"])
    badge(310, 690, "1", t["chat"]); badge(160, 449, "2", t["chat"]); badge(305, 274, "3", t["chat"])
    badge(520, 304, "4", t["chat"]); badge(440, 449, "5", t["chat"]); badge(180, 557, "6", t["chat"])

    # Attention path (no crossings)
    arrow([(760, 246), (760, 362)], t["attn"])                                 # A agents' events
    arrow([(935, 246), (935, 300), (860, 300), (860, 362)], t["attn"])          # A your scripts
    arrow([(1095, 246), (1095, 503), (900, 503)], t["attn"])                    # A macOS
    arrow([(770, 428), (770, 470)], t["attn"])                                 # B
    arrow([(770, 536), (770, 578)], t["attn"])
    arrow([(770, 644), (770, 734)], t["attn"])
    arrow([(640, 395), (600, 395), (600, 503), (560, 503)], t["attn"])          # C approval requests
    badge(760, 304, "A", t["attn"]); badge(770, 690, "B", t["attn"]); badge(600, 449, "C", t["attn"])

    # Legend
    add(f'<line x1="40" y1="828" x2="1160" y2="828" stroke="{t["line"]}"/>')
    add(f'<text x="40" y="858" class="lane" fill="{t["muted"]}">LEGEND</text>')
    steps_chat = [
        ("1", "You write a message in the chat."),
        ("2", "Notch adds the context: conversation, date, project instructions."),
        ("3", "Claude Code or Codex answers, with your own subscription."),
        ("4", "Notch reads how much of each usage limit is used."),
        ("5", "Near a limit (95 %), the other agent takes over, nothing is lost."),
        ("6", "The answer appears; charts are drawn in a sealed preview."),
    ]
    steps_attn = [
        ("A", "Agents, your scripts and macOS send events."),
        ("B", "The island shows the most important one."),
        ("C", "A permission request waits for your answer."),
    ]
    for i, (n, text) in enumerate(steps_chat):
        y = 892 + i * 26
        badge(52, y - 5, n, t["chat"])
        add(f'<text x="74" y="{y}" class="g">{escape(text)}</text>')
    for i, (n, text) in enumerate(steps_attn):
        y = 892 + i * 26
        badge(652, y - 5, n, t["attn"])
        add(f'<text x="674" y="{y}" class="g">{escape(text)}</text>')
    # Line styles
    ly = 892 + 3 * 26 + 18
    keys = [(t["chat"], False, "Chat path"), (t["attn"], False, "Attention path"), (t["arrow"], True, "Internet, reached only by the agents")]
    for color, dash, label in keys:
        dashed = ' stroke-dasharray="5 5"' if dash else ""
        add(f'<line x1="640" y1="{ly - 5}" x2="674" y2="{ly - 5}" stroke="{color}" stroke-width="2.4"{dashed}/>')
        add(f'<text x="684" y="{ly}" class="g">{escape(label)}</text>')
        ly += 26

    defs = "".join(
        f'<marker id="{i}" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse">'
        f'<path d="M0,0 L10,5 L0,10 z" fill="{c}"/></marker>'
        for i, c in (("mG", t["arrow"]), ("mC", t["chat"]), ("mA", t["attn"])))
    style = (f'text{{font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Helvetica,Arial,sans-serif}}'
             f'.h{{font-size:24px;font-weight:700;fill:{t["ink"]}}}'
             f'.t{{font-size:15px;font-weight:650;fill:{t["ink"]}}}.s{{font-size:12.5px;fill:{t["muted"]}}}'
             f'.g{{font-size:14px;fill:{t["ink"]}}}.b{{font-size:13px;font-weight:800}}'
             f'.lane{{font-size:11.5px;font-weight:800;letter-spacing:.12em}}')
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}" role="img" '
            f'aria-label="How Notch works: a chat message goes from you to the chat session, the agent runners and Claude Code '
            f'or Codex, then back; events from the agents, your scripts and macOS go through the activity bus to the island.">'
            f'<title>How Notch works</title><defs>{defs}</defs><style>{style}</style>{"".join(out)}</svg>')


media = Path(__file__).resolve().parents[2] / "docs" / "media"
for name, theme in THEMES.items():
    (media / f"architecture-{name}.svg").write_text(build(theme))
    print("wrote", media / f"architecture-{name}.svg")
