#!/bin/zsh
# Builds SparkBars.app and installs it into ~/Applications, then launches it.
set -euo pipefail
cd "$(dirname "$0")"

APP="build/SparkBars.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS"

for arch in arm64 x86_64; do
  swiftc -O -parse-as-library -target $arch-apple-macos14 SparkBars.swift -o build/SparkBars-$arch
done
lipo -create build/SparkBars-arm64 build/SparkBars-x86_64 -output "$APP/Contents/MacOS/SparkBars"
rm build/SparkBars-arm64 build/SparkBars-x86_64

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>SparkBars</string>
  <key>CFBundleIdentifier</key><string>com.skoroapps.SparkBars</string>
  <key>CFBundleExecutable</key><string>SparkBars</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST

codesign --force --sign - "$APP"

mkdir -p ~/Applications
pkill -x SparkBars 2>/dev/null || true
rm -rf ~/Applications/SparkBars.app
cp -R "$APP" ~/Applications/
open ~/Applications/SparkBars.app
echo "Installed ~/Applications/SparkBars.app"
