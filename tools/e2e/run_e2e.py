#!/usr/bin/env python3
"""End-to-end tests of Notch's chat, driven through the local bus (no clicks).

Claude runs on Haiku to keep the cost low; one Codex answer per Codex test. Every conversation created by the
tests is deleted at the end, and the chat settings (web, terminal, browser) are restored.

Usage: python3 -B tools/e2e/run_e2e.py [test names…]     (all tests when none is given)
Report: tools/e2e/results/<date>.md
"""
import http.client, json, os, socket, subprocess, sys, time, datetime

SOCK = os.path.expanduser("~/Library/Application Support/Notch/bus.sock")
DOMAIN = "com.mohamedouattara.Notch"
created = set()


class UnixHTTP(http.client.HTTPConnection):
    def connect(self):
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.settimeout(30)
        self.sock.connect(SOCK)


def bus(method, path, body=None):
    c = UnixHTTP("notch")
    c.request(method, path, body=body.encode() if isinstance(body, str) else body)
    r = c.getresponse()
    raw = r.read().decode()
    try:
        return r.status, json.loads(raw, strict=False)
    except ValueError:
        return r.status, raw


def chat():
    return bus("GET", "/chat")[1]


def defaults(key, value=None, kind="-string"):
    if value is None:
        subprocess.run(["defaults", "delete", DOMAIN, key], capture_output=True)
    else:
        subprocess.run(["defaults", "write", DOMAIN, key, kind, str(value)], check=True)


fresh = False


def new_chat():
    """Closes the chat; the next message starts a new conversation (not the one closed a moment ago)."""
    global fresh
    bus("DELETE", "/chat")
    fresh = True
    time.sleep(0.8)


def ask(text, keep=False, **params):
    """Sends a message. A new conversation is ephemeral (not saved) unless `keep`: only the tests of the history keep theirs."""
    global fresh
    if fresh:
        params["new"] = 1
        if not keep:
            params["ephemeral"] = 1
        fresh = False
    query = "&".join(f"{k}={v}" for k, v in params.items())
    status, data = bus("POST", "/chat" + ("?" + query if query else ""), text)
    if status != 200:
        raise AssertionError(f"POST /chat → {status} {data}")
    time.sleep(0.5)
    created.add(chat().get("conversation"))


def wait(until, timeout=150, step=2):
    """Polls the chat until `until(state)` is true; returns the last state."""
    end = time.time() + timeout
    while time.time() < end:
        state = chat()
        if until(state):
            return state
        time.sleep(step)
    raise AssertionError(f"timeout after {timeout}s; last state: {state.get('state')} {state.get('error', '')}, "
                         f"last text: {state['messages'][-1]['text'][-200:] if state.get('messages') else ''}")


def idle(state):
    return state.get("state") == "idle" and state.get("messages") and state["messages"][-1]["role"] == "assistant"


def answered():
    return wait(idle)


def last(state):
    return state["messages"][-1]


HAIKU = dict(agent="claudeCode", model="haiku")
PLAIN = dict(web=0, terminal=0, browser=0)


# MARK: tests -----------------------------------------------------------------------------------------------------

def test_quick_answer_and_title():
    new_chat()
    ask("Réponds en une phrase : quelle est la capitale du Japon ?", keep=True, **HAIKU, **PLAIN)
    s = answered()
    m = last(s)
    assert "tokyo" in m["text"].lower(), m["text"]
    assert "Haiku" in m["model"], f"model label: {m['model']}"
    conv = s["conversation"]
    end = time.time() + 45
    while time.time() < end:
        saved = next((c for c in bus("GET", "/chat/saved")[1]["conversations"] if c["id"] == conv), None)
        if saved and saved["titled"]:
            assert not saved["title"].lower().startswith("réponds en une phrase"), saved["title"]
            return f"answer: Tokyo · label: {m['model']} · title: « {saved['title']} »"
        time.sleep(3)
    raise AssertionError("no summarized title after 45 s")


def test_context_memory():
    new_chat()
    ask("Retiens ce code : 4817. Réponds seulement « noté ».", **HAIKU, **PLAIN)
    answered()
    ask("Quel code t'ai-je donné ? Réponds avec le nombre seul.")
    m = last(answered())
    assert "4817" in m["text"], m["text"]
    return "second message recalls 4817"


def test_access_change_mid_conversation():
    new_chat()
    ask("Dis juste bonjour.", **HAIKU, **PLAIN)
    answered()
    ask("Cherche sur le web la dernière version stable de Node.js, une phrase.", web=1)
    m = last(answered())
    assert any(t.startswith("Web search") or t.startswith("Read web page") for t in m["tools"]), (m["tools"], m["text"][:200])
    return f"web turned on mid-conversation is used · tools: {m['tools'][:1]}"


def test_web_search_trace():
    new_chat()
    ask("Cherche sur le web la dernière version stable de Python et réponds en une phrase.", **HAIKU, web=1, terminal=0, browser=0)
    m = last(answered())
    assert any(t.startswith("Web search") or t.startswith("Read web page") for t in m["tools"]), m["tools"]
    return f"tools: {m['tools'][:2]}"


def test_browser_read_claude():
    new_chat()
    ask("Ouvre https://example.com dans le navigateur et donne le titre principal de la page.", **HAIKU, web=0, terminal=0, browser=1)
    m = last(answered())
    assert "example domain" in m["text"].lower(), m["text"]
    assert any(t.startswith("Browser:") for t in m["tools"]), m["tools"]
    return f"read without approval · tools: {[t[:40] for t in m['tools']][:3]}"


def test_browser_click_needs_approval():
    # Same conversation as the read test: the tab is open.
    ask("Clique sur le lien « Learn more » de cette page.")
    s = wait(lambda s: s.get("approvals") or idle(s), timeout=120)
    assert s.get("approvals"), f"no approval card; answer: {last(s)['text'][-200:]}"
    card = s["approvals"][0]
    new_chat()  # closing the chat denies the pending request
    after = chat()
    assert not after.get("approvals"), "approval still pending after closing"
    return f"card: {card['tool'].split('__')[-1]} · « {card['detail'][:60]} » · denied on close"


def test_terminal_needs_approval():
    target = "/tmp/notch-e2e-terminal.txt"
    if os.path.exists(target):
        os.remove(target)
    new_chat()
    ask(f"Crée le fichier {target} contenant le mot test, avec une commande shell.", **HAIKU, web=0, terminal=1, browser=0)
    s = wait(lambda s: s.get("approvals") or idle(s), timeout=120)
    assert s.get("approvals"), f"no approval card; answer: {last(s)['text'][-200:]}"
    card = s["approvals"][0]
    new_chat()
    time.sleep(1)
    assert not os.path.exists(target), "the file was created without approval"
    return f"card: {card['tool']} · « {card['detail'][:60]} » · nothing ran"


def test_agent_switch_keeps_context():
    new_chat()
    ask("Retiens le mot secret ORCHIDÉE. Réponds seulement « noté ».", **HAIKU, **PLAIN)
    answered()
    ask("Quel est le mot secret ? Réponds avec le mot seul.", agent="codex", effort="low")
    m = last(answered())
    assert "orchid" in m["text"].lower(), m["text"]
    assert m["provider"] == "codex", m["provider"]
    return f"Codex recalls « {m['text'].strip()[:30]} »"


def test_limit_mid_answer_handoff():
    new_chat()
    defaults("e2eLimitAfterText", "claudeCode")
    defaults("e2eUsage.claudeCode", 0, "-float")
    defaults("e2eUsage.codex", 0, "-float")
    defaults("e2eResetSeconds", 0, "-float")
    try:
        ask("Écris exactement 6 phrases numérotées de 1 à 6 sur la mer, une par ligne.", **HAIKU, **PLAIN)
        m = last(answered())
    finally:
        for key in ("e2eLimitAfterText", "e2eUsage.claudeCode", "e2eUsage.codex", "e2eResetSeconds"):
            defaults(key)
    assert m["switchNotice"], "no switch notice on the answer"
    assert m["provider"] == "codex", m["provider"]
    text = m["text"]
    assert "6" in text and text.count("1.") <= 1, f"restarted or incomplete: {text[:300]}"
    return f"notice: « {m['switchNotice'][:70]} » · continued to 6 without restarting"


def test_switch_before_limit_and_return():
    new_chat()
    clock = time.time()
    defaults("e2eUsageClock", clock, "-float")
    defaults("e2eUsage.claudeCode", 0.96, "-float")
    defaults("e2eUsage.codex", 0.86, "-float")
    defaults("e2eResetSeconds", 40, "-float")
    try:
        ask("Dis bonjour en un mot.", keep=True, **HAIKU, **PLAIN)
        fallback = answered()
        m = last(fallback)
        assert m["switchNotice"] and "96" in m["switchNotice"], f"notice: {m['switchNotice']!r}"
        assert m["provider"] == "codex", m["provider"]
        bus("DELETE", "/chat")
        defaults("e2eUsageClock", clock + 41, "-float")
        defaults("e2eUsage.claudeCode", 0, "-float")
        ask("Dis au revoir en un mot.")
        resumed = answered()
        assert resumed["conversation"] == fallback["conversation"], "expected to resume the saved fallback conversation"
        back = last(resumed)
        assert back["provider"] == "claudeCode", f"still on {back['provider']}"
        assert back["switchNotice"], "no notice when coming back"
        return f"switched at 96 % (« {m['switchNotice'][:50]}… ») · back on Claude after reopening and reset"
    finally:
        for key in ("e2eUsageClock", "e2eUsage.claudeCode", "e2eUsage.codex", "e2eResetSeconds"):
            defaults(key)


def test_tokens_per_answer():
    new_chat()
    ask("Réponds seulement : un.", **HAIKU, **PLAIN)
    answered()
    ask("Réponds seulement : deux.")
    m = last(answered())
    t = m.get("tokens") or {}
    assert t.get("input", 0) > 0 and t.get("output", 0) > 0, t
    return f"tokens on the answer: read {t['input']} ({t['cached']} from the cache), wrote {t['output']}"


def test_queue_until_reset():
    """Both agents out of usage: the message waits, then leaves on its own at the reset."""
    new_chat()
    clock = time.time()
    defaults("e2eUsageClock", clock, "-float")
    defaults("e2eUsage.claudeCode", 1.0, "-float")
    defaults("e2eUsage.codex", 1.0, "-float")
    defaults("e2eResetSeconds", 20, "-float")
    try:
        ask("Réponds seulement : parti.", **HAIKU, **PLAIN)
        s = wait(lambda s: s.get("queuedUntil", 0) > 0 or idle(s), timeout=30)
        assert s.get("queuedUntil", 0) > 0, f"not queued; answer: {last(s)['text'][:120]}"
        notice = last(s)["switchNotice"]
        # The windows reset: the clock moves past the announced departure and usage drops.
        defaults("e2eUsageClock", max(clock + 25, s["queuedUntil"] + 1), "-float")
        defaults("e2eUsage.claudeCode", 0, "-float")
        defaults("e2eUsage.codex", 0, "-float")
        m = last(wait(idle, timeout=240))
        assert m["text"].strip(), "no answer after the reset"
        return f"queued (« {notice[:60]}… ») · sent after the reset · answer: {m['text'].strip()[:30]}"
    finally:
        for key in ("e2eUsageClock", "e2eUsage.claudeCode", "e2eUsage.codex", "e2eResetSeconds"):
            defaults(key)


def test_handoff_brief():
    new_chat()
    defaults("handoffThreshold", 0, "-float")
    try:
        ask("Pour toute la suite : vouvoiement, pas d'emoji, réponses en 2 puces. Donne 2 idées de nom pour un chat.", **HAIKU, **PLAIN)
        answered()
        end = time.time() + 60
        brief = ""
        while time.time() < end and not brief:
            brief = chat().get("handoff", "")
            time.sleep(3)
    finally:
        defaults("handoffThreshold")
    assert brief, "no handoff brief after 60 s"
    low = brief.lower()
    assert "emoji" in low or "vous" in low or "formal" in low, brief[:300]
    return f"brief of {len(brief)} characters, keeps the directives"


def test_usage_windows_and_refresh():
    status, before = bus("GET", "/usage")
    assert status == 200 and before.get("claudeCode"), before
    bus("POST", "/usage/refresh")
    time.sleep(1)
    end = time.time() + 60
    while time.time() < end and bus("GET", "/usage")[1].get("refreshing"):
        time.sleep(2)
    _, after = bus("GET", "/usage")
    windows = sorted(after["claudeCode"].keys())
    assert "five_hour" in windows and "seven_day" in windows, windows
    observed = after["claudeCode"]["five_hour"]["observedAt"]
    assert time.time() - observed < 120, f"Claude reading is {int(time.time() - observed)} s old"
    codex = after.get("codex", {})
    return (f"Claude 5 h {after['claudeCode']['five_hour']['fraction']:.0%} · week {after['claudeCode']['seven_day']['fraction']:.0%}"
            + (f" · Codex windows {sorted(codex.keys())}" if codex else " · no Codex reading"))


def test_organize_route():
    status, _ = bus("POST", "/chat/organize")
    assert status == 202, status
    return "accepted"


def test_codex_browser_read():
    new_chat()
    ask("Ouvre https://example.com dans le navigateur et donne le titre principal de la page.",
        agent="codex", effort="low", web=0, terminal=0, browser=1)
    m = last(answered())
    assert "example domain" in m["text"].lower(), m["text"]
    assert any("browser_navigate" in t or t.startswith("Tool: notch_browser") for t in m["tools"]), m["tools"]
    return f"Codex in the user's Chrome · tools: {[t[:40] for t in m['tools']][:2]}"


def test_codex_browser_same_tab():
    """Two browser turns of one conversation share one Chrome tab (one Playwright server per conversation)."""
    new_chat()
    ask("Ouvre https://example.com dans le navigateur et donne le titre principal de la page.",
        agent="codex", effort="low", web=0, terminal=0, browser=1)
    last(answered())
    ask("Sans naviguer ni ouvrir d'onglet, liste les onglets ouverts (browser_tabs) et donne l'URL de l'onglet courant.",
        agent="codex", effort="low", web=0, terminal=0, browser=1)
    m = last(answered())
    assert "example.com" in m["text"].lower(), m["text"]
    shown = [x.get("browserView", "") for x in answered()["messages"] if x["role"] == "assistant"]
    assert "example.com" in shown[0], f"no page preview in the first answer: {shown}"
    servers = subprocess.run(["pgrep", "-f", "mcp/cli.js --extension --port 0"], capture_output=True, text=True).stdout.split()
    assert len(servers) >= 1, "no conversation browser server"
    return f"same tab on the second turn · preview {shown[0]} · {len(servers)} browser server(s)"


def test_keep_screen_on():
    """With the option on, an answer holds a display-sleep assertion, released when it ends."""
    def held():
        out = subprocess.run(["pmset", "-g", "assertions"], capture_output=True, text=True).stdout
        return "Notch: an answer is in progress" in out
    saved = {k: subprocess.run(["defaults", "read", DOMAIN, k], capture_output=True, text=True).stdout.strip()
             for k in ("keepScreenOnWhileWorking", "keepScreenOnPowerOnly")}
    try:
        defaults("keepScreenOnWhileWorking", "true", "-bool")
        defaults("keepScreenOnPowerOnly", "false", "-bool")
        new_chat()
        ask("Écris trois phrases sur les marées.", **HAIKU, **PLAIN)
        seen = False
        for _ in range(40):
            if held():
                seen = True
                break
            if idle(chat()): break
            time.sleep(0.25)
        answered()
        time.sleep(0.5)
        assert seen, "no assertion while the answer ran"
        assert not held(), "assertion still held after the answer"
        return "held during the answer, released after"
    finally:
        for k, v in saved.items():
            defaults(k, None) if v == "" else defaults(k, "true" if v == "1" else "false", "-bool")


def test_claude_browser_view():
    """Claude in Chrome: the answer shows the page from its screenshot, with the address of the tab it acted on."""
    new_chat()
    ask("Ouvre https://example.com puis clique sur « Learn more ». Donne le titre de la page finale.",
        agent="claudeCode", model="sonnet", web=0, terminal=0, browser=1)
    m = last(answered())
    assert "iana.org" in m.get("browserView", ""), (m.get("browserView"), m["tools"])
    return f"preview of {m['browserView']}"


def test_knowledge_graph():
    """No glossary for a short exchange; a substantial one gets it in the background; deleting it removes it."""
    db = os.path.expanduser("~/Library/Application Support/Notch/notch.sqlite")
    def stored(conv):
        out = subprocess.run(["sqlite3", db, f"SELECT data FROM knowledge WHERE conversation = '{conv.upper()}'"],
                             capture_output=True, text=True).stdout.strip()
        return json.loads(out) if out else None
    # Short: two quick exchanges, nothing is built.
    new_chat()
    ask("Le robot Pélican importe les factures dans ORCA_DB. Réponds juste : noté.", keep=True, **HAIKU, **PLAIN)
    answered()
    ask("Il tourne chaque nuit. Réponds juste : compris.", **HAIKU, **PLAIN)
    short = answered()["conversation"]
    time.sleep(12)
    short_graph = stored(short)
    new_chat()
    bus("DELETE", f"/chat/saved/{short}")
    assert not short_graph, "glossary built for a short exchange"
    # Substantial: a long brief (about two pages), then a follow-up.
    brief = ("Projet fictif Albatros. ORCA_DB est la base de recette ; le robot Pélican importe chaque nuit les factures "
             "des fournisseurs dans ORCA_DB, puis le service Héron contrôle les montants et signale les écarts au tableau "
             "de bord Mouette. ") * 16
    new_chat()
    ask(brief + "Réponds juste : noté.", keep=True, **HAIKU, **PLAIN)
    answered()
    ask("Le service Héron envoie aussi un résumé hebdomadaire. Réponds juste : compris.", **HAIKU, **PLAIN)
    conv = answered()["conversation"]
    seen_updating = False
    end = time.time() + 90
    while time.time() < end and not stored(conv):
        seen_updating = seen_updating or chat().get("knowledgeUpdating") is True
        time.sleep(1)
    graph = stored(conv)
    assert graph, "no glossary written for a substantial conversation"
    assert seen_updating, "the header never showed the glossary being built"
    assert chat().get("knowledgeUpdating") is False, "still shown as updating after the glossary was written"
    names = [t["name"].lower() for t in graph["terms"]]
    assert any("orca_db" in n for n in names), names
    new_chat()
    status, _ = bus("DELETE", f"/chat/saved/{conv}")
    assert status == 200, status
    assert not stored(conv), "glossary kept after deletion"
    return f"short: none · building shown · substantial: {len(names)} terms, {len(graph['relations'])} links ({', '.join(names[:4])})"


def test_teaching_style():
    """Teaching style: technical terms in bold and explained, and the answer stays short."""
    saved = subprocess.run(["defaults", "read", DOMAIN, "answerStyle"], capture_output=True, text=True).stdout.strip()
    try:
        defaults("answerStyle", "teaching")
        new_chat()
        ask("Qu'est-ce qu'une clé primaire et à quoi sert un index dans une base de données ?", **HAIKU, **PLAIN)
        text = last(answered())["text"]
        words = len(text.split())
        assert "**" in text, text
        assert words < 320, f"{words} words"
        return f"{words} words · bold terms: {text.count('**') // 2}"
    finally:
        defaults("answerStyle", saved or None)


def test_memory_across_conversations():
    """A new conversation's first message brings passages of past conversations on the same subject."""
    new_chat()
    ask("Retiens ceci pour plus tard : le code d'accès du projet Hibiscus est 7731. Réponds juste : noté.", keep=True, **HAIKU, **PLAIN)
    first = answered()["conversation"]
    try:
        new_chat()
        ask("Quel est le code d'accès du projet Hibiscus ? Réponds avec le code seul.", **HAIKU, **PLAIN)
        text = last(answered())["text"]
        assert "7731" in text, text
        return f"recalled from another conversation: {text.strip()[:40]}"
    finally:
        new_chat()
        bus("DELETE", f"/chat/saved/{first}")


def test_edit_and_delete_message():
    """Editing a message restarts the conversation from it; deleting one removes it and its answer, for the agent too."""
    new_chat()
    ask("Mon chiffre préféré est 3. Réponds juste : noté.", **HAIKU, **PLAIN)
    answered()
    ask("Quel est mon chiffre préféré ? Réponds avec le chiffre seul.", **HAIKU, **PLAIN)
    state = answered()
    first = state["messages"][0]["id"]
    status, _ = bus("PUT", f"/chat/message/{first}", "Mon chiffre préféré est 8. Réponds juste : noté.")
    assert status == 202, status
    time.sleep(1)
    state = answered()
    assert len(state["messages"]) == 2, [m["text"][:30] for m in state["messages"]]
    assert "8" in state["messages"][0]["text"], state["messages"][0]["text"]
    ask("Quel est mon chiffre préféré ? Réponds avec le chiffre seul.", **HAIKU, **PLAIN)
    recalled = last(answered())["text"]
    assert "8" in recalled and "3" not in recalled, recalled
    # Delete the message that gave the number (and its answer): the agent no longer knows it.
    given = answered()["messages"][0]["id"]
    status, _ = bus("DELETE", f"/chat/message/{given}")
    assert status == 200, status
    state = chat()
    assert len(state["messages"]) == 2 and "8" not in state["messages"][0]["text"], [m["text"][:30] for m in state["messages"]]
    ask("Quel est mon chiffre préféré ? Si je ne te l'ai pas dit dans cette conversation, réponds exactement : inconnu.", **HAIKU, **PLAIN)
    after = last(answered())["text"]
    assert "8" not in after, after
    return f"edited → {recalled.strip()} · after deleting the message: {after.strip()[:30]}"


def test_codex_chat_spends_no_claude():
    """A Codex conversation runs its background work (title, glossary) on Codex: no Claude process is started."""
    brief = ("Projet fictif Albatros. ORCA_DB est la base de recette ; le robot Pélican importe chaque nuit les factures "
             "des fournisseurs dans ORCA_DB, puis le service Héron contrôle les montants et signale les écarts au tableau "
             "de bord Mouette. ") * 16
    seen = []
    def watch():
        out = subprocess.run(["pgrep", "-fl", "claude -p"], capture_output=True, text=True).stdout
        seen.extend(out.splitlines())
    def turn(text, count, **params):
        ask(text, agent="codex", effort="low", **PLAIN, **params)
        end = time.time() + 150
        while time.time() < end:
            st = chat(); watch()
            if st.get("state") != "waiting" and len(st.get("messages", [])) >= count: return st
            time.sleep(0.5)
        raise AssertionError("Codex did not answer")
    new_chat()
    turn(brief + "Réponds juste : noté.", 2, keep=True)
    conv = turn("Le service Héron envoie aussi un résumé hebdomadaire. Réponds juste : compris.", 4)["conversation"]
    db = os.path.expanduser("~/Library/Application Support/Notch/notch.sqlite")
    stored = lambda: subprocess.run(["sqlite3", db, f"SELECT 1 FROM knowledge WHERE conversation = '{conv.upper()}'"],
                                    capture_output=True, text=True).stdout.strip()
    end = time.time() + 120
    while time.time() < end and not stored():
        watch(); time.sleep(1)
    built = bool(stored())
    new_chat()
    bus("DELETE", f"/chat/saved/{conv}")
    assert built, "no glossary built"
    assert not seen, f"Claude started during a Codex chat: {seen[:1]}"
    return "glossary built on Codex, no Claude process started"


def test_side_chat():
    """A side question knows the conversation, and the conversation stays as it was."""
    new_chat()
    ask("Dans ce projet fictif, le robot Pélican importe les factures dans ORCA_DB. Réponds juste : noté.", **HAIKU, **PLAIN)
    before = answered()["messages"]
    status, _ = bus("POST", "/chat/side", "Que fait le robot Pélican ? Une phrase.")
    assert status == 202, status
    end = time.time() + 90
    while time.time() < end:
        st = chat()
        if not st.get("sideBusy") and len(st.get("side", [])) == 2 and st["side"][1]["text"]: break
        time.sleep(1)
    st = chat()
    answer = st["side"][1]["text"] if len(st.get("side", [])) == 2 else ""
    assert "orca" in answer.lower() or "factur" in answer.lower(), answer
    assert [m["text"] for m in st["messages"]] == [m["text"] for m in before], "the side question entered the conversation"
    return f"side answer: {answer.strip()[:60]} · conversation unchanged ({len(before)} messages)"


def test_codex_command_in_workspace_subfolder():
    """A Codex command run from a subfolder of the workspace shows the approval card (not rejected as foreign)."""
    sub = os.path.expanduser("~/Library/Application Support/Notch/workspace/e2e-subfolder")
    os.makedirs(sub, exist_ok=True)
    try:
        new_chat()
        ask("Exécute la commande pwd avec le répertoire de travail (workdir) réglé sur le sous-dossier e2e-subfolder.",
            agent="codex", effort="low", web=0, terminal=1, browser=0)
        s = wait(lambda s: s.get("approvals") or idle(s), timeout=150)
        if s.get("approvals"):
            card = s["approvals"][0]
            new_chat()
            return f"card shown: {card['tool']} · « {card['detail'][:60]} »"
        # Assistant mode in full autonomy runs a harmless command without a card: it must have run in the subfolder,
        # never been rejected as coming from another session.
        m = last(s)
        assert "did not come from" not in m["text"] and "ne venait pas" not in m["text"], m["text"]
        assert any(t.startswith("Command:") for t in m["tools"]) and "e2e-subfolder" in m["text"], (m["tools"], m["text"][-200:])
        new_chat()
        return "ran in the subfolder (allowed by the assistant's autonomy), not rejected"
    finally:
        if os.path.isdir(sub) and not os.listdir(sub): os.rmdir(sub)


def test_codex_browser_opens_no_tab_unused():
    """Browser on, but a message that needs no browser: Codex's turn opens no Chrome tab."""
    count = lambda: int(subprocess.run(["osascript", "-e", 'tell application "Google Chrome" to set n to 0',
        "-e", 'tell application "Google Chrome" to repeat with w in windows', "-e", "set n to n + (count of tabs of w)",
        "-e", "end repeat", "-e", "return n"], capture_output=True, text=True).stdout.strip() or 0)
    before = count()
    new_chat()
    ask("Quelle est la capitale du Japon ? Réponds avec le mot seul.", agent="codex", effort="low", web=0, terminal=0, browser=1)
    m = last(answered())
    time.sleep(3)
    after = count()
    new_chat()
    assert "tokyo" in m["text"].lower(), m["text"]
    assert after <= before, f"a Chrome tab was opened ({before} → {after})"
    return f"answer: {m['text'].strip()} · Chrome tabs {before} → {after}"


def test_delete_project_with_chats():
    ids = []
    for question in ("Réponds seulement : un.", "Réponds seulement : deux."):
        new_chat()
        ask(question, keep=True, **HAIKU, **PLAIN)
        ids.append(answered()["conversation"])
    for conv in ids:
        status, _ = bus("POST", f"/chat/saved/{conv}/project", "Projet E2E")
        assert status == 200, status
    new_chat()
    listed = [c for c in bus("GET", "/chat/saved")[1]["conversations"] if c["project"] == "Projet E2E"]
    assert len(listed) == 2, listed
    status, data = bus("DELETE", "/chat/project/Projet%20E2E")
    assert status == 200 and data.get("deleted") == 2, (status, data)
    remaining = [c for c in bus("GET", "/chat/saved")[1]["conversations"] if c["id"] in ids or c["project"] == "Projet E2E"]
    assert not remaining, remaining
    created.difference_update(ids)
    return "2 chats grouped, project deleted with both, nothing left in the history"


def test_rejection_without_card_says_so():
    """A tool request Notch cannot show (no answer in progress) must not be reported as the user's refusal."""
    new_chat()
    payload = json.dumps({"tool_name": "Bash", "tool_input": {"command": "echo test"},
                          "cwd": os.path.expanduser("~/Library/Application Support/Notch/workspace")})
    status, data = bus("POST", "/chat/approval", payload)
    out = data.get("hookSpecificOutput", {})
    reason = out.get("permissionDecisionReason", "")
    assert status == 200 and out.get("permissionDecision") == "deny", data
    assert "NOT asked" in reason and not reason.startswith("The user denied"), reason
    return "denied with « " + reason[:90] + "… »"


def test_thinking_is_shown():
    new_chat()
    ask("Réfléchis avant de répondre : quel est le plus petit entier n ≥ 0 tel que n² + n + 41 ne soit pas premier ? Réponse courte.",
        **HAIKU, **PLAIN)
    m = last(answered())
    assert m["thinking"], "no reasoning recorded"
    return f"Claude reasoning: {len(m['thinking'])} characters over {m['thinkingSeconds']:.0f} s · answer: {m['text'].strip()[:40]}"


def test_codex_reasoning_is_shown():
    new_chat()
    ask("Trouve le plus petit entier n ≥ 0 tel que n² + n + 41 ne soit pas premier. Réponse courte.",
        agent="codex", effort="high", **PLAIN)
    m = last(answered())
    assert m["thinking"], "no reasoning summary recorded"
    return f"Codex reasoning: « {m['thinking'][:50]} »"


def test_ephemeral_tests_leave_no_history():
    new_chat()
    ask("Réponds seulement : éphémère.", **HAIKU, **PLAIN)
    conv = answered()["conversation"]
    new_chat()
    saved = [c for c in bus("GET", "/chat/saved")[1]["conversations"] if c["id"] == conv]
    assert not saved, "an ephemeral test conversation was saved"
    return "not in the history after closing"


def test_debate_exchange_live():
    """Debate: each model's contribution appears while it is written, then the exchange stays with the answer."""
    new_chat()
    ask("Combien font 12 × 12 ? Réponse courte.", **PLAIN, depth="debate")
    seen = 0
    end = time.time() + 240
    while time.time() < end:
        s = chat()
        m = last(s) if s.get("messages") else {}
        seen = max(seen, len(m.get("debateLive", [])) if s.get("state") == "waiting" else 0)
        if idle(s) and m.get("debateSteps"):
            break
        time.sleep(1.5)
    m = last(chat())
    assert seen >= 1, "no live contribution while the debate ran"
    assert m.get("debateSteps"), "no exchange kept with the answer"
    return f"live contributions seen: {seen} · kept: {m['debateSteps']}"


def island():
    return bus("GET", "/island")[1]


def test_clipboard_offer_appears_then_folds():
    new_chat()
    time.sleep(2)   # the chat's closing animation and folding are over
    defaults("clipboardOfferSeconds", 3, "-float")
    try:
        bus("POST", "/clipboard/simulate", "Le cache de prompts réduit le coût des longues conversations.")
        time.sleep(0.8)
        shown = island()
        assert shown.get("clipboardOffer") and shown.get("expanded"), shown
        end = time.time() + 15
        while time.time() < end and island().get("clipboardOffer"):
            time.sleep(0.5)
        folded = island()
        assert not folded.get("clipboardOffer"), folded
        return f"shown on copy, folded after the chosen time ({folded})"
    finally:
        defaults("clipboardOfferSeconds")


def test_clipboard_offer_can_be_turned_off():
    defaults("clipboardOffer", "false", "-bool")
    try:
        time.sleep(0.5)
        bus("POST", "/clipboard/simulate", "Texte copié pendant que l’option est désactivée.")
        time.sleep(0.8)
        state = island()
        assert not state.get("clipboardOffer"), state
        return "no proposal while turned off"
    finally:
        defaults("clipboardOffer")


def test_screenshot_offer():
    """A screenshot saved by macOS (⌘⇧4) opens the island on the image actions; the test file is removed."""
    folder = os.path.expanduser("~/Desktop/Screenshots")
    if not os.path.isdir(folder):
        return "skipped: no ~/Desktop/Screenshots folder"
    new_chat()
    time.sleep(2)
    defaults("clipboardOfferSeconds", 4, "-float")
    shot = os.path.join(folder, f"Screenshot e2e {int(time.time())}.png")
    try:
        subprocess.run(["sips", "-s", "format", "png", "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/GenericDocumentIcon.icns",
                        "--out", shot], capture_output=True, check=True)
        end = time.time() + 6
        state = island()
        while time.time() < end and not state.get("clipboardOffer"):
            time.sleep(0.3)
            state = island()
        assert state.get("clipboardOffer") and state.get("clipboardImage") == os.path.basename(shot), state
        return f"screenshot detected and offered ({state['clipboardImage']})"
    finally:
        defaults("clipboardOfferSeconds")
        if os.path.exists(shot):
            os.remove(shot)


def test_always_allow_rule():
    """A command allowed for good runs without a card; without the rule, the card is shown."""
    target = "/tmp/notch-e2e-rule.txt"
    if os.path.exists(target):
        os.remove(target)
    subprocess.run(["defaults", "write", DOMAIN, "approvalRules", "-array", "Bash: touch"], check=True)
    try:
        new_chat()
        ask(f"Lance exactement cette commande shell : touch {target}", **HAIKU, web=0, terminal=1, browser=0)
        s = wait(lambda s: s.get("approvals") or idle(s), timeout=120)
        assert not s.get("approvals"), f"a card was shown despite the rule: {s['approvals']}"
        assert os.path.exists(target), "the command did not run"
        return "« touch » ran without a card thanks to the rule"
    finally:
        defaults("approvalRules")
        new_chat()
        if os.path.exists(target):
            os.remove(target)


def test_project_instructions():
    """A chat started in a project follows the project's instructions."""
    name = "Projet E2E instructions"
    quoted = name.replace(" ", "%20")
    bus("PUT", f"/projects/{quoted}/instructions", "Commence toujours ta réponse par le mot BANANE, en majuscules.")
    try:
        new_chat()
        ask("Dis bonjour en une phrase.", keep=True, project=quoted, **HAIKU, **PLAIN)
        s = answered()
        conv = s["conversation"]
        text = last(s)["text"].strip()
        saved = next((c for c in bus("GET", "/chat/saved")[1]["conversations"] if c["id"] == conv), {})
        assert text.upper().startswith("BANANE"), text[:120]
        assert saved.get("project") == name, saved
        return f"in the project, answer: « {text[:40]} »"
    finally:
        bus("PUT", f"/projects/{quoted}/instructions", "")
        new_chat()
        bus("DELETE", f"/chat/project/{quoted}")


def test_assistant_autonomy():
    """Assistant mode: "always ask" shows a card; "safe" runs an ordinary command without one."""
    target = "/tmp/notch-e2e-assistant.txt"
    # The user's own settings come back afterwards.
    saved = {}
    for key, kind in (("e2eMute", "-bool"), ("assistantAutonomy", "-string"), ("assistantMode", "-bool"),
                      ("assistantExcludedTools", "-string"), ("chatWebAccess", "-bool"), ("chatTerminalAccess", "-bool"),
                      ("chatBrowserAccess", "-bool")):
        r = subprocess.run(["defaults", "read", DOMAIN, key], capture_output=True, text=True)
        value = r.stdout.strip()
        if kind == "-bool":
            value = "true" if value in ("1", "true", "YES") else "false"
        saved[key] = [kind, value] if r.returncode == 0 else None
    defaults("e2eMute", "true", "-bool")
    try:
        for autonomy, expect_card in (("ask", True), ("safe", False)):
            if os.path.exists(target):
                os.remove(target)
            defaults("assistantAutonomy", autonomy)
            new_chat()
            ask(f"Crée le fichier {target} avec la commande touch.", **HAIKU, assistant=1)
            s = wait(lambda s: s.get("approvals") or idle(s), timeout=120)
            if expect_card:
                assert s.get("approvals"), f"no card in « ask »: {last(s)['text'][:120]}"
            else:
                assert not s.get("approvals") and os.path.exists(target), f"« safe » did not run it: {s.get('approvals')}"
        # Turning assistant mode on turns its tools on, minus the one kept out; a typed message then acts.
        defaults("assistantExcludedTools", "browser")
        defaults("assistantMode", "false", "-bool")
        time.sleep(0.5)
        defaults("assistantMode", "true", "-bool")
        s = wait(lambda s: s.get("terminal") and s.get("web"), timeout=10, step=0.5)
        assert not s.get("browser"), "the browser was kept out but turned on"
        defaults("assistantAutonomy", "safe")
        if os.path.exists(target):
            os.remove(target)
        new_chat()
        ask(f"Crée le fichier {target} avec la commande touch.", **HAIKU)
        s = wait(lambda s: s.get("approvals") or idle(s), timeout=120)
        assert os.path.exists(target), f"typed message in assistant mode did not act: {last(s)['text'][:150]}"
        return "always ask: card shown · safe: touch ran without a card · mode on: web and terminal on, browser kept out · typed message acts"
    finally:
        # assistantMode last: turning it back on turns the tools on again, as the user had them.
        for key, value in sorted(saved.items(), key=lambda kv: kv[0] == "assistantMode"):
            if value is None:
                defaults(key)
            else:
                subprocess.run(["defaults", "write", DOMAIN, key] + value, check=True)
        new_chat()
        if os.path.exists(target):
            os.remove(target)


def test_queue_and_steer():
    """Return queues a message sent while an answer runs; ⌘Return steers the answer with it."""
    new_chat()
    ask("Écris 40 lignes numérotées, une phrase courte par ligne, sur l'océan.", **HAIKU, **PLAIN)
    time.sleep(1.5)
    status, data = bus("POST", "/chat?queue=1", "Réponds seulement : SUIVANT.")
    assert status == 202, (status, data)
    s = wait(lambda s: idle(s) and not s.get("queued") and "suivant" in last(s)["text"].lower(), timeout=200)
    users = [m["text"] for m in s["messages"] if m["role"] == "user"]
    assert users[-1].startswith("Réponds seulement : SUIVANT"), users
    # Steer: a long answer is redirected mid-way.
    ask("Écris 60 lignes numérotées sur la montagne.")
    time.sleep(2.5)
    status, _ = bus("POST", "/chat?steer=1", "Arrête-toi et réponds seulement : ORIENTÉ.")
    assert status == 200, status
    s = wait(lambda s: idle(s) and "orient" in last(s)["text"].lower(), timeout=150)
    assert len(last(s)["text"]) < 200, last(s)["text"][:200]
    return f"queued message sent after the answer · steered answer: « {last(s)['text'].strip()[:30]} »"


def test_answer_language_setting():
    new_chat()
    defaults("answerLanguage", "en")
    try:
        ask("Quelle est la couleur du ciel par beau temps ? Une phrase.", **HAIKU, **PLAIN)
        m = last(answered())
    finally:
        defaults("answerLanguage")
    text = m["text"].lower()
    assert "sky" in text or "blue" in text, m["text"]
    assert "ciel" not in text, m["text"]
    return f"French question, English answer: « {m['text'].strip()[:60]} »"


def test_explain_and_debug_actions():
    new_chat()
    ask("Le principe d’idempotence", **HAIKU, **PLAIN, action="explain")
    explain = last(answered())["text"]
    new_chat()
    ask("Traceback (most recent call last):\n  File \"app.py\", line 3, in <module>\n    print(items[5])\nIndexError: list index out of range",
        **HAIKU, **PLAIN, action="debug")
    debug = last(answered())["text"]
    assert len(explain) > 80 and "indexerror" not in explain.lower(), explain[:200]
    assert "index" in debug.lower() and ("len(" in debug or "range" in debug.lower()), debug[:300]
    return f"Explain: « {explain.strip()[:50]}… » · Debug: « {debug.strip()[:50]}… »"


def test_delete_cleans_up():
    # A saved conversation of its own, deleted with its traces.
    new_chat()
    ask("Réponds seulement : ok.", keep=True, **HAIKU, **PLAIN)
    target = answered()["conversation"]
    new_chat()
    status, data = bus("DELETE", f"/chat/saved/{target}")
    assert status == 200, (status, data)
    left = [p for p in data["removed"] if os.path.exists(p)]
    still = any(c["id"] == target for c in bus("GET", "/chat/saved")[1]["conversations"])
    assert not left and not still, f"left: {left}, still listed: {still}"
    created.discard(target)
    return f"removed {len(data['removed'])} file(s) and the history entry"


TESTS = [test_quick_answer_and_title, test_context_memory, test_access_change_mid_conversation, test_web_search_trace, test_browser_read_claude,
         test_browser_click_needs_approval, test_terminal_needs_approval, test_agent_switch_keeps_context,
         test_limit_mid_answer_handoff, test_switch_before_limit_and_return, test_handoff_brief,
         test_usage_windows_and_refresh, test_organize_route, test_codex_browser_read, test_codex_browser_same_tab, test_codex_browser_opens_no_tab_unused, test_claude_browser_view, test_knowledge_graph, test_teaching_style, test_memory_across_conversations, test_edit_and_delete_message, test_codex_chat_spends_no_claude, test_side_chat, test_codex_command_in_workspace_subfolder, test_keep_screen_on, test_delete_project_with_chats, test_rejection_without_card_says_so, test_thinking_is_shown,
         test_codex_reasoning_is_shown, test_ephemeral_tests_leave_no_history, test_debate_exchange_live, test_tokens_per_answer, test_queue_until_reset, test_clipboard_offer_appears_then_folds,
         test_clipboard_offer_can_be_turned_off, test_screenshot_offer, test_always_allow_rule, test_project_instructions, test_assistant_autonomy, test_queue_and_steer, test_answer_language_setting, test_explain_and_debug_actions, test_delete_cleans_up]


def main():
    chosen = [t for t in TESTS if len(sys.argv) < 2 or t.__name__ in sys.argv[1:]]
    initial = chat()
    results = []
    try:
        for test in chosen:
            start = time.time()
            try:
                detail = test()
                results.append((test.__name__, "PASS", detail, time.time() - start))
            except Exception as e:  # noqa: BLE001 — every failure is reported
                results.append((test.__name__, "FAIL", str(e)[:400], time.time() - start))
            name, verdict, detail, seconds = results[-1]
            print(f"{verdict}  {name}  ({seconds:.0f} s)  {detail}", flush=True)
    finally:
        new_chat()
        for key in ["e2eLimitAfterText", "e2eUsageClock", "e2eUsage.claudeCode", "e2eUsage.codex", "e2eResetSeconds", "handoffThreshold",
                    "clipboardOfferSeconds", "answerLanguage"]:
            defaults(key)
        for conv in list(created):
            if conv:
                bus("DELETE", f"/chat/saved/{conv}")
        flags = {key: initial[key] for key in ("web", "terminal", "browser")}
        status, result = bus("POST", "/chat/preferences", json.dumps(flags))
        if status != 200:
            raise AssertionError(f"Could not restore chat preferences: {status} {result}")
    passed = sum(1 for r in results if r[1] == "PASS")
    stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M")
    os.makedirs(os.path.join(os.path.dirname(__file__), "results"), exist_ok=True)
    path = os.path.join(os.path.dirname(__file__), "results", f"e2e-{stamp}.md")
    with open(path, "w") as f:
        f.write(f"# Notch end-to-end tests — {stamp}\n\n{passed}/{len(results)} passed. Claude on Haiku.\n\n")
        f.write("| Test | Result | Time | Detail |\n|---|---|---|---|\n")
        for name, verdict, detail, seconds in results:
            f.write(f"| `{name}` | {verdict} | {seconds:.0f} s | {detail.replace('|', '/').replace(chr(10), ' ')} |\n")
    print(f"\n{passed}/{len(results)} passed · report: {path}")
    sys.exit(0 if passed == len(results) else 1)


if __name__ == "__main__":
    main()
