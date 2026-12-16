#!/bin/zsh
# Builds a Release Takti.app (ad-hoc signed) and the takti CLI into build/.
set -e
cd "${0:A:h}/.."
NAME=$(sed -n 's/.*static let name = "\(.*\)".*/\1/p' Sources/TaktiCore/Brand.swift)
BID=$(sed -n 's/.*static let bundleID = "\(.*\)".*/\1/p' Sources/TaktiCore/Brand.swift)
VER=$(sed -n 's/.*static let version = "\(.*\)".*/\1/p' Sources/TaktiCore/Brand.swift)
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
mkdir -p "$APP/Contents/Resources/Fonts"
cp Fonts/*.ttf Fonts/*-OFL.txt "$APP/Contents/Resources/Fonts/"

# App icon: a 1024 x 1024 PNG becomes AppIcon.icns when one exists; otherwise no icon, as before.
# First found of: $TAKTI_ICON, Icon/appicon-1024.png in the repo.
ICON_PLIST=""
icon_src=""
for c in "${TAKTI_ICON:-}" Icon/appicon-1024.png; do
  if [[ -n "$c" && -f "$c" ]]; then icon_src="$c"; break; fi
done
if [[ -n "$icon_src" ]]; then
  SET=$(mktemp -d)/AppIcon.iconset
  mkdir -p "$SET"
  for sz in 16 32 128 256 512; do
    sips -z $sz $sz "$icon_src" --out "$SET/icon_${sz}x${sz}.png" >/dev/null
    sips -z $((sz * 2)) $((sz * 2)) "$icon_src" --out "$SET/icon_${sz}x${sz}@2x.png" >/dev/null
  done
  iconutil -c icns "$SET" -o "$APP/Contents/Resources/AppIcon.icns"
  rm -rf "${SET:h}"
  ICON_PLIST="<key>CFBundleIconFile</key><string>AppIcon</string>"
  echo "Icon from $icon_src"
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
$ICON_PLIST
<key>NSCalendarsFullAccessUsageDescription</key><string>$NAME reads your calendars to find days off (events like OOO or PTO) and public holidays. It never changes your calendars.</string>
<key>NSHumanReadableCopyright</key><string>Includes logic adapted from CodexBar (MIT). Bricolage Grotesque, SIL Open Font License.</string>
</dict></plist>
EOF
# Signing: the stable local identity when this Mac has it, so the keychain and macOS privacy
# settings keep recognizing Takti across builds; ad-hoc otherwise. The hardened runtime needs
# the calendars entitlement for EventKit. TAKTI_ADHOC=1 forces ad-hoc signing (the build
# shared with others: the local identity's private key never leaves this Mac).
SIGN_ID="Hiljaa Local Signing"
ENT=$(mktemp -d)/Takti.entitlements
cat > "$ENT" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>com.apple.security.personal-information.calendars</key><true/>
</dict></plist>
EOF
if [ "$TAKTI_ADHOC" != "1" ] && security find-identity -p codesigning | grep -q "\"$SIGN_ID\""; then
  LEAF=$(security find-certificate -c "$SIGN_ID" -Z | awk '/^SHA-1/{print tolower($3)}')
  # One requirement for both programs, so each satisfies the other's: the keychain then lets
  # the app read the feed addresses the CLI saved (and the reverse) without asking.
  REQ="=designated => (identifier \"$BID\" or identifier \"$BID.cli\") and certificate leaf = H\"$LEAF\""
  codesign --force --options runtime -s "$SIGN_ID" --identifier "$BID.cli" -r "$REQ" "$APP/Contents/Helpers/$CLI"
  codesign --force --options runtime --entitlements "$ENT" -s "$SIGN_ID" --identifier "$BID" -r "$REQ" "$APP"
  codesign --force --options runtime -s "$SIGN_ID" --identifier "$BID.cli" -r "$REQ" "build/$CLI"
  echo "Signed with $SIGN_ID"
else
  codesign --force --options runtime --sign - --identifier "$BID.cli" "$APP/Contents/Helpers/$CLI"
  codesign --force --options runtime --entitlements "$ENT" --sign - --identifier "$BID" "$APP"
  codesign --force --options runtime --sign - --identifier "$BID.cli" "build/$CLI"
  echo "Signed ad-hoc"
fi
rm -rf "${ENT:h}"
codesign --verify --strict --verbose=1 "$APP" 2>&1 | tail -1
codesign --verify --strict --verbose=1 "build/$CLI" 2>&1 | tail -1
echo "Built $APP and build/$CLI"
