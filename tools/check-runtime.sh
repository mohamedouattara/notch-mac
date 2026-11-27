#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

scratch="$(mktemp -d /tmp/notch-runtime.XXXXXX)"
trap 'rm -rf "$scratch"' EXIT
mkdir "$scratch/logs"

swiftc -swift-version 5 -O -module-cache-path "$scratch/module-cache" \
  Sources/Activity.swift Sources/BrightnessHUD.swift Sources/ModelUsage.swift Sources/TerminalSession.swift Sources/UsagePressure.swift \
  tools/tests/RuntimeStubs.swift tools/tests/RuntimeChecks.swift -o "$scratch/check"
"$scratch/check" "$scratch/logs"
