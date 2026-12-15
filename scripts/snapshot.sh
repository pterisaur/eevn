#!/bin/zsh
# Seeds a fake mid-December cycle (cap readings from Dec 8, earlier days estimated from a
# saved CodexBar report) and renders the popover and cycle view to PNGs in light and dark.
# Usage: scripts/snapshot.sh OUTDIR [codexbar-report.json]
cd "${0:A:h}/.."
OUT=${1:?outdir}
mkdir -p "$OUT"
H=$(mktemp -d "${TMPDIR:-/tmp}/takti-snap.XXXX")
python3 scripts/seed-fixture.py "$H" "${2:-}"
export TAKTI_HOME="$H"
build/takti dayoff add 2026-12-24 --source claude >/dev/null
build/takti hours 8:30 17 >/dev/null
build/takti undo >/dev/null
TAKTI_HOME="$H" TAKTI_SMOKE=1 TAKTI_SNAPSHOT="$OUT" build/Takti.app/Contents/MacOS/Takti > "$H/app.log" 2>&1
ls "$OUT"
