#!/bin/zsh
# Renders the popover for each comp state, light and dark, from fixture data only.
# No keychain, no network: TAKTI_HOME points at a temp folder and TAKTI_SMOKE=1.
# Usage: scripts/comp-snapshots.sh OUTDIR [state ...]
cd "${0:A:h}/.."
OUT=${1:?outdir}
shift
mkdir -p "$OUT"
states=("$@")
(( ${#states} )) || states=(behind onpace farahead mostly stale capused auto firstrun newmonth)
for s in $states; do
  H=$(mktemp -d "${TMPDIR:-/tmp}/takti-comp.XXXX")
  NOW=$(python3 scripts/comp-fixture.py "$H" "$s")
  if [[ $s == newmonth ]]; then
    TAKTI_HOME="$H" build/takti dayoff add 2027-01-01 --source app >/dev/null
    TAKTI_HOME="$H" build/takti dayoff add 2027-01-18 --source app >/dev/null
  fi
  details=0
  [[ $s == onpace ]] && details=1
  TAKTI_HOME="$H" TAKTI_NOW="$NOW" TAKTI_SMOKE=1 TAKTI_SNAPSHOT="$OUT" TAKTI_SNAPSHOT_TAG="$s" \
    TAKTI_SNAPSHOT_DETAILS=$details build/Takti.app/Contents/MacOS/Takti > "$H/app.log" 2>&1
  TAKTI_HOME="$H" TAKTI_NOW="$NOW" build/takti line > "$OUT/$s-line.txt" 2>&1
  TAKTI_HOME="$H" TAKTI_NOW="$NOW" build/takti statusline >> "$OUT/$s-line.txt" 2>&1
  rm -rf "$H"
done
ls "$OUT"
