#!/usr/bin/env python3
"""Register Notch observers without replacing the user's existing Codex hooks."""
import json
import os
from pathlib import Path
import shlex
import sys
import tempfile


def configure(path: Path, command: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    config = json.loads(path.read_text()) if path.exists() else {}
    hooks = config.setdefault("hooks", {})
    changed = False
    for event in ["PermissionRequest", "PostToolUse", "Stop", "UserPromptSubmit", "SessionEnd", "Interrupt"]:
        groups = hooks.setdefault(event, [])
        if any(hook.get("command") == command for group in groups for hook in group.get("hooks", [])):
            continue
        groups.append({"hooks": [{"type": "command", "command": command, "timeout": 2}]})
        changed = True
    if not changed:
        return
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as file:
        temporary = Path(file.name)
        try:
            json.dump(config, file, indent=2, ensure_ascii=False)
            file.write("\n")
            file.flush()
            os.replace(temporary, path)
        finally:
            if temporary.exists():
                temporary.unlink()


if __name__ == "__main__":
    try:
        configure(Path(sys.argv[1]), shlex.quote(sys.argv[2]))
    except (OSError, ValueError, TypeError, AttributeError) as error:
        sys.exit(f"Could not configure Codex attention hooks: {error}")
