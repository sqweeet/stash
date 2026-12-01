#!/bin/zsh
# Packs build/Stash.app into build/Stash-<version>.dmg with a styled install window.
# Usage: scripts/make_dmg.sh [--rebuild]
#   --rebuild  run scripts/build.sh first even if build/Stash.app exists
# Finder lays out the window via AppleScript, so the first run asks to let your terminal control Finder.
set -euo pipefail
ROOT="${0:A:h:h}"
cd "$ROOT"

if [[ ! -d build/Stash.app || " $* " == *" --rebuild "* ]]; then
  scripts/build.sh
fi

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
VOL="Stash"
WORK="$ROOT/build/dmg"
STAGE="$WORK/stage"
RW="$WORK/rw.dmg"
OUT="$ROOT/build/Stash-$VERSION.dmg"

# Leftovers from an interrupted run.
[[ -d "/Volumes/$VOL" ]] && hdiutil detach "/Volumes/$VOL" -force >/dev/null || true
rm -rf "$STAGE" "$RW" "$OUT"
mkdir -p "$STAGE/.background"

swift scripts/MakeDMGBackground.swift "$WORK" >/dev/null
tiffutil -cathidpicheck "$WORK/background.png" "$WORK/background@2x.png" \
  -out "$STAGE/.background/background.tiff" 2>/dev/null
cp -R build/Stash.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cp Resources/AppIcon.icns "$STAGE/.VolumeIcon.icns"

hdiutil create -quiet -volname "$VOL" -srcfolder "$STAGE" -fs HFS+ -format UDRW -ov "$RW"
DEV=$(hdiutil attach -readwrite -noverify -noautoopen "$RW" | awk '/Apple_HFS/ {print $1}')
xcrun SetFile -a C "/Volumes/$VOL"

# Window: 660×400 content (matches MakeDMGBackground.swift) + title bar.
osascript <<EOF
tell application "Finder"
  tell disk "$VOL"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set bounds of container window to {240, 160, 900, 592}
    set opts to icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 112
    set text size of opts to 13
    set background picture of opts to file ".background:background.tiff"
    set position of item "Stash.app" of container window to {180, 190}
    set position of item "Applications" of container window to {480, 190}
    update without registering applications
    delay 1
  end tell
  set selection to {}
  close container window of disk "$VOL"
end tell
EOF

chmod -Rf go-w "/Volumes/$VOL" 2>/dev/null || true
sync
hdiutil detach -quiet "$DEV"
hdiutil convert -quiet "$RW" -format UDZO -imagekey zlib-level=9 -o "$OUT"
rm -f "$RW"
echo "✓ $OUT ($(du -h "$OUT" | cut -f1 | xargs))"
