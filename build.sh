#!/bin/zsh
# Builds MultiClaudeBar.app and installs it into ~/Applications, then launches it.
# Pass --no-install to only build. Env: SIGN_IDENTITY (default ad-hoc "-"), VERSION (default 1.0).
set -euo pipefail
cd "$(dirname "$0")"

INSTALL=1
[[ "${1:-}" == "--no-install" ]] && INSTALL=0
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
VERSION="${VERSION:-1.0}"

APP="build/MultiClaudeBar.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp icon/AppIcon.icns "$APP/Contents/Resources/"

for arch in arm64 x86_64; do
  swiftc -O -parse-as-library -target $arch-apple-macos14 MultiClaudeBar.swift -o build/MultiClaudeBar-$arch
done
lipo -create build/MultiClaudeBar-arm64 build/MultiClaudeBar-x86_64 -output "$APP/Contents/MacOS/MultiClaudeBar"
rm build/MultiClaudeBar-arm64 build/MultiClaudeBar-x86_64

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>MultiClaudeBar</string>
  <key>CFBundleIdentifier</key><string>com.skoroapps.MultiClaudeBar</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleExecutable</key><string>MultiClaudeBar</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST

if [[ "$SIGN_IDENTITY" == "-" ]]; then
  codesign --force --sign - "$APP"
else
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
fi

(( INSTALL )) || { echo "Built $APP"; exit 0; }

mkdir -p ~/Applications
pkill -x MultiClaudeBar 2>/dev/null || true
rm -rf ~/Applications/MultiClaudeBar.app
cp -R "$APP" ~/Applications/
open ~/Applications/MultiClaudeBar.app
echo "Installed ~/Applications/MultiClaudeBar.app"
