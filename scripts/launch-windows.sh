#!/bin/zsh
# Launches the bundled app against an empty home and reports how many windows are
# on screen after 3 seconds (the menu bar item only; expect no regular windows).
cd "${0:A:h}/.."
H=$(mktemp -d "${TMPDIR:-/tmp}/takti-win.XXXX")
TAKTI_HOME="$H" TAKTI_SMOKE=1 build/Takti.app/Contents/MacOS/Takti > "$H/app.log" 2>&1 &
PID=$!
sleep 3
grep "visible windows" "$H/app.log"
kill $PID 2>/dev/null
