#!/bin/zsh
# Runs a script from this folder on the test Mac instead of this one, so nothing opens on the
# screen of the Mac in use. Copies build/ and scripts/ there (sample data only: no keychain, no
# readings, no settings), runs the script, then copies its output folder back.
# Usage: scripts/on-test-mac.sh SCRIPT [OUTDIR|-] [args ...]   ("-": the script writes no files)
# The host is EEVN_TEST_HOST. Scripts that open the app call this themselves.
set -e
cd "${0:A:h}/.."
H=${EEVN_TEST_HOST:?Set EEVN_TEST_HOST to the ssh host of a Mac for UI checks}
S=${1:?script}; OUT=${2:--}
shift $(( $# > 1 ? 2 : 1 ))
D=Developer/eevn-test
ssh -o ConnectTimeout=5 -o BatchMode=yes "$H" "mkdir -p $D/build $D/scripts && rm -rf $D/out && mkdir $D/out"
rsync -a --delete build/Eevn.app build/eevn build/takti "${H}:$D/build/"
rsync -a --delete scripts/ "${H}:$D/scripts/"
set -- "${(@q)@}"
R=out; [[ $OUT == - ]] && R=
ssh -o BatchMode=yes "$H" "cd $D && EEVN_UI_HERE=1 zsh scripts/$S $R $*"
if [[ $OUT != - ]]; then mkdir -p "$OUT"; rsync -a "${H}:$D/out/" "$OUT/"; fi
