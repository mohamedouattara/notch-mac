#!/bin/bash
# Compile Notch, l'installe dans /Applications, installe l'outil `notch` et relance l'app.
# Compilation hors du Bureau : les attributs étendus du Bureau font échouer la signature.
set -euo pipefail
cd "$(dirname "$0")"

DERIVED="$HOME/Library/Caches/NotchBuild"
APP=/Applications/Notch.app
BUILT="$DERIVED/Build/Products/Release/Notch.app"
SUPPORT="$HOME/Library/Application Support/Notch"

# ./install.sh --browser also installs Playwright MCP (pinned), with which Codex drives Chrome from Notch's chat.
if [ "${1:-}" = "--browser" ]; then
  mkdir -p "$SUPPORT/browser-mcp"
  npm install --prefix "$SUPPORT/browser-mcp" --no-fund --no-audit @playwright/mcp@0.0.84
fi

xcodegen generate
xcodebuild -project Notch.xcodeproj -scheme Notch -configuration Release \
  -derivedDataPath "$DERIVED" -allowProvisioningUpdates CURRENT_PROJECT_VERSION="$(date +%Y%m%d%H%M)" build

pkill -x Notch || true
rm -rf "$APP"
ditto "$BUILT" "$APP"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP"

mkdir -p "$SUPPORT/bin"
install -m 0755 tools/notch "$SUPPORT/bin/notch"
install -m 0755 tools/codex-relay "$SUPPORT/bin/codex-relay"
install -m 0755 tools/codex-attention "$SUPPORT/bin/codex-attention"
install -m 0755 tools/codex-approval "$SUPPORT/bin/codex-approval"
install -m 0755 tools/notch-statusline "$SUPPORT/bin/notch-statusline"
# Live Claude usage from every Claude Code session (opt-in, changes ~/.claude/settings.json, keeps the previous
# status line): python3 tools/configure-claude-statusline.py ~/.claude/settings.json "$SUPPORT/bin/notch-statusline" "$SUPPORT/statusline-previous"
if command -v codex >/dev/null 2>&1 || [ -x "$HOME/.local/bin/codex" ]; then
  python3 tools/configure-codex-attention.py "${CODEX_HOME:-$HOME/.codex}/hooks.json" "$SUPPORT/bin/codex-attention" ||
    echo "Codex attention hooks need to be set up manually. See README.md." >&2
fi

open "$APP"
echo "Notch installé. Outil en ligne de commande : \"$SUPPORT/bin/notch\""
