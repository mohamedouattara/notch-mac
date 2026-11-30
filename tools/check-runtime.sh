#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

scratch="$(mktemp -d /tmp/notch-runtime.XXXXXX)"
trap 'rm -rf "$scratch"' EXIT
mkdir "$scratch/logs"

swiftc -swift-version 5 -O -module-cache-path "$scratch/module-cache" \
  Sources/Activity.swift Sources/BrightnessHUD.swift Sources/ModelUsage.swift Sources/TerminalSession.swift Sources/UsagePressure.swift \
  tools/tests/RuntimeStubs.swift tools/tests/RuntimeChecks.swift -o "$scratch/check"
# Localization, as in CI: no duplicate French key (Notch would crash at launch), every L("…") translated.
python3 - <<'PY'
import collections, pathlib, re
table = re.findall(r'^        "((?:[^"\\]|\\.)+)":', pathlib.Path("Sources/Localization.swift").read_text(), re.M)
duplicates = [k for k, n in collections.Counter(table).items() if n > 1]
used = set()
for f in pathlib.Path("Sources").glob("*.swift"):
    used |= set(re.findall(r'\bL\("((?:[^"\\]|\\.)+)"\)', f.read_text()))
missing = sorted(used - set(table))
if duplicates or missing:
    print("Duplicate French keys:", *duplicates, "Missing French translations:", *missing, sep="\n  ")
    raise SystemExit(1)
PY
"$scratch/check" "$scratch/logs"
