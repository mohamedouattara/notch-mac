#!/usr/bin/env python3
"""Puts Notch's status line relay in front of the user's Claude Code status line (kept and still shown).

Usage: configure-claude-statusline.py <settings.json> <relay path> <file for the previous command>
Idempotent; a backup of settings.json is written before any change.
"""
import json, shutil, sys, time

settings_path, relay, previous_path = sys.argv[1:4]
try:
    with open(settings_path) as f:
        settings = json.load(f)
except FileNotFoundError:
    settings = {}

command = '"%s"' % relay
current = settings.get("statusLine") or {}
if current.get("command") == command:
    sys.exit(0)
if current.get("type") == "command" and current.get("command"):
    with open(previous_path, "w") as f:
        f.write(current["command"])
if settings:
    shutil.copy2(settings_path, settings_path + time.strftime(".bak-%Y%m%d-%H%M%S"))
settings["statusLine"] = {**current, "type": "command", "command": command}
with open(settings_path, "w") as f:
    json.dump(settings, f, indent=2, ensure_ascii=False)
    f.write("\n")
print("Claude Code status line now reports usage to Notch (previous one kept).")
