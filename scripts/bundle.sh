#!/bin/zsh
# Builds a Release Eevn.app (ad-hoc signed) and the eevn CLI into build/.
set -e
cd "${0:A:h}/.."
NAME=$(sed -n 's/.*static let name = "\(.*\)".*/\1/p' Sources/TaktiCore/Brand.swift)
BID=$(sed -n 's/.*static let bundleID = "\(.*\)".*/\1/p' Sources/TaktiCore/Brand.swift)
VER=$(sed -n 's/.*static let version = "\(.*\)".*/\1/p' Sources/TaktiCore/Brand.swift)
SCHEME=$(sed -n 's/.*static let urlScheme = "\(.*\)".*/\1/p' Sources/TaktiCore/Brand.swift)
CLI=$(sed -n 's/.*static let cliName = "\(.*\)".*/\1/p' Sources/TaktiCore/Brand.swift)
swift build -c release --arch arm64 2>&1 | tail -3
BIN=$(swift build -c release --arch arm64 --show-bin-path)
APP="build/$NAME.app"
rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/TaktiApp" "$APP/Contents/MacOS/$NAME"
cp "$BIN/takti" "build/$CLI"
# The command line tool and the Claude Code plugin travel inside the app, for Settings >
# General > Install (Helpers/, not MacOS/: on a case-insensitive disk MacOS/takti is the app).
mkdir -p "$APP/Contents/Helpers" "$APP/Contents/Resources/ClaudePlugin/.claude-plugin"
cp "$BIN/takti" "$APP/Contents/Helpers/$CLI"
cp -R plugin "$APP/Contents/Resources/ClaudePlugin/plugin"
cp .claude-plugin/marketplace.json "$APP/Contents/Resources/ClaudePlugin/.claude-plugin/marketplace.json"
ln -sf "$CLI" build/hiljaa
ln -sf "$CLI" build/takti
mkdir -p "$APP/Contents/Resources/Fonts"
cp Fonts/*.ttf Fonts/*-OFL.txt "$APP/Contents/Resources/Fonts/"

# The desktop widgets: a sandboxed extension that may read only the app's widget/ folder.
DATA=$(sed -n 's/.*static let dataFolderName = "\(.*\)".*/\1/p' Sources/TaktiCore/Brand.swift)
EXT="$APP/Contents/PlugIns/EevnWidget.appex"
mkdir -p "$EXT/Contents/MacOS" "$EXT/Contents/Resources"
cp "$BIN/EevnWidget" "$EXT/Contents/MacOS/EevnWidget"
cp -R "$APP/Contents/Resources/Fonts" "$EXT/Contents/Resources/Fonts"
cat > "$EXT/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>$NAME</string>
<key>CFBundleDisplayName</key><string>$NAME</string>
<key>CFBundleIdentifier</key><string>$BID.widget</string>
<key>CFBundleExecutable</key><string>EevnWidget</string>
<key>CFBundlePackageType</key><string>XPC!</string>
<key>CFBundleShortVersionString</key><string>$VER</string>
<key>CFBundleVersion</key><string>$VER</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>ATSApplicationFontsPath</key><string>Fonts</string>
<key>NSExtension</key><dict><key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string></dict>
</dict></plist>
EOF

# App icon: the infinity mark from design/icon-infinity/draw.py (python3, text only). The
# default palette on the light tile becomes AppIcon.icns (scripts/appicon.swift renders each
# size; the small, solid drawing fills the 16 and 32 px slots). The 36 palette SVGs go into
# Resources/AppIcons: the app shows the chosen palette's icon, applied at launch.
ICON_PLIST=""
ICON_SVG=design/icon-infinity/out
python3 design/icon-infinity/draw.py >/dev/null
if [[ -f "$ICON_SVG/blue-purple-red-light.svg" ]]; then
  SET=$(mktemp -d)/AppIcon.iconset
  swift scripts/appicon.swift "$ICON_SVG" blue-purple-red-light "$SET"
  iconutil -c icns "$SET" -o "$APP/Contents/Resources/AppIcon.icns"
  rm -rf "${SET:h}"
  mkdir -p "$APP/Contents/Resources/AppIcons"
  for f in "$ICON_SVG"/*-light*.svg "$ICON_SVG"/*-dark*.svg; do
    case "${f:t}" in mono-*|reference-*) ;; *) cp "$f" "$APP/Contents/Resources/AppIcons/" ;; esac
  done
  ICON_PLIST="<key>CFBundleIconFile</key><string>AppIcon</string>"
  # The system icon (macOS 26 and later): an Icon Composer document built from the same
  # shapes (design/icon-infinity/make_icon.py), compiled by actool into Assets.car, so the
  # icon follows Icon and widget style (Default, Dark, Clear, Tinted). AppIcon.icns above stays
  # as the fallback for older systems (actool's own lower-resolution icns is discarded).
  DOC=$(mktemp -d)
  if python3 design/icon-infinity/make_icon.py "$DOC" >/dev/null && mv "$DOC/blue-purple-red.icon" "$DOC/AppIcon.icon" \
     && xcrun actool "$DOC/AppIcon.icon" --compile "$DOC" --platform macosx --minimum-deployment-target 14.0 \
          --app-icon AppIcon --output-partial-info-plist "$DOC/partial.plist" >/dev/null 2>&1 \
     && [[ -f "$DOC/Assets.car" ]]; then
    cp "$DOC/Assets.car" "$APP/Contents/Resources/Assets.car"
    ICON_PLIST="$ICON_PLIST<key>CFBundleIconName</key><string>AppIcon</string>"
    echo "Icon: Assets.car from the Icon Composer document (follows Icon and widget style)"
  else
    echo "Icon: actool could not compile the Icon Composer document; AppIcon.icns only"
  fi
  rm -rf "$DOC"
  echo "Icon: infinity mark, $(ls "$APP/Contents/Resources/AppIcons" | wc -l | tr -d ' ') icon files"
fi
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>$NAME</string>
<key>CFBundleDisplayName</key><string>$NAME</string>
<key>CFBundleIdentifier</key><string>$BID</string>
<key>CFBundleExecutable</key><string>$NAME</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VER</string>
<key>CFBundleVersion</key><string>$VER</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>$BID</string><key>CFBundleURLSchemes</key><array><string>$SCHEME</string></array></dict></array>
$ICON_PLIST
<key>NSCalendarsFullAccessUsageDescription</key><string>$NAME reads your calendars to find days off (events like OOO or PTO) and public holidays. It never changes your calendars.</string>
<key>NSHumanReadableCopyright</key><string>Includes logic adapted from CodexBar (MIT). Bricolage Grotesque, SIL Open Font License.</string>
</dict></plist>
EOF
# Signing: the stable local identity when this Mac has it, so the keychain and macOS privacy
# settings keep recognizing Eevn across builds; ad-hoc otherwise. The hardened runtime needs
# the calendars entitlement for EventKit. TAKTI_ADHOC=1 forces ad-hoc signing (the build
# shared with others: the local identity's private key never leaves this Mac).
SIGN_ID="Hiljaa Local Signing"
ENT=$(mktemp -d)/Eevn.entitlements
cat > "$ENT" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>com.apple.security.personal-information.calendars</key><true/>
</dict></plist>
EOF
WENT="${ENT:h}/widget.entitlements"
cat > "$WENT" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>com.apple.security.app-sandbox</key><true/>
<key>com.apple.security.temporary-exception.files.home-relative-path.read-only</key><array><string>/Library/Application Support/$DATA/widget/</string></array>
</dict></plist>
EOF
if [ "$TAKTI_ADHOC" != "1" ] && security find-identity -p codesigning | grep -q "\"$SIGN_ID\""; then
  LEAF=$(security find-certificate -c "$SIGN_ID" -Z | awk '/^SHA-1/{print tolower($3)}')
  # One requirement for both programs, so each satisfies the other's: the keychain then lets
  # the app read the feed addresses the CLI saved (and the reverse) without asking.
  REQ="=designated => (identifier \"$BID\" or identifier \"$BID.cli\") and certificate leaf = H\"$LEAF\""
  codesign --force --options runtime -s "$SIGN_ID" --identifier "$BID.cli" -r "$REQ" "$APP/Contents/Helpers/$CLI"
  codesign --force --options runtime --entitlements "$WENT" -s "$SIGN_ID" "$EXT"
  codesign --force --options runtime --entitlements "$ENT" -s "$SIGN_ID" --identifier "$BID" -r "$REQ" "$APP"
  codesign --force --options runtime -s "$SIGN_ID" --identifier "$BID.cli" -r "$REQ" "build/$CLI"
  echo "Signed with $SIGN_ID"
else
  codesign --force --options runtime --sign - --identifier "$BID.cli" "$APP/Contents/Helpers/$CLI"
  codesign --force --options runtime --entitlements "$WENT" --sign - "$EXT"
  codesign --force --options runtime --entitlements "$ENT" --sign - --identifier "$BID" "$APP"
  codesign --force --options runtime --sign - --identifier "$BID.cli" "build/$CLI"
  echo "Signed ad-hoc"
fi
rm -rf "${ENT:h}"
codesign --verify --deep --strict --verbose=1 "$APP" 2>&1 | tail -1
codesign --verify --strict --verbose=1 "build/$CLI" 2>&1 | tail -1
echo "Built $APP and build/$CLI"
