"""Draws docs/media/architecture-{light,dark}.svg. Run: python3 tools/diagrams/architecture.py

An overview for newcomers: you on the left, Notch in the middle (the chat and the notch), the AI agents and
their subscriptions on the right, and the extensions that plug into Notch at the bottom (SysMon, your scripts).
Every arrow carries a short sentence; the internals are described in docs/architecture.md.
"""
from pathlib import Path
from xml.sax.saxutils import escape

W, H = 1200, 1050
THEMES = {
    "light": dict(bg="#ffffff", ink="#1d1d1f", muted="#5f6368", box="#f7f7fa", line="#c9c9d3", arrow="#6e6e78",
                  notch="#8b45d1", notchFill="#faf6fe", chat="#8b45d1", chatFill="#f1e6fc", attn="#0b8a91",
                  attnFill="#e3f4f5", ext="#c26a06", extFill="#fff7ec", claude="#c4643f", codex="#0d8f6e"),
    "dark": dict(bg="#0d1117", ink="#e6edf3", muted="#9aa4b2", box="#161b22", line="#3d444d", arrow="#9aa4b2",
                 notch="#c28cfd", notchFill="#151020", chat="#c28cfd", chatFill="#221833", attn="#4dd1d6",
                 attnFill="#10262a", ext="#f5a524", extFill="#221a0e", claude="#e88c6b", codex="#40c79e"),
}


def build(t):
    out = []
    add = out.append

    def rect(x, y, w, h, stroke, fill, dash=False, width=1.6, r=14):
        dashed = ' stroke-dasharray="7 5"' if dash else ""
        add(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{fill}" stroke="{stroke}" stroke-width="{width}"{dashed}/>')

    def text(x, y, s, cls, anchor="middle", fill=None):
        f = f' fill="{fill}"' if fill else ""
        add(f'<text x="{x}" y="{y}" text-anchor="{anchor}" class="{cls}"{f}>{escape(s)}</text>')

    def card(x, y, w, h, title, lines=(), stroke=None, fill=None, dash=False, accent=None):
        rect(x, y, w, h, stroke or t["line"], fill or t["box"], dash)
        if accent:
            add(f'<rect x="{x}" y="{y + 12}" width="5" height="{h - 24}" rx="2.5" fill="{accent}"/>')
        top = y + h / 2 - len(lines) * 9.5 + 5
        text(x + w / 2, top, title, "t")
        for i, s in enumerate(lines):
            text(x + w / 2, top + 19 * (i + 1), s, "s")

    def arrow(points, color, label=None, at=None, anchor="middle", dash=False, both=False):
        marker = {t["chat"]: "mC", t["attn"]: "mA", t["ext"]: "mE"}.get(color, "mG")
        d = "M" + " L".join(f"{x},{y}" for x, y in points)
        dashed = ' stroke-dasharray="6 5"' if dash else ""
        start = f' marker-start="url(#{marker})"' if both else ""
        add(f'<path d="{d}" fill="none" stroke="{color}" stroke-width="2.2"{dashed} marker-end="url(#{marker})"{start}/>')
        if label:
            text(at[0], at[1], label, "l", anchor, fill=color)

    def person(cx, cy, color):
        add(f'<circle cx="{cx}" cy="{cy - 16}" r="13" fill="none" stroke="{color}" stroke-width="2.4"/>')
        add(f'<path d="M{cx - 24},{cy + 24} C{cx - 24},{cy + 2} {cx + 24},{cy + 2} {cx + 24},{cy + 24}" fill="none" stroke="{color}" stroke-width="2.4"/>')

    def plug(x, y, color):
        # A small plug: the sign of an extension.
        add(f'<rect x="{x}" y="{y}" width="16" height="12" rx="3" fill="{color}"/>')
        add(f'<path d="M{x + 4},{y} v-6 M{x + 12},{y} v-6 M{x + 8},{y + 12} v6" stroke="{color}" stroke-width="2.4" stroke-linecap="round"/>')

    def step(n, x, y, color):
        add(f'<circle cx="{x}" cy="{y}" r="12" fill="{color}" stroke="{t["bg"]}" stroke-width="2"/>')
        text(x, y + 4.5, str(n), "num", fill=t["bg"])

    add(f'<rect width="{W}" height="{H}" fill="{t["bg"]}"/>')
    text(40, 46, "How Notch works", "h", "start")
    text(40, 72, "Notch sits between you and your AI agents, and shows in the notch what needs you.", "sub", "start")

    # You
    rect(40, 250, 170, 230, t["line"], t["box"])
    person(125, 320, t["ink"])
    text(125, 380, "You", "t")
    text(125, 402, "on your Mac", "s")

    # Notch
    rect(300, 130, 440, 470, t["notch"], t["notchFill"], width=2.4, r=20)
    text(520, 166, "Notch", "big", fill=t["notch"])
    card(330, 192, 380, 150, "The chat", ["Ask Claude Code and Codex in one place.", "Every action on your Mac waits", "for your approval."],
         stroke=t["chat"], fill=t["chatFill"])
    card(330, 400, 380, 150, "The notch", ["Shows what needs you: agent requests,", "replies ready, activities", "from your extensions."],
         stroke=t["attn"], fill=t["attnFill"])

    # Agents and subscriptions
    text(905, 150, "YOUR AI AGENTS", "lane", fill=t["muted"])
    card(820, 170, 170, 72, "Claude Code", ["on your Mac"], accent=t["claude"])
    card(820, 312, 170, 72, "Codex", ["on your Mac"], accent=t["codex"])
    card(1030, 170, 140, 72, "Claude", ["subscription"], dash=True)
    card(1030, 312, 140, 72, "ChatGPT", ["subscription"], dash=True)
    arrow([(990, 206), (1030, 206)], t["arrow"], dash=True, both=True)
    arrow([(990, 348), (1030, 348)], t["arrow"], dash=True, both=True)
    arrow([(905, 242), (905, 312)], t["chat"], both=True)
    takeover = (924, 276)

    # A request, numbered in the order it happens (the same order as the sequence diagram).
    arrow([(210, 300), (330, 268)], t["chat"])
    arrow([(330, 300), (210, 332)], t["chat"])
    arrow([(210, 440), (330, 470)], t["attn"])
    arrow([(710, 230), (820, 206)], t["chat"])
    arrow([(820, 348), (710, 300)], t["chat"])
    arrow([(860, 384), (860, 475), (710, 475)], t["attn"])

    def labelled(n, x, y, color, *lines):
        step(n, x, y - 5, color)
        for i, line in enumerate(lines):
            text(x + 18, y + 16 * i, line, "l", "start", fill=color)

    labelled(1, 228, 268, t["chat"], "you ask")
    labelled(2, 728, 206, t["chat"], "message")
    labelled(3, 746, 446, t["attn"], "asks to act", "on your Mac")
    labelled(4, 228, 434, t["attn"], "you approve")
    labelled(6, 734, 350, t["chat"], "answer")
    labelled(7, 228, 352, t["chat"], "you read it")
    labelled(5, takeover[0], takeover[1], t["chat"], "one takes over at", "the limit (if needed)")

    # Extensions
    text(300, 644, "EXTENSIONS · separate apps that plug into Notch", "lane", "start", fill=t["ext"])
    card(330, 660, 180, 80, "SysMon", ["battery, power, USB"], stroke=t["ext"], fill=t["extFill"], dash=True)
    plug(342, 676, t["ext"])
    card(530, 660, 180, 80, "Your scripts", ["builds, deploys…"], stroke=t["ext"], fill=t["extFill"], dash=True)
    plug(542, 676, t["ext"])
    arrow([(420, 660), (420, 550)], t["ext"], "send activities", (428, 582), "start")
    arrow([(620, 660), (620, 550)], t["ext"])
    card(820, 660, 170, 80, "macOS", ["notifications, music"])
    arrow([(905, 660), (905, 520), (710, 520)], t["arrow"], "events", (914, 600), "start")

    # Legend, in a frame: the steps of a request, then the colors.
    rect(40, 770, 1120, 260, t["line"], t["box"], r=12)
    text(60, 798, "LEGEND", "lane", "start", fill=t["ink"])
    text(60, 826, "A request, step by step", "g", "start", fill=t["muted"])
    steps = [
        (1, t["chat"], "You ask a question in the chat."),
        (2, t["chat"], "Notch sends it, with its context, to Claude Code or Codex."),
        (3, t["attn"], "If the agent wants to act on your Mac, it asks first."),
        (4, t["attn"], "You approve or refuse, in the chat or from the notch."),
        (5, t["chat"], "Near the usage limit, the other agent takes over."),
        (6, t["chat"], "The answer comes back to Notch."),
        (7, t["chat"], "You read it in the chat."),
    ]
    for i, (n, color, label) in enumerate(steps):
        y = 858 + i * 26 if i < 4 else 858 + (i - 4) * 26
        x = 60 if i < 4 else 560
        step(n, x + 10, y - 5, color)
        text(x + 30, y, label, "g", "start")
    # Colors, on the right half below the steps.
    def key(x, y, color, dash, label):
        dashed = ' stroke-dasharray="6 5"' if dash else ""
        add(f'<line x1="{x}" y1="{y - 5}" x2="{x + 36}" y2="{y - 5}" stroke="{color}" stroke-width="2.6"{dashed}/>')
        add(f'<path d="M{x + 30},{y - 10} L{x + 38},{y - 5} L{x + 30},{y} z" fill="{color}"/>')
        text(x + 48, y, label, "g", "start")
    add(f'<line x1="60" y1="978" x2="1140" y2="978" stroke="{t["line"]}"/>')
    key(60, 1006, t["chat"], False, "Purple: the chat")
    key(270, 1006, t["attn"], False, "Teal: the notch")
    key(470, 1006, t["ext"], False, "Orange: an extension")
    key(690, 1006, t["arrow"], True, "Dashed: internet (agents only)")
    plug(950, 994, t["ext"])
    text(974, 1006, "Extension: separate app", "g", "start")
    text(560, 962, "Arrows without a number are not part of a request.", "s", "start")

    defs = "".join(
        f'<marker id="{i}" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse">'
        f'<path d="M0,0 L10,5 L0,10 z" fill="{c}"/></marker>'
        for i, c in (("mG", t["arrow"]), ("mC", t["chat"]), ("mA", t["attn"]), ("mE", t["ext"])))
    style = (f'text{{font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Helvetica,Arial,sans-serif}}'
             f'.h{{font-size:26px;font-weight:700;fill:{t["ink"]}}}.sub{{font-size:15px;fill:{t["muted"]}}}'
             f'.big{{font-size:22px;font-weight:800}}'
             f'.t{{font-size:16px;font-weight:700;fill:{t["ink"]}}}.s{{font-size:13px;fill:{t["muted"]}}}'
             f'.l{{font-size:13px;font-weight:650;paint-order:stroke;stroke:{t["bg"]};stroke-width:5px;stroke-linejoin:round}}'
             f'.g{{font-size:13.5px;fill:{t["ink"]}}}.lane{{font-size:12px;font-weight:800;letter-spacing:.1em}}.num{{font-size:13px;font-weight:800}}')
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}" role="img" '
            f'aria-label="How Notch works: you ask in the chat, Notch sends your message to Claude Code or Codex, which use '
            f'your subscriptions; one takes over when the other reaches its limit. The notch shows agent requests and '
            f'activities from extensions such as SysMon and your scripts.">'
            f'<title>How Notch works</title><defs>{defs}</defs><style>{style}</style>{"".join(out)}</svg>')


media = Path(__file__).resolve().parents[2] / "docs" / "media"
for name, theme in THEMES.items():
    (media / f"architecture-{name}.svg").write_text(build(theme))
    print("wrote", media / f"architecture-{name}.svg")
