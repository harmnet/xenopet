#!/bin/bash
# Build 焰光桌宠.app — native macOS app, compiled with swiftc.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

echo "→ compiling Swift…"
mkdir -p build
swiftc -swift-version 5 -O -target arm64-apple-macos14.0 \
  -framework AppKit -framework WebKit -framework ApplicationServices \
  -framework AVFoundation -framework Vision -framework CoreImage \
  Sources/main.swift Sources/CameraVision.swift -o build/xenopet

APP="$ROOT/build/焰光桌宠.app"
echo "→ assembling app bundle…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp build/xenopet "$APP/Contents/MacOS/xenopet"
cp Info.plist "$APP/Contents/Info.plist"
cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R web "$APP/Contents/Resources/web"
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "→ ad-hoc signing with a stable designated requirement…"
# TCC normally binds an ad-hoc signature to its cdhash, so every rebuild loses
# Input Monitoring. A stable designated requirement (identifier only) keeps the
# grant across rebuilds.
codesign --force --deep --sign - --identifier com.qkzz.xenopet \
  --requirements '=designated => identifier "com.qkzz.xenopet"' "$APP" >/dev/null
xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true

echo "✓ $APP"
