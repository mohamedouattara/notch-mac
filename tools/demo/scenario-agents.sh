#!/bin/bash
# Demo scenario: two Claude Code sessions ask for a permission at the same time (counter in the wings),
# one is allowed, the other denied, then both finish.
SOCK="$HOME/Library/Application Support/Notch/bus.sock"; N="$HOME/Library/Application Support/Notch/bin/notch"
hook() { echo "$2" | curl -s -m 1 --unix-socket "$SOCK" -H "X-Term: Apple_Terminal" --data-binary @- http://notch/hooks/claude-code >/dev/null; }
ask() { echo "{\"session_id\":\"$1\",\"hook_event_name\":\"PermissionRequest\",\"cwd\":\"$2\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"$3\"}}" \
  | curl -s -m 30 --unix-socket "$SOCK" --data-binary @- http://notch/hooks/claude-code/permission >/dev/null & }
A="/Users/demo/Projects/sales-pipeline"; B="/Users/demo/Projects/web-app"
"$N" media hide >/dev/null
for id in $("$N" list | /usr/bin/python3 -I -c "import json,sys;print(' '.join(a['id'] for a in json.load(sys.stdin)))"); do "$N" done "$id" >/dev/null; done
sleep 1
hook s1 "{\"session_id\":\"agent-a\",\"hook_event_name\":\"UserPromptSubmit\",\"cwd\":\"$A\",\"prompt\":\"Fix the failing dbt test\"}"
sleep 1.5
hook s2 "{\"session_id\":\"agent-b\",\"hook_event_name\":\"UserPromptSubmit\",\"cwd\":\"$B\",\"prompt\":\"Upgrade the build tooling\"}"
sleep 2.5
ask agent-a "$A" "dbt test --select stg_customers"
sleep 3
ask agent-b "$B" "npm install --save-dev vite@latest"
sleep 4.5
"$N" open 6 >/dev/null
sleep 4
open "notch://permission?session=agent-a&decision=allow"
sleep 3
open "notch://permission?session=agent-b&decision=deny"
sleep 3
hook s1 "{\"session_id\":\"agent-a\",\"hook_event_name\":\"Stop\",\"cwd\":\"$A\"}"
hook s2 "{\"session_id\":\"agent-b\",\"hook_event_name\":\"Stop\",\"cwd\":\"$B\"}"
sleep 4
"$N" media show >/dev/null
wait
