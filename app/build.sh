#!/bin/zsh
# Build the SearchLib launcher: the Lean engine (verified), the C shim, the Swift app.
set -euo pipefail
cd "${0:A:h}/.."
PREFIX=$(~/.elan/bin/lean --print-prefix)
~/.elan/bin/lake build
mkdir -p app/build
clang -O2 -mmacosx-version-min=14.0 -c app/Sources/shim.c -I "$PREFIX/include" -o app/build/shim.o
swiftc -O -target arm64-apple-macos14.0 app/Sources/main.swift -import-objc-header app/Sources/shim.h \
  app/build/shim.o .lake/build/lib/libsearchlib_SearchLib.a \
  -L "$PREFIX/lib/lean" -lleanshared -Xlinker -rpath -Xlinker "$PREFIX/lib/lean" \
  -o app/build/SearchLib
APP=app/build/SearchLib.app
rm -rf $APP; mkdir -p $APP/Contents/MacOS
cp app/build/SearchLib $APP/Contents/MacOS/
cat > $APP/Contents/Info.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>me.kirancodes.searchlib</string>
<key>CFBundleName</key><string>SearchLib</string>
<key>CFBundleExecutable</key><string>SearchLib</string>
<key>LSUIElement</key><true/>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
</dict></plist>
PLIST
codesign --force --sign - $APP
echo "built $APP"

# `app/build.sh install`: copy to ~/Applications and start at login (⌘Space; turn off Spotlight's ⌘Space in System Settings › Keyboard › Keyboard Shortcuts › Spotlight).
if [[ "${1:-}" == install ]]; then
  pkill -x SearchLib 2>/dev/null || true
  rm -rf ~/Applications/SearchLib.app; mkdir -p ~/Applications
  cp -R $APP ~/Applications/
  PL=~/Library/LaunchAgents/me.kirancodes.searchlib.plist
  cat > $PL <<AGENT
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>me.kirancodes.searchlib</string>
<key>ProgramArguments</key><array><string>$HOME/Applications/SearchLib.app/Contents/MacOS/SearchLib</string></array>
<key>RunAtLoad</key><true/>
<key>KeepAlive</key><true/>
</dict></plist>
AGENT
  launchctl bootout gui/$(id -u) $PL 2>/dev/null || true
  launchctl bootstrap gui/$(id -u) $PL
  echo "installed ~/Applications/SearchLib.app, starts at login"
fi
