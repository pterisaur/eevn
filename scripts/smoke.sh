#!/bin/zsh
# Launches the built app against seeded files only (no keychain, network or
# notification prompt), checks it stays up and writes status.json, then quits it.
# The CLI is exercised against the same files.
cd "${0:A:h}/.."
H=$(mktemp -d "${TMPDIR:-/tmp}/takti-smoke.XXXX")
NOW=$(date -u +%Y-%m-%dT%H:%M:%SZ)
Y=$(date -u -v-1d +%Y-%m-%dT06:59:00Z)
cat > "$H/reading.json" <<EOF
{"fetch":{"lastAttemptAt":"$NOW"},"reading":{"takenAt":"$NOW","usedDollars":600,"limitDollars":1000,"source":"oauth"}}
EOF
echo "{\"t\":\"$Y\",\"used\":560,\"limit\":1000,\"source\":\"oauth\"}" > "$H/history.jsonl"
echo "{\"t\":\"$NOW\",\"used\":600,\"limit\":1000,\"source\":\"oauth\"}" >> "$H/history.jsonl"
export TAKTI_HOME="$H" TAKTI_SMOKE=1
build/Takti.app/Contents/MacOS/Takti > "$H/app.log" 2>&1 &
PID=$!
sleep 6
if kill -0 $PID 2>/dev/null; then echo "app: running after 6s"; else echo "app: EXITED"; cat "$H/app.log"; fi
[ -f "$H/status.json" ] && echo "status.json: written" || echo "status.json: MISSING"
build/takti status
build/takti dayoff add 2026-12-18 --source claude
build/takti hours 8:30 17
sleep 1
build/takti status --json | head -30
build/takti log
kill $PID 2>/dev/null
echo "files in $H"
