#!/bin/zsh
# Builds build/Stash.app.  Usage: scripts/build.sh [--install] [--icons]
#   --install  copy to /Applications, restart it
#   --icons    regenerate the icon (Resources/AppIcon.icon + .icns) from scripts/MakeIcon.swift
set -euo pipefail
ROOT="${0:A:h:h}"
cd "$ROOT"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/Stash"

# Icons: Resources/AppIcon.icon (Icon Composer, Liquid Glass) + static .icns fallback.
if [[ ! -f Resources/AppIcon.icns || " $* " == *" --icons "* ]]; then
  swift scripts/MakeIcon.swift "$ROOT"
  iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns
fi

APP="$ROOT/build/Stash.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Stash"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Real Liquid Glass icon needs Xcode's actool to compile the .icon into Assets.car.
# Command Line Tools alone don't ship it — then the static .icns above is used.
if xcrun --find actool >/dev/null 2>&1; then
  if xcrun actool Resources/AppIcon.icon \
       --compile "$APP/Contents/Resources" \
       --platform macosx --minimum-deployment-target 14.0 \
       --app-icon AppIcon \
       --output-partial-info-plist build/actool-info.plist \
       --output-format human-readable-text >/dev/null; then
    /usr/libexec/PlistBuddy -c "Add :CFBundleIconName string AppIcon" "$APP/Contents/Info.plist"
    echo "✓ Liquid Glass icon compiled (Assets.car)"
  else
    echo "! actool failed — using static AppIcon.icns"
  fi
else
  echo "· Xcode not found — using static AppIcon.icns (Resources/AppIcon.icon is ready for Xcode / Icon Composer)"
fi

codesign --force --sign - "$APP" >/dev/null
echo "✓ $APP"

if [[ " $* " == *" --install "* ]]; then
  pkill -x Stash 2>/dev/null || true
  sleep 0.5
  rm -rf /Applications/Stash.app
  cp -R "$APP" /Applications/Stash.app
  open /Applications/Stash.app
  echo "✓ installed to /Applications and launched"
fi
