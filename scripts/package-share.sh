#!/bin/zsh
# Builds the copy of Eevn shared with coworkers: ad-hoc signed (no personal signing
# identity), zipped as dist/Eevn.zip with one top-level folder:
#   Eevn/Eevn.app       the app; the eevn command and the Claude Code plugin are inside it,
#                         installed from Settings > General > Command line and Claude Code
#   Eevn/INSTALL.md      the full guide (docs/INSTALL.md)
#   Eevn/README.txt      a short pointer to it
set -e
cd "${0:A:h}/.."
TAKTI_ADHOC=1 zsh scripts/bundle.sh
rm -rf dist/Eevn dist/Eevn.zip
D=dist/Eevn
mkdir -p "$D"
ditto build/Eevn.app "$D/Eevn.app"
cp docs/INSTALL.md "$D/INSTALL.md"
cat > "$D/README.txt" <<'EOF'
Eevn: workday pacing for your Claude monthly cap, in the menu bar.

1. Drag Eevn.app into your Applications folder before opening it (opened from here,
   macOS runs a temporary copy and Open at login won't stick).
2. Open it from Applications. macOS will say it can't check the app. Follow "Opening Eevn the first time"
   in INSTALL.md (System Settings > Privacy & Security > Open Anyway).
3. In Eevn, open Details > Settings to turn on Open at login and install the eevn command.

No icon in the menu bar? See "Don't see the icon?" in INSTALL.md.
INSTALL.md has the full guide, including how to uninstall.
EOF
(cd dist && ditto -c -k --sequesterRsrc --keepParent Eevn Eevn.zip)
codesign --verify --strict "$D/Eevn.app" && echo "signature: ok (ad-hoc)"
ls -lh dist/Eevn.zip | awk '{print "dist/Eevn.zip", $5}'
