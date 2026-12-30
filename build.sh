#!/bin/bash
# Builds Chama.app next to this file. install.sh uses it and puts the app where it belongs.
# Needs only Apple's command line tools.
# The first build takes a few minutes; its working files stay out of this folder.
set -euo pipefail
cd "$(dirname "$0")"
rm -rf Chama.app
mkdir -p Chama.app/Contents/MacOS Chama.app/Contents/Resources
work="${CHAMA_BUILD_DIR:-$HOME/Library/Caches/chama-build}"
swift build -c release --scratch-path "$work" 2>&1 | grep -E 'error|Build complete' || true
cp "$work/release/Chama" Chama.app/Contents/MacOS/Chama
# FluidAudio's word list for another voice (GPL and CC BY-SA) is not used here, so it stays out of the app.
cp LICENSE NOTICE tools/caramel_server.py tools/caramel.sb Chama.app/Contents/Resources/
swiftc -O helper/ps.swift -o Chama.app/Contents/Resources/ps
cat > Chama.app/Contents/Info.plist <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.chama.mac</string>
<key>CFBundleName</key><string>Chama</string>
<key>CFBundleExecutable</key><string>Chama</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.35</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSUIElement</key><true/>
<key>NSMicrophoneUsageDescription</key><string>Chama listens after you double-tap the right Shift key, until you turn it off.</string>
<key>NSScreenCaptureUsageDescription</key><string>Chama takes a picture of the window in front when your request needs one.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>Chama turns your speech into text on this Mac.</string>
</dict></plist>
P
cat > .entitlements <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>com.apple.security.device.audio-input</key><true/></dict></plist>
P
# Hardened runtime: other programs can't load code into the app that may click and type.
# Signed without a key ("-"): no keychain, no password box. The price: after an update macOS asks for the permissions again.
codesign --force --options runtime --entitlements .entitlements --sign - Chama.app
echo "Built Chama.app"
