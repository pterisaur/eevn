#!/bin/zsh
# Builds the copy of Takti shared with coworkers: ad-hoc signed (no personal signing
# identity), zipped as dist/Takti.zip with one top-level folder:
#   Takti/Takti.app       the app; the takti command and the Claude Code plugin are inside it,
#                         installed from Settings > General > Command line and Claude Code
#   Takti/INSTALL.md      the full guide (docs/INSTALL.md)
#   Takti/README.txt      a short pointer to it
set -e
cd "${0:A:h}/.."
TAKTI_ADHOC=1 zsh scripts/bundle.sh
rm -rf dist
D=dist/Takti
mkdir -p "$D"
ditto build/Takti.app "$D/Takti.app"
cp docs/INSTALL.md "$D/INSTALL.md"
cat > "$D/README.txt" <<'EOF'
Takti: workday pacing for your Claude monthly cap, in the menu bar.

1. Drag Takti.app into your Applications folder before opening it (opened from here,
   macOS runs a temporary copy and Open at login won't stick).
2. Open it from Applications. macOS will say it can't check the app. Follow "Opening Takti the first time"
   in INSTALL.md (System Settings > Privacy & Security > Open Anyway).
3. In Takti, open Details > Settings to turn on Open at login and install the takti command.

No icon in the menu bar? See "Don't see the icon?" in INSTALL.md.
INSTALL.md has the full guide, including how to uninstall.
EOF
(cd dist && ditto -c -k --sequesterRsrc --keepParent Takti Takti.zip)
codesign --verify --strict "$D/Takti.app" && echo "signature: ok (ad-hoc)"
ls -lh dist/Takti.zip | awk '{print "dist/Takti.zip", $5}'
