#!/bin/zsh
# Opens the app, so it runs on the test Mac unless EEVN_UI_HERE is set.
[[ -n $EEVN_UI_HERE ]] || exec zsh "${0:A:h}/on-test-mac.sh" ${0:t} "$@"
# Renders the popover for each comp state, light and dark, from fixture data only.
# No keychain, no network: TAKTI_HOME points at a temp folder and TAKTI_SMOKE=1.
# Usage: scripts/comp-snapshots.sh OUTDIR [state ...]
cd "${0:A:h}/.."
OUT=${1:?outdir}
shift
mkdir -p "$OUT"
SCALE=1; [[ $1 == --2x ]] && { SCALE=2; shift }
[[ $1 == --tz ]] && { export TZ=$2; shift 2 }
states=("$@")
(( ${#states} )) || states=(behind onpace farahead mostly stale capused auto firstrun newmonth)
for s in $states; do
  H=$(mktemp -d "${TMPDIR:-/tmp}/takti-comp.XXXX")
  fixture=comp-fixture.py
  [[ $s == week-* ]] && fixture=week-fixture.py
  NOW=$(python3 scripts/$fixture "$H" "$s")
  if [[ $s == newmonth ]]; then
    TAKTI_HOME="$H" build/takti dayoff add 2027-01-01 --source app >/dev/null
    TAKTI_HOME="$H" build/takti dayoff add 2027-01-18 --source app >/dev/null
  fi
  details=0
  [[ $s == onpace || $s == nocap || $s == week-onpace ]] && details=1
  TAKTI_HOME="$H" TAKTI_NOW="$NOW" build/takti line > "$OUT/$s-line.txt" 2>&1
  TAKTI_HOME="$H" TAKTI_NOW="$NOW" build/takti statusline >> "$OUT/$s-line.txt" 2>&1
  TAKTI_HOME="$H" TAKTI_NOW="$NOW" build/takti status > "$OUT/$s-status.txt" 2>&1
  TAKTI_HOME="$H" TAKTI_NOW="$NOW" TAKTI_SMOKE=1 TAKTI_SNAPSHOT_SCALE=$SCALE TAKTI_SNAPSHOT="$OUT" TAKTI_SNAPSHOT_TAG="$s" \
    TAKTI_SNAPSHOT_DETAILS=$details build/Eevn.app/Contents/MacOS/Eevn > "$H/app.log" 2>&1
  rm -rf "$H"
done
ls "$OUT"
