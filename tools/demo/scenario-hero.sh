#!/bin/bash
# Demo scenario: a Claude Code session (working, permission, answer ready), a live activity with progress,
# an app notification, then unplugging the Mac (SysMon event).
SOCK="$HOME/Library/Application Support/Notch/bus.sock"; N="$HOME/Library/Application Support/Notch/bin/notch"
hook() { echo "$1" | curl -s -m 1 --unix-socket "$SOCK" -H "X-Term: Apple_Terminal" --data-binary @- http://notch/hooks/claude-code >/dev/null; }
CWD="/Users/demo/Projects/sales-pipeline"
# Clean stage: hide the player card and any real session, restored at the end.
"$N" media hide >/dev/null
for id in $("$N" list | /usr/bin/python3 -I -c "import json,sys;print(' '.join(a['id'] for a in json.load(sys.stdin)))"); do "$N" done "$id" >/dev/null; done
sleep 1
hook "{\"session_id\":\"demo\",\"hook_event_name\":\"UserPromptSubmit\",\"cwd\":\"$CWD\",\"prompt\":\"Add primary key tests to the dbt models\"}"
sleep 2.5
echo "{\"session_id\":\"demo\",\"hook_event_name\":\"PermissionRequest\",\"cwd\":\"$CWD\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"dbt test --select stg_customers\"}}" \
  | curl -s -m 30 --unix-socket "$SOCK" --data-binary @- http://notch/hooks/claude-code/permission >/dev/null &
sleep 4.5
open "notch://permission?session=demo&decision=allow"
sleep 2
hook "{\"session_id\":\"demo\",\"hook_event_name\":\"Stop\",\"cwd\":\"$CWD\"}"
sleep 3
for p in 0.2 0.45 0.7 0.95; do
  "$N" put demo-export "{\"title\":\"Exporting video\",\"subtitle\":\"keynote-final.mov\",\"kind\":\"build.running\",\"status\":\"working\",\"progress\":$p,\"ttl\":12}" >/dev/null
  sleep 0.9
done
"$N" put demo-msg '{"title":"Sarah","subtitle":"Are we still on for the 3 pm review?","kind":"app.notification","app":"com.apple.MobileSMS","source":"notification","peek":true,"ttl":20,"actions":[{"label":"Open","url":"notch://open-app?bundle=com.apple.MobileSMS","style":"primary"}]}' >/dev/null
sleep 4
"$N" put demo-battery '{"title":"On battery","subtitle":"80 % · 4.8 W · macOS estimate 9 h 40","kind":"power.battery","icon":"battery.75percent","color":"green","source":"sysmon","peek":true,"ttl":30}' >/dev/null
sleep 3.5
"$N" open 4 >/dev/null
sleep 4
"$N" media show >/dev/null
wait
