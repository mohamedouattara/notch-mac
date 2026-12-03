"""Token use of Notch's calls, before and after the lean options (same questions, fictional data).
Run from anywhere: python3 tools/bench/tokens.py (uses your Claude Code and Codex subscriptions: a few small calls)."""
import json, subprocess, os
W = os.path.expanduser("~/Library/Application Support/Notch/workspace")
SYS = "You are a chat assistant built into the Mac's notch. Answer in the user's language. Be brief and directly useful."
OLD_DENY = "Bash Edit Write Read Glob Grep WebFetch WebSearch NotebookEdit Task Agent"
LEAN = ["--strict-mcp-config", "--mcp-config", '{"mcpServers":{}}']
def claude(prompt, model, extra):
    cmd = ["claude", "-p", "--output-format", "json", "--no-session-persistence", "--settings", '{"disableAllHooks":true}',
           "--model", model, "--system-prompt", SYS] + extra
    out = subprocess.run(cmd, input=prompt, capture_output=True, text=True, cwd=W, timeout=240).stdout
    u = json.loads(out).get("usage", {})
    return {"input": u.get("input_tokens", 0) + u.get("cache_creation_input_tokens", 0) + u.get("cache_read_input_tokens", 0),
            "output": u.get("output_tokens", 0)}
def codex(prompt, model):
    cmd = ["codex", "exec", "--json", "--skip-git-repo-check", "--ephemeral", "-c", "notify=[]", "-c", 'model_reasoning_effort="low"',
           "-c", 'web_search="disabled"', "-c", 'plugins."plan@openai-bundled".enabled=false'] + (["-m", model] if model else []) + ["-"]
    out = subprocess.run(cmd, input=prompt, capture_output=True, text=True, cwd=W, timeout=240).stdout
    for l in out.splitlines():
        try: e = json.loads(l)
        except: continue
        if e.get("type") == "turn.completed":
            u = e["usage"]; return {"input": u["input_tokens"], "output": u["output_tokens"] + u.get("reasoning_output_tokens", 0)}
GLOSS = "Build a glossary of the domain terms of this conversation. Answer with JSON only: {\"terms\":[{\"name\":\"…\",\"definition\":\"…\"}]}\n<conversation>\nUser: Le robot Pélican importe les factures dans ORCA_DB chaque nuit; le service Héron contrôle les montants.\nAssistant: Noté.\n</conversation>"
rows = []
def add(name, before, after):
    rows.append({"scenario": name, "before": before, "after": after})
    print(name, before, after, flush=True)
add("Claude background call (Haiku): glossary",
    claude(GLOSS, "haiku", ["--disallowedTools", OLD_DENY]),
    claude(GLOSS, "haiku", LEAN + ["--tools", ""]))
add("Claude chat turn, no tools (Sonnet)",
    claude("Explique en deux phrases ce qu'est un index de base de données.", "sonnet", ["--disallowedTools", OLD_DENY]),
    claude("Explique en deux phrases ce qu'est un index de base de données.", "sonnet", LEAN + ["--tools", ""]))
add("Claude chat turn with web (Sonnet)",
    claude("Search the web: what is the latest stable Python version? One line.", "sonnet", ["--allowedTools", "WebSearch WebFetch ToolSearch", "--disallowedTools", "Bash Edit Write Read Glob Grep NotebookEdit Task Agent"]),
    claude("Search the web: what is the latest stable Python version? One line.", "sonnet", LEAN + ["--tools", "WebSearch,WebFetch", "--allowedTools", "WebSearch WebFetch"]))
add("Codex background call: glossary (default model → Luna)", codex(GLOSS, ""), codex(GLOSS, "gpt-6-luna"))
json.dump(rows, open("tokens-result.json", "w"), ensure_ascii=False, indent=1)
