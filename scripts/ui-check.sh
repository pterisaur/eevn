#!/bin/zsh
# Drives the real popover with fixture data: accessibility tree, mouse hover, arrow keys.
# No keychain, no network. Usage: scripts/ui-check.sh OUTDIR [state]
cd "${0:A:h}/.."
OUT=${1:?outdir}
S=${2:-onpace}
mkdir -p "$OUT"
H=$(mktemp -d "${TMPDIR:-/tmp}/takti-ui.XXXX")
NOW=$(python3 scripts/comp-fixture.py "$H" "$S")
TAKTI_HOME="$H" TAKTI_NOW="$NOW" TAKTI_SMOKE=1 TAKTI_UICHECK="$OUT" build/Takti.app/Contents/MacOS/Takti > "$H/app.log" 2>&1
rm -rf "$H"
ls "$OUT"
