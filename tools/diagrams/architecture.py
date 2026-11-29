"""Draws docs/media/architecture-{light,dark}.svg. Run: python3 tools/diagrams/architecture.py"""
from pathlib import Path
from xml.sax.saxutils import escape

W, H = 1200, 830
THEMES = {
    "light": dict(bg="#ffffff", ink="#1d1d1f", muted="#5f6368", box="#f7f7fa", line="#d5d5dd", arrow="#6e6e78",
                  chat="#8b45d1", chatFill="#f6effd", attn="#0b8a91", attnFill="#eaf7f8", claude="#c4643f", codex="#0d8f6e",
                  cloudFill="#fbfbfd", seal="#b45309"),
    "dark": dict(bg="#0d1117", ink="#e6edf3", muted="#9aa4b2", box="#161b22", line="#30363d", arrow="#8b949e",
                 chat="#c28cfd", chatFill="#1b1426", attn="#4dd1d6", attnFill="#0f1f22", claude="#e88c6b", codex="#40c79e",
                 cloudFill="#11161d", seal="#f59e0b"),
}

def build(t):
    out = []
    add = out.append
    def box(x, y, w, h, title, sub=(), stroke=None, fill=None, dash=False, accent=None):
        dashed = ' stroke-dasharray="5 4"' if dash else ""
        add(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="10" fill="{fill or t["box"]}" stroke="{stroke or t["line"]}"'
            f' stroke-width="1.4"{dashed}/>')
        if accent:
            add(f'<rect x="{x}" y="{y + 10}" width="4" height="{h - 20}" rx="2" fill="{accent}"/>')
        lines = 1 + len(sub)
        top = y + h / 2 - (lines - 1) * 9 + 5
        add(f'<text x="{x + w / 2}" y="{top}" text-anchor="middle" class="t">{escape(title)}</text>')
        for i, s in enumerate(sub):
            add(f'<text x="{x + w / 2}" y="{top + 18 * (i + 1)}" text-anchor="middle" class="s">{escape(s)}</text>')
    def arrow(points, label=None, at=None, color=None, dash=False, both=False, anchor="start"):
        c = color or t["arrow"]
        d = "M" + " L".join(f"{x},{y}" for x, y in points)
        mid = "arrowC" if color == t["chat"] else "arrowA" if color == t["attn"] else "arrow"
        dashed = ' stroke-dasharray="4 4"' if dash else ""
        start = f' marker-start="url(#{mid})"' if both else ""
        add(f'<path d="{d}" fill="none" stroke="{c}" stroke-width="1.6"{dashed} marker-end="url(#{mid})"{start}/>')
        if label:
            lx, ly = at
            add(f'<text x="{lx}" y="{ly}" text-anchor="{anchor}" class="l">{escape(label)}</text>')

    add(f'<rect width="{W}" height="{H}" fill="{t["bg"]}"/>')
    add(f'<text x="30" y="38" class="h">How Notch works</text>')
    add(f'<text x="30" y="60" class="s">Everything runs on your Mac. Only the CLIs talk to the cloud, with your own subscriptions.</text>')

    # Cloud: subscriptions
    box(40, 82, 260, 46, "Claude subscription", ["Anthropic"], dash=True, fill=t["cloudFill"])
    box(330, 82, 260, 46, "ChatGPT subscription", ["OpenAI"], dash=True, fill=t["cloudFill"])

    # Outside Notch, on the Mac
    box(40, 160, 260, 62, "Claude Code CLI", ["terminal sessions and hooks"], accent=t["claude"])
    box(330, 160, 260, 62, "Codex CLI", ["notify relay · approval hook · logs"], accent=t["codex"])
    box(620, 160, 260, 62, "Your scripts · SysMon", ["notch put build …"])
    box(910, 160, 250, 62, "macOS", ["notifications · media · power"])
    arrow([(170, 128), (170, 160)], dash=True); arrow([(460, 128), (460, 160)], dash=True)

    # Notch.app container and its two lanes
    add(f'<rect x="20" y="278" width="1160" height="392" rx="16" fill="none" stroke="{t["chat"]}" stroke-width="2"/>')
    add(f'<rect x="34" y="266" width="110" height="24" rx="6" fill="{t["bg"]}"/>')
    add(f'<text x="44" y="283" class="h2" fill="{t["chat"]}">Notch.app</text>')
    add(f'<rect x="40" y="296" width="540" height="358" rx="12" fill="{t["chatFill"]}"/>')
    add(f'<text x="56" y="316" class="lane" fill="{t["chat"]}">CHAT</text>')
    add(f'<rect x="620" y="296" width="540" height="358" rx="12" fill="{t["attnFill"]}"/>')
    add(f'<text x="1144" y="316" text-anchor="end" class="lane" fill="{t["attn"]}">ATTENTION</text>')

    box(60, 328, 240, 72, "Agent runners", ["claude -p (stream-json, persistent)", "codex exec --resume"], stroke=t["chat"])
    box(320, 328, 240, 72, "Usage reader", ["5-hour and weekly windows", "switch at 95 %"], stroke=t["chat"])
    box(60, 440, 500, 72, "Chat session", ["conversations · approvals · queue and steer", "handoff between agents · projects"], stroke=t["chat"])
    box(60, 556, 240, 72, "Chat view", ["Markdown, code, tools used", "reasoning, usage gauges"], stroke=t["chat"])
    box(320, 556, 240, 72, "Artifact view", ["sealed web view: CSP, no files,", "no navigation"], stroke=t["seal"])

    box(640, 328, 250, 72, "Activity bus", ["HTTP/1.1 on a Unix socket", "~/…/Notch/bus.sock"], stroke=t["attn"])
    box(640, 440, 250, 72, "Activity store", ["priority, visibility, expiry"], stroke=t["attn"])
    box(640, 556, 250, 72, "Island view", ["the notch: activities,", "requests, media, previews"], stroke=t["attn"])
    box(910, 328, 230, 72, "On disk", ["conversations.json", "Application Support/Notch"])

    # You
    add(f'<text x="30" y="712" class="lane" fill="{t["muted"]}">YOU</text>')
    box(60, 724, 500, 62, "The chat", ["in the notch panel or its own window"], fill=t["bg"])
    box(640, 724, 250, 62, "The notch", ["one glance, one click"], fill=t["bg"])

    # Chat lane arrows
    arrow([(140, 328), (140, 222)], "spawns, streams", (148, 300), color=t["chat"], both=True)
    arrow([(260, 328), (260, 296), (420, 296), (420, 222)], "codex exec", (428, 290), color=t["chat"], both=True)
    arrow([(540, 222), (540, 328)], "logs (FSEvents)", (548, 312), color=t["chat"])
    arrow([(180, 400), (180, 440)], color=t["chat"], both=True)
    arrow([(440, 400), (440, 440)], color=t["chat"])
    arrow([(180, 512), (180, 556)], color=t["chat"])
    arrow([(440, 512), (440, 556)], color=t["chat"])
    arrow([(180, 628), (180, 724)], color=t["chat"], both=True)
    arrow([(560, 500), (590, 500), (590, 534), (1025, 534), (1025, 400)], "saved chats", (1033, 470), color=t["chat"])

    # Attention lane arrows
    arrow([(270, 222), (270, 240), (700, 240), (700, 328)], "hooks (curl to bus.sock)", (600, 232), color=t["attn"], anchor="middle")
    arrow([(560, 222), (560, 250), (740, 250), (740, 328)], "notify relay · approval hook", (650, 264), color=t["attn"], anchor="middle")
    arrow([(780, 222), (780, 328)], "notch CLI", (788, 300), color=t["attn"])
    arrow([(1035, 222), (1035, 300), (1150, 300), (1150, 600), (890, 600)], "events (FSEvents, notifications)", (1142, 590), color=t["attn"], anchor="end")
    arrow([(765, 400), (765, 440)], color=t["attn"])
    arrow([(765, 512), (765, 556)], color=t["attn"])
    arrow([(765, 628), (765, 724)], color=t["attn"])
    arrow([(640, 380), (600, 380), (600, 458), (560, 458)], "approval requests", (594, 426), color=t["attn"], anchor="end")

    defs = "".join(
        f'<marker id="{i}" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse">'
        f'<path d="M0,0 L10,5 L0,10 z" fill="{c}"/></marker>'
        for i, c in (("arrow", t["arrow"]), ("arrowC", t["chat"]), ("arrowA", t["attn"])))
    style = (f'text{{font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Helvetica,Arial,sans-serif}}'
             f'.h{{font-size:22px;font-weight:700;fill:{t["ink"]}}}.h2{{font-size:15px;font-weight:700}}'
             f'.t{{font-size:14px;font-weight:650;fill:{t["ink"]}}}.s{{font-size:12px;fill:{t["muted"]}}}'
             f'.l{{font-size:11.5px;font-weight:600;fill:{t["muted"]};paint-order:stroke;stroke:{t["bg"]};stroke-width:4px;stroke-linejoin:round}}.lane{{font-size:11px;font-weight:800;letter-spacing:.12em}}')
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}" role="img" '
            f'aria-label="Architecture of Notch: the Claude Code and Codex CLIs, the chat lane, the attention lane and the user">'
            f'<title>How Notch works</title><defs>{defs}</defs><style>{style}</style>{"".join(out)}</svg>')

media = Path(__file__).resolve().parents[2] / "docs" / "media"
for name, theme in THEMES.items():
    (media / f"architecture-{name}.svg").write_text(build(theme))
    print("wrote", media / f"architecture-{name}.svg")
