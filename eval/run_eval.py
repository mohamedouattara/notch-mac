#!/usr/bin/env python3
"""Evaluation of Notch's multi-agent modes (Quick, Verified, Debate).

Every question has an answer that is computed by this script (Python, SQLite, datetime),
so grading is automatic and no AI judges another AI. Values are random with a fixed seed:
models cannot have memorized them, and the run is reproducible.

The script talks to the running Notch app through its activity bus, so it measures the
real product:
  POST /debate?depth=debate    -> Claude alone and Codex alone (independent first answers),
                                  then the debate result
  POST /debate?depth=verified  -> Claude's answer reviewed by Codex

Usage:  python3 eval/run_eval.py [--suite standard|hard] [--seed 42] [--per-family 5] [--out eval/results]
"""
import argparse, datetime as dt, http.client, json, os, random, re, socket, sqlite3, statistics, time, unicodedata

SOCK = os.path.expanduser("~/Library/Application Support/Notch/bus.sock")
DAYS = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]


class UnixHTTP(http.client.HTTPConnection):
    def __init__(self):
        super().__init__("notch", timeout=600)

    def connect(self):
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.settimeout(600)
        self.sock.connect(SOCK)


def ask(depth, question):
    c = UnixHTTP()
    c.request("POST", f"/debate?depth={depth}", body=question.encode(), headers={"Content-Type": "text/plain"})
    try:
        r = c.getresponse()
        data = json.loads(r.read() or b"{}")
        if r.status != 200:
            raise RuntimeError(data.get("error", f"HTTP {r.status}"))
    finally:
        c.close()
    return data


# ---------------------------------------------------------------- question families

def arithmetic(rng):
    if rng.random() < 0.5:
        a, d, p, k = rng.randint(120, 980), rng.randint(11, 47), rng.choice([3, 4, 6, 7, 8, 12, 15]), rng.randint(7, 23)
        units = a * d
        good = units * (100 - p) // 100
        q = (f"Une usine produit {a} unités par jour pendant {d} jours. {p} % des unités sont défectueuses et éliminées "
             f"(arrondir à l'unité inférieure). Les unités restantes sont emballées par lots de {k}. "
             f"Combien de lots complets obtient-on ?")
        return q, str(good // k), "number"
    x, p1, p2, p3 = rng.randint(1200, 98000) / 100, rng.randint(3, 35), rng.randint(5, 40), rng.randint(2, 19)
    v = round(x * (1 + p1 / 100) * (1 - p2 / 100) * (1 + p3 / 100), 2)
    q = (f"Un prix de {x:.2f} € augmente de {p1} %, puis baisse de {p2} %, puis augmente de {p3} %. "
         f"Quel est le prix final en euros, arrondi au centime ?")
    return q, f"{v:.2f}", "number"


def dates(rng):
    if rng.random() < 0.5:
        d = dt.date(1900, 1, 1) + dt.timedelta(days=rng.randint(0, 73000))
        return (f"Quel jour de la semaine était (ou sera) le {d.day} {['janvier','février','mars','avril','mai','juin','juillet','août','septembre','octobre','novembre','décembre'][d.month-1]} {d.year} ? Réponds par le nom du jour.",
                DAYS[d.weekday()], "word")
    a = dt.date(1990, 1, 1) + dt.timedelta(days=rng.randint(0, 12000))
    b = a + dt.timedelta(days=rng.randint(200, 4000))
    return (f"Combien de jours séparent le {a.isoformat()} du {b.isoformat()} (le premier jour non compté) ?",
            str((b - a).days), "number")


def code(rng):
    xs = [rng.randint(-9, 30) for _ in range(rng.randint(7, 10))]
    k, m = rng.choice([2, 3, 4, 5]), rng.choice([3, 4, 5])
    src = f"""xs = {xs}
total = 0
seen = []
for i, v in enumerate(xs):
    if v % {k} == 0 and v not in seen:
        total += v * i
        seen.append(v)
    elif i % {m} == 1:
        total -= v
    else:
        xs[i] = v + 1
        total += xs[i] // 2
print(total + len(seen))"""
    out = {}
    import io, contextlib
    buf = io.StringIO()
    with contextlib.redirect_stdout(buf):
        exec(src, {}, out)
    return f"Qu'affiche ce programme Python ?\n\n```python\n{src}\n```", buf.getvalue().strip(), "number"


def sql(rng):
    regions = rng.sample(["Nord", "Sud", "Est", "Ouest", "Centre", "Littoral"], 4)
    rows = [(i + 1, rng.choice(regions), rng.randint(10, 500)) for i in range(rng.randint(9, 13))]
    db = sqlite3.connect(":memory:")
    db.execute("create table ventes(id integer, region text, montant integer)")
    db.executemany("insert into ventes values (?,?,?)", rows)
    minimum = rng.randint(2, 3)
    query = (f"SELECT region, SUM(montant) AS total FROM ventes WHERE montant > {rng.randint(40, 120)} "
             f"GROUP BY region HAVING COUNT(*) >= {minimum} ORDER BY total DESC, region LIMIT 1")
    res = db.execute(query).fetchall()
    answer = res[0][0] if res else "aucune"
    table = "\n".join(f"| {r[0]} | {r[1]} | {r[2]} |" for r in rows)
    q = (f"Voici la table `ventes` :\n\n| id | region | montant |\n|---|---|---|\n{table}\n\n"
         f"Quelle région renvoie cette requête ? (réponds « aucune » si elle ne renvoie rien)\n\n```sql\n{query}\n```")
    return q, answer, "word"


WORDS = ("données pipeline modèle entrepôt requête agrégat tableau indicateur serveur réseau batterie énergie "
         "écran processeur mémoire disque terminal session agent encoche widget alerte profil rapport mesure").split()


def letters(rng):
    sentence = " ".join(rng.choice(WORDS) for _ in range(rng.randint(18, 26)))
    letter = rng.choice("eatrsn")
    count = sentence.count(letter)
    return (f"Dans la phrase suivante, combien de fois apparaît la lettre « {letter} » (minuscule, sans accent ; "
            f"les lettres accentuées comme é ou è ne comptent pas) ?\n\n« {sentence} »", str(count), "number")


FAMILIES = {"Arithmetic": arithmetic, "Dates": dates, "Code tracing": code, "SQL": sql, "Letter counting": letters}


# ---------------------------------------------------------------- grading

def final(text):
    if not text:
        return None
    for line in reversed(text.splitlines()):
        clean = line.replace("*", "").strip()
        m = re.search(r"(?:ANSWER|R[ÉE]PONSE)\s*[:：\-—]\s*(.+)", clean, re.I)
        if m:
            return m.group(1).strip()
    return None


def norm(s):
    s = unicodedata.normalize("NFD", s.lower())
    return "".join(c for c in s if unicodedata.category(c) != "Mn")


def correct(answer, expected, kind):
    if answer is None:
        return False
    if kind == "integer":
        text = answer.strip().strip("`").strip().replace("−", "-")
        if not re.fullmatch(r"[+-]?(?:\d+|\d{1,3}(?:[ ,\u00a0\u202f]\d{3})+)", text):
            return False
        return int(re.sub(r"[\s,]", "", text)) == int(expected)
    if kind == "number":
        compact = re.sub(r"\s", "", answer)          # espaces, insécables et fines insécables (« 1 085 »)
        nums = re.findall(r"-?\d+(?:[.,]\d+)?", compact)
        if not nums:
            return False
        try:
            got = float(nums[0].replace(",", "."))
        except ValueError:
            return False
        return abs(got - float(expected)) < 0.005
    return norm(expected) in norm(answer)


# ---------------------------------------------------------------- run

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--suite", choices=("standard", "hard"), default="standard")
    ap.add_argument("--seed", type=int, default=42)
    ap.add_argument("--per-family", type=int, default=5)
    ap.add_argument("--out", default=os.path.join(os.path.dirname(__file__), "results"))
    ap.add_argument("--report", help="regenerate the Markdown report from an existing run-*.json")
    ap.add_argument("--resume", help="retry failed or pending cases in a saved run")
    args = ap.parse_args()
    if args.report:
        with open(args.report) as f:
            data = json.load(f)
        args.seed = data["seed"]
        args.suite = data.get("suite", "standard")
        return report(data["records"], args.report.replace(".json", ".md"), args)
    previous = {}
    if args.resume:
        with open(args.resume) as f:
            data = json.load(f)
        args.seed = data["seed"]
        args.suite = data.get("suite", "standard")
        args.per_family = data["per_family"]
        previous = {(r["family"], r["question"]): r for r in data["records"]}
    if args.per_family < 1:
        ap.error("--per-family must be positive")
    families = FAMILIES
    if args.suite == "hard":
        from hard_questions import HARD_FAMILIES
        families = HARD_FAMILIES
    rng = random.Random(args.seed)
    os.makedirs(args.out, exist_ok=True)
    stamp = dt.datetime.now().strftime("%Y%m%d-%H%M%S")
    path = args.resume or os.path.join(args.out, f"run-{stamp}.json")
    saved = dict(previous)
    tasks = [(fam, *gen(rng)) for fam, gen in families.items() for _ in range(args.per_family)]
    if previous.keys() - {(family, question) for family, question, _, _ in tasks}:
        ap.error("The saved run had different questions. Use the same generator version to resume it.")

    def checkpoint():
        with open(path + ".tmp", "w") as f:
            json.dump({"suite": args.suite, "seed": args.seed, "per_family": args.per_family,
                       "records": list(saved.values())}, f, ensure_ascii=False, indent=1)
        os.replace(path + ".tmp", path)

    for n, (fam, question, expected, kind) in enumerate(tasks, 1):
        key = (fam, question)
        rec = dict(previous.get(key, {"family": fam, "question": question, "expected": expected, "kind": kind}))
        quota_limited = False
        for depth in ("debate", "verified"):
            if depth in rec and "error" not in rec[depth]:
                continue
            try:
                requirement = "\n\nEnd with ANSWER: followed by the bare integer." if kind == "integer" else ""
                r = ask(depth, question + requirement)
                rec[depth] = r
            except Exception as e:  # transport and provider failures are reported separately from accuracy
                error = str(e)
                quota_limited = any(term in error.lower() for term in ("usage limit", "spend limit", "rate limit", "hit your limit"))
                rec[depth] = {"error": "Agent usage limit reached" if quota_limited else error}
                print(f"  {depth} request failed: {rec[depth]['error']}", flush=True)
                if quota_limited:
                    break
        d, v = rec.get("debate", {}), rec.get("verified", {})
        steps = {(s["agent"], s["phase"]): s["text"] for s in d.get("steps", [])}
        rec["answers"] = {
            "Claude alone": final(steps.get(("Claude", "Answer")) or steps.get(("Claude", "Réponse"))),
            "Codex alone": final(steps.get(("Codex", "Answer")) or steps.get(("Codex", "Réponse"))),
            "Verified": final(v.get("answer")),
            "Debate": final(d.get("answer")),
        }
        rec["correct"] = {m: correct(a, expected, kind) for m, a in rec["answers"].items()}
        saved[key] = rec
        checkpoint()
        print(f"[{n:2}/{len(tasks)}] {fam:16} expected={expected:>10} "
              + " ".join(f"{m.split()[0]}={'✓' if ok else '✗'}" for m, ok in rec["correct"].items())
              + f"  debate {d.get('seconds', 0):.0f}s/{d.get('calls', 0)} calls", flush=True)
        if quota_limited:
            print(f"Resume after access returns: python3 eval/run_eval.py --resume {path}", flush=True)
            break
    report(list(saved.values()), path.replace(".json", ".md"), args)


def report(records, path, args):
    modes = ["Claude alone", "Codex alone", "Verified", "Debate"]
    fams = list(dict.fromkeys(r["family"] for r in records))
    models = sorted({m for r in records for k in ("debate", "verified") for m in r.get(k, {}).get("models", [])})
    def available(record, mode):
        return "answer" in record.get("verified" if mode == "Verified" else "debate", {})
    lines = [f"# Evaluation run — {args.suite} suite, seed {args.seed}, {len(records)} questions", "",
             "Models: " + (", ".join(models) if models else "not recorded") + " — all through the local Claude Code and Codex CLIs (subscriptions, no API key).", "",
             "| Family | " + " | ".join(modes) + " |", "|---|" + "---|" * len(modes)]
    for fam in fams + ["**All**"]:
        rs = records if fam == "**All**" else [r for r in records if r["family"] == fam]
        cells = []
        for mode in modes:
            scored = [r for r in rs if available(r, mode)]
            cells.append(f"{sum(r['correct'][mode] for r in scored)}/{len(scored)}" if scored else "—")
        lines.append(f"| {fam} | " + " | ".join(cells) + " |")
    completed = [r for r in records if available(r, "Debate")]
    deb = [r["debate"] for r in completed]
    fixed = sum(1 for r in completed if r["correct"]["Debate"] and not r["correct"]["Claude alone"])
    broke = sum(1 for r in completed if not r["correct"]["Debate"] and r["correct"]["Claude alone"])
    v_broke = sum(1 for r in completed if available(r, "Verified") and not r["correct"]["Verified"] and r["correct"]["Claude alone"])
    codex_wrong = [r for r in completed if not r["correct"]["Codex alone"]]
    codex_fixed = sum(1 for r in codex_wrong if r["correct"]["Debate"])
    first = [d for d in deb if d.get("calls") == 2]          # accord immédiat : pas de critique
    critique = [d for d in deb if d.get("calls") == 4]       # accord après la critique croisée
    synthesis = [d for d in deb if d.get("calls") == 5]      # synthèse nécessaire
    med = lambda xs: f"{statistics.median([x['seconds'] for x in xs]):.0f} s" if xs else "—"
    failures = {mode: sum("error" in r.get(mode, {}) for r in records) for mode in ("debate", "verified")}
    lines += ["", "Scores use completed requests. A dash means no requests completed for this family and mode.",
              f"Request failures: Debate {failures['debate']}, Verified {failures['verified']}.",
              "", "| How the debate ended | Questions | Median duration |", "|---|---|---|",
              f"| Agreement at the first round (2 calls) | {len(first)} | {med(first)} |",
              f"| Agreement after cross-critique (4 calls) | {len(critique)} | {med(critique)} |",
              f"| Synthesis needed (5 calls) | {len(synthesis)} | {med(synthesis)} |",
              "", f"- Errors of Codex alone fixed by the debate: {codex_fixed}/{len(codex_wrong)}",
              f"- Errors of Claude alone fixed by the debate: {fixed}",
              f"- Correct answers of Claude alone broken by the debate: {broke}",
              f"- Correct answers of Claude alone broken by Verified (Codex review): {v_broke}"]
    with open(path, "w") as f:
        f.write("\n".join(l for l in lines if l is not None) + "\n")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
