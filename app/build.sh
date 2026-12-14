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
  -o app/build/StableSearch
APP=app/build/StableSearch.app
rm -rf $APP; mkdir -p $APP/Contents/MacOS
cp app/build/StableSearch $APP/Contents/MacOS/
cat > $APP/Contents/Info.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>me.kirancodes.stablesearch</string>
<key>CFBundleName</key><string>Stable Search</string>
<key>CFBundleExecutable</key><string>StableSearch</string>
<key>LSUIElement</key><true/>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
</dict></plist>
PLIST
codesign --force --sign - $APP
echo "built $APP"
