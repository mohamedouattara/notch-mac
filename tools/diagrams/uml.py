"""Small UML toolkit for Notch's documentation: sequence, activity and state machine diagrams as SVG.

Every diagram is drawn twice, for GitHub's light and dark themes, with the same notation:
- a frame with its UML tab (`sd`, `act`, `stm`) and title;
- solid line and filled head: a call or a transition; dashed line and open head: a reply;
- numbered messages or steps, in the order they happen;
- a notation footer, so a reader who does not know UML can still read it.
"""
from xml.sax.saxutils import escape

THEMES = {
    "light": dict(bg="#ffffff", ink="#1d1d1f", muted="#5f6368", head="#f7f7fa", line="#9a9aa5", frame="#7a7a85",
                  frameFill="#fafafc", act="#ede4fb", actLine="#8b45d1", notch="#8b45d1", attn="#0b8a91",
                  claude="#c4643f", codex="#0d8f6e", user="#1d1d1f", num="#8b45d1", ok="#1a7f37", no="#cf222e",
                  wait="#9a6700", stateFill="#f6effd", decision="#fff8e1", decisionLine="#9a6700"),
    "dark": dict(bg="#0d1117", ink="#e6edf3", muted="#9aa4b2", head="#161b22", line="#6e7681", frame="#8b949e",
                 frameFill="#11161d", act="#2a1f3d", actLine="#c28cfd", notch="#c28cfd", attn="#4dd1d6",
                 claude="#e88c6b", codex="#40c79e", user="#e6edf3", num="#c28cfd", ok="#3fb950", no="#f85149",
                 wait="#d29922", stateFill="#1b1426", decision="#2b2410", decisionLine="#d29922"),
}


class Canvas:
    def __init__(self, t, width):
        self.t, self.W, self.out = t, width, []

    # Primitives
    def add(self, s):
        self.out.append(s)

    def text(self, x, y, s, cls, anchor="middle", fill=None):
        f = f' fill="{fill}"' if fill else ""
        self.add(f'<text x="{x}" y="{y}" text-anchor="{anchor}" class="{cls}"{f}>{escape(s)}</text>')

    def numbered(self, x, y, n, label, anchor="middle", cls="msg"):
        self.add(f'<text x="{x}" y="{y}" text-anchor="{anchor}" class="{cls}"><tspan class="n" fill="{self.t["num"]}">{n}:</tspan> '
                 f'{escape(label)}</text>')

    def line(self, points, reply=False, color=None, width=1.5):
        c = color or self.t["ink"]
        d = "M" + " L".join(f"{x},{y}" for x, y in points)
        dash = ' stroke-dasharray="6 4"' if reply else ""
        marker = ("reply" if reply else "sync") + ("" if c == self.t["ink"] else "-" + c.strip("#"))
        self._markers.add((marker, c, reply))
        self.add(f'<path d="{d}" fill="none" stroke="{c}" stroke-width="{width}"{dash} marker-end="url(#{marker})"/>')

    _markers = set()

    def frame(self, kind, title, height):
        t = self.t
        self.add(f'<rect x="12" y="12" width="{self.W - 24}" height="{height - 24}" fill="none" stroke="{t["frame"]}" stroke-width="1.2"/>')
        w = 40 + len(kind + title) * 8.2
        self.add(f'<path d="M12,12 h{w} v22 l-10,10 h-{w - 10} z" fill="{t["frameFill"]}" stroke="{t["frame"]}" stroke-width="1.2"/>')
        self.text(22, 33, f"{kind}  {title}", "tab", "start")

    def footer(self, y, items):
        """items: ("call" | "reply" | "active" | "text", label)"""
        t, x = self.t, 30
        self.text(x, y, "How to read it:", "foot", "start"); x += 112
        for kind, label in items:
            if kind in ("call", "reply"):
                self.line([(x, y - 5), (x + 40, y - 5)], reply=kind == "reply"); x += 48
            elif kind == "active":
                self.add(f'<rect x="{x}" y="{y - 12}" width="10" height="16" fill="{t["act"]}" stroke="{t["actLine"]}"/>'); x += 16
            self.text(x, y, label, "foot", "start")
            x += len(label) * 6.6 + 22

    def svg(self, height, title, aria):
        t = self.t
        defs = "".join(
            f'<marker id="{m}" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="8" markerHeight="8" orient="auto">'
            + (f'<path d="M0,0 L10,5 L0,10" fill="none" stroke="{c}" stroke-width="1.6"/>' if reply
               else f'<path d="M0,0 L10,5 L0,10 z" fill="{c}"/>') + '</marker>'
            for m, c, reply in sorted(self._markers))
        style = (f'text{{font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Helvetica,Arial,sans-serif;fill:{t["ink"]}}}'
                 f'.tab{{font-size:15px;font-weight:700}}.head{{font-size:14.5px;font-weight:700}}'
                 f'.headsub{{font-size:11.5px;fill:{t["muted"]}}}'
                 f'.msg{{font-size:13px;paint-order:stroke;stroke:{t["bg"]};stroke-width:5px;stroke-linejoin:round}}'
                 f'.n{{font-weight:800}}.frag{{font-size:13px;font-weight:800}}'
                 f'.guard{{font-size:13px;font-style:italic;fill:{t["muted"]};paint-order:stroke;stroke:{t["bg"]};stroke-width:6px;stroke-linejoin:round}}'
                 f'.foot{{font-size:12.5px;fill:{t["muted"]}}}.box{{font-size:14px;font-weight:600}}.boxsub{{font-size:12px;fill:{t["muted"]}}}'
                 f'.edge{{font-size:12.5px;font-weight:600;paint-order:stroke;stroke:{t["bg"]};stroke-width:5px;stroke-linejoin:round}}')
        body = "".join(self.out)
        Canvas._markers = set()
        return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {self.W} {height}" width="{self.W}" height="{height}" '
                f'role="img" aria-label="{escape(aria)}"><title>{escape(title)}</title><defs>{defs}</defs><style>{style}</style>'
                f'<rect width="{self.W}" height="{height}" fill="{t["bg"]}" style="mix-blend-mode:normal"/>{body}</svg>')


# ---------------------------------------------------------------------------------------------------------------
# Sequence diagrams


def sequence(t, title, aria, lifelines, script, width=1200, activations=()):
    """lifelines: [(key, title, subtitle, x, kind)] with kind actor|notch|claude|codex|plain.
    script: ("msg", from, to, label, reply) · ("self", on, label) · ("alt"|"opt", guard) · ("else", guard) · ("end",)
    activations: [(key, first message number, last message number)]."""
    c = Canvas(t, width)
    X = {k: x for k, _, _, x, _ in lifelines}
    y, rows, stack, frames, n = 170, [], [], [], 0
    for item in script:
        kind = item[0]
        if kind in ("alt", "opt"):
            y += 14; stack.append(dict(kind=kind, guard=item[1], top=y, elses=[])); y += 46
        elif kind == "else":
            y += 8; stack[-1]["elses"].append((y, item[1])); y += 44
        elif kind == "end":
            f = stack.pop(); f["bottom"] = y + 4; f["depth"] = len(stack); frames.append(f); y += 18
        else:
            n += 1; rows.append((n, y, item)); y += 38 + (12 if kind == "self" else 0)
    bottom = y + 30
    height = bottom + 44
    c.add('')  # background is added by svg()
    c.frame("sd", title, height)
    left = min(X.values()); right = max(X.values())
    guards = []
    for f in sorted(frames, key=lambda f: f["depth"]):
        inset = 14 * f["depth"]
        x1, x2 = left + 70 + inset if lifelines[0][4] == "actor" else left - 80 + inset, right + 90 - inset
        x1 = sorted(X.values())[1] - 70 + inset if lifelines[0][4] == "actor" else x1
        c.add(f'<rect x="{x1}" y="{f["top"]}" width="{x2 - x1}" height="{f["bottom"] - f["top"]}" fill="none" stroke="{t["frame"]}" stroke-width="1.2"/>')
        c.add(f'<path d="M{x1},{f["top"]} h44 v14 l-8,8 h-36 z" fill="{t["frameFill"]}" stroke="{t["frame"]}" stroke-width="1.2"/>')
        c.text(x1 + 6, f["top"] + 16, f["kind"], "frag", "start")
        guards.append((x1 + 54, f["top"] + 16, f["guard"]))
        for ey, g in f["elses"]:
            c.add(f'<line x1="{x1}" y1="{ey}" x2="{x2}" y2="{ey}" stroke="{t["frame"]}" stroke-width="1.2" stroke-dasharray="7 5"/>')
            guards.append((x1 + 10, ey + 18, g))
    for key, name, sub, x, kind in lifelines:
        c.add(f'<line x1="{x}" y1="126" x2="{x}" y2="{bottom}" stroke="{t["line"]}" stroke-width="1.2" stroke-dasharray="6 5"/>')
        if kind == "actor":
            u = t["user"]
            c.add(f'<circle cx="{x}" cy="68" r="9" fill="none" stroke="{u}" stroke-width="2"/>')
            c.add(f'<path d="M{x},77 v22 M{x - 14},86 h28 M{x},99 l-11,16 M{x},99 l11,16" stroke="{u}" stroke-width="2" fill="none"/>')
            c.text(x, 134, name, "head")
            continue
        color = {"notch": t["notch"], "claude": t["claude"], "codex": t["codex"], "attn": t["attn"]}.get(kind, t["line"])
        c.add(f'<rect x="{x - 78}" y="62" width="156" height="58" rx="6" fill="{t["head"]}" stroke="{color}" stroke-width="1.8"/>')
        c.text(x, 88, name, "head"); c.text(x, 106, sub, "headsub")
    ys = {i: y for i, y, _ in rows}
    for key, a, b in activations:
        y1, y2 = ys[a] - 4, ys[b] + (30 if rows[b - 1][2][0] == "self" else 4)
        c.add(f'<rect x="{X[key] - 6}" y="{y1}" width="12" height="{y2 - y1}" fill="{t["act"]}" stroke="{t["actLine"]}" stroke-width="1"/>')
    for i, y, item in rows:
        if item[0] == "self":
            _, on, label = item
            x = X[on] + 6
            c.line([(x, y), (x + 44, y), (x + 44, y + 18), (x + 6, y + 18)])
            c.numbered(x + 52, y + 13, i, label, "start")
            continue
        _, a, b, label, reply = item
        sign = 1 if X[b] > X[a] else -1
        x1, x2 = X[a] + 6 * sign, X[b] - 7 * sign
        c.line([(x1, y), (x2, y)], reply=reply)
        c.numbered((x1 + x2) / 2, y - 7, i, label)
    for gx, gy, g in guards:
        c.text(gx, gy, g, "guard", "start")
    c.footer(bottom + 20, [("call", "call"), ("reply", "reply"), ("active", "busy"),
                           ("text", "alt: one case or the other · opt: only if the condition in [ ] is true · numbers: the order")])
    return c.svg(height, title, aria)


# ---------------------------------------------------------------------------------------------------------------
# Activity and state machine diagrams: placed by hand, drawn with these shapes.


class Flow(Canvas):
    def start(self, x, y):
        self.add(f'<circle cx="{x}" cy="{y}" r="11" fill="{self.t["ink"]}"/>')

    def stop(self, x, y):
        self.add(f'<circle cx="{x}" cy="{y}" r="13" fill="none" stroke="{self.t["ink"]}" stroke-width="2"/>')
        self.add(f'<circle cx="{x}" cy="{y}" r="8" fill="{self.t["ink"]}"/>')

    def action(self, x, y, w, h, label, sub="", n=None, color=None, fill=None, r=14):
        t = self.t
        self.add(f'<rect x="{x - w / 2}" y="{y - h / 2}" width="{w}" height="{h}" rx="{r}" fill="{fill or t["head"]}" '
                 f'stroke="{color or t["line"]}" stroke-width="1.8"/>')
        ty = y + (-4 if sub else 5)
        if n is not None:
            self.numbered(x, ty, n, label, cls="box")
        else:
            self.text(x, ty, label, "box")
        if sub:
            self.text(x, ty + 18, sub, "boxsub")

    def decision(self, x, y, label, w=250, h=64, n=None):
        t = self.t
        self.add(f'<path d="M{x},{y - h / 2} L{x + w / 2},{y} L{x},{y + h / 2} L{x - w / 2},{y} z" fill="{t["decision"]}" '
                 f'stroke="{t["decisionLine"]}" stroke-width="1.8"/>')
        if n is not None:
            self.numbered(x, y + 5, n, label, cls="box")
        else:
            self.text(x, y + 5, label, "box")

    def edge(self, points, label=None, at=None, color=None, anchor="middle"):
        self.line(points, color=color)
        if label:
            self.text(at[0], at[1], label, "edge", anchor, fill=color or self.t["ink"])


def write(media, name, build):
    for theme, t in THEMES.items():
        (media / f"{name}-{theme}.svg").write_text(build(t))
        print("wrote", media / f"{name}-{theme}.svg")
