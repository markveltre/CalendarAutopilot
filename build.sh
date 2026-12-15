#!/bin/bash
# Builds dist/Calendar Autopilot.app from the Swift package, and dist/Calendar Autopilot.dmg to give to others.
# ./build.sh --install also replaces /Applications/Calendar Autopilot.app with this build and starts it.
set -euo pipefail
cd "$(dirname "$0")"

BUNDLE_ID="com.markveltre.calendarautopilot"
NAME="Calendar Autopilot"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/CalendarAutopilot"
APP="dist/$NAME.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/CalendarAutopilot"
cp Support/Info.plist "$APP/Contents/Info.plist"
cp Support/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Resources/card.html "$APP/Contents/Resources/card.html"
# Install notes travel inside the app, so "Share Calendar Autopilot…" can put them in the .dmg it makes.
cp Support/How-to-Install.txt "$APP/Contents/Resources/How-to-Install.txt"
[ -f "Support/Setup Guide.pdf" ] && cp "Support/Setup Guide.pdf" "$APP/Contents/Resources/Setup Guide.pdf"

# Silent auto-updates (AutoUpdate.swift) and the What's New card (WhatsNew.swift).
mkdir -p "$APP/Contents/Frameworks"
ditto "$(swift build -c release --show-bin-path)/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
rm -rf "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices" "$APP/Contents/Frameworks/Sparkle.framework/XPCServices"
cp Resources/WhatsNew.json "$APP/Contents/Resources/WhatsNew.json"

# A real signing identity keeps the app "the same app" across rebuilds, so macOS keeps its
# calendar permission. Used only when this Mac has exactly one; otherwise ad-hoc ("-").
IDENTITIES="$(security find-identity -v -p codesigning | awk '/^ *[0-9]+\) /{print $2}')"
if [ "$(printf '%s\n' "$IDENTITIES" | grep -c .)" = "1" ]; then SIGN_AS="$IDENTITIES"; else SIGN_AS="-"; fi
if ! codesign --force --timestamp=none --sign "$SIGN_AS" --identifier "$BUNDLE_ID" "$APP"; then
    echo "Signing with $SIGN_AS failed; signing ad-hoc instead"
    codesign --force --sign - --identifier "$BUNDLE_ID" "$APP"
fi
codesign -dvv "$APP" 2>&1 | grep -E '^(Identifier|Authority|TeamIdentifier|Signature)=' || true
echo "Built $(pwd)/$APP"

# The disk image: the app, a shortcut to Applications to drag it onto, and the install notes.
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cp Support/How-to-Install.txt "$STAGE/How to Install.txt"
[ -e "Support/Setup Guide.pdf" ] && cp "Support/Setup Guide.pdf" "$STAGE/Setup Guide.pdf"
rm -f "dist/$NAME.dmg"
hdiutil create -quiet -volname "$NAME" -srcfolder "$STAGE" -fs HFS+ -format UDZO "dist/$NAME.dmg"
echo "Built $(pwd)/dist/$NAME.dmg"

if [ "${1:-}" = "--install" ]; then
    pkill -x CalendarAutopilot 2>/dev/null || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x CalendarAutopilot >/dev/null || break; sleep 0.5; done
    rm -rf "/Applications/$NAME.app"
    ditto "$APP" "/Applications/$NAME.app"
    open "/Applications/$NAME.app"
    echo "Installed and started /Applications/$NAME.app"
fi
